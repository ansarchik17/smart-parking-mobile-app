from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import PLATE, ago, gate
from sqlalchemy import func, select

from parkit import provider
from parkit.models import ParkingSession, Payment
from parkit.schemas import WebhookIn


def current(client, headers):
    return client.get("/api/v1/me/sessions/current", headers=headers).json()


def pay_url(client, headers, session_id):
    response = client.post(f"/api/v1/sessions/{session_id}/payments", headers=headers)
    assert response.status_code == 200, response.text
    return response.json()["payment_url"]


def webhook(client, settings, payment_id, status, signature=None):
    body = WebhookIn(payment_id=payment_id, status=status).model_dump_json().encode()
    signature = signature or provider.sign(settings.webhook_secret, body)
    return client.post(
        "/api/v1/payments/webhook", content=body, headers={"X-Signature": signature}
    ).status_code


@pytest.fixture
def due(client, send, sign_in):
    """A driver at the exit who owes 1000 after 2 h 10 min."""
    headers = sign_in()
    now = ago()
    send(gate_events=[gate("in", ago(minutes=130, seconds=5)), gate("out", now)])
    session = current(client, headers)
    assert (session["state"], session["duration_min"], session["amount"]) == (
        "awaiting_payment",
        130,
        1000,
    )
    return headers, session["session_id"]


def test_plate_entry_exit_and_payment(client, send, due):
    headers, session_id = due
    url = pay_url(client, headers, session_id)
    assert "1 000 ₸" in client.get(url).text
    page = client.post(f"{url}/succeeded")
    assert "Оплата прошла" in page.text
    assert current(client, headers)["state"] == "paid"
    assert (
        client.post(f"/api/v1/sessions/{session_id}/payments", headers=headers).status_code == 409
    )

    # The car leaves, and the camera reads it twice.
    send(gate_events=[gate("out", ago())])
    send(gate_events=[gate("out", ago())])
    assert current(client, headers) is None
    history = client.get("/api/v1/me/sessions", headers=headers).json()
    assert [(s["session_id"], s["state"], s["amount"]) for s in history] == [
        (session_id, "closed", 1000)
    ]


def test_declined_payment_can_be_repeated(client, due):
    headers, session_id = due
    first = pay_url(client, headers, session_id)
    assert "Банк отклонил" in client.post(f"{first}/declined").text
    assert current(client, headers)["state"] == "payment_failed"
    second = pay_url(client, headers, session_id)
    assert second != first
    client.post(f"{second}/succeeded")
    assert current(client, headers)["state"] == "paid"


def test_never_charged_twice(client, settings, db, due):
    headers, session_id = due
    with ThreadPoolExecutor(5) as pool:
        urls = set(pool.map(lambda _: pay_url(client, headers, session_id), range(5)))
    assert len(urls) == 1
    payment_id = urls.pop().rsplit("/", 1)[1]
    assert webhook(client, settings, payment_id, "succeeded") == 204
    assert webhook(client, settings, payment_id, "succeeded") == 204
    assert webhook(client, settings, payment_id, "declined") == 204
    assert current(client, headers)["state"] == "paid"
    assert db.scalar(select(func.count()).select_from(Payment)) == 1


def test_webhook_checks_the_signature(client, settings, due):
    headers, session_id = due
    payment_id = pay_url(client, headers, session_id).rsplit("/", 1)[1]
    assert webhook(client, settings, payment_id, "succeeded", signature="0" * 64) == 401
    assert current(client, headers)["state"] == "awaiting_payment"


def test_short_stay_is_free(client, send, sign_in):
    headers = sign_in()
    send(gate_events=[gate("in", ago(minutes=10)), gate("out", ago())])
    session = current(client, headers)
    assert (session["state"], session["amount"]) == ("paid", 0)


def test_resent_and_repeated_gate_events_open_one_session(send, db):
    event = gate("in", ago(minutes=5))
    send(gate_events=[event])
    send(gate_events=[event, gate("in", ago(minutes=4))])
    assert db.scalar(select(func.count()).select_from(ParkingSession)) == 1


@pytest.mark.parametrize(
    "event", [("in", None), ("out", None), ("out", PLATE), ("in", "not a plate")]
)
def test_problem_events_need_review(send, db, event):
    direction, plate = event
    send(gate_events=[gate(direction, ago(), plate)])
    assert db.scalars(select(ParkingSession.state)).all() == ["needs_review"]


def test_other_drivers_session_is_hidden(client, due, sign_in):
    _, session_id = due
    other = sign_in("+77017654321", plate="001AAA01")
    assert current(client, other) is None
    assert client.post(f"/api/v1/sessions/{session_id}/payments", headers=other).status_code == 404
    assert client.post(f"/api/v1/sessions/{session_id}/check-out", headers=other).status_code == 404


def test_check_in_and_out_from_the_app(client, app_mode, sign_in):
    headers = sign_in()
    first = client.post("/api/v1/sessions/check-in", json={"parking_id": 1}, headers=headers)
    again = client.post("/api/v1/sessions/check-in", json={"parking_id": 1}, headers=headers)
    assert first.json() == again.json()
    assert first.json()["state"] == "open"
    session_id = first.json()["session_id"]
    done = client.post(f"/api/v1/sessions/{session_id}/check-out", headers=headers).json()
    assert (done["state"], done["amount"]) == ("paid", 0)


def test_check_in_is_refused_where_a_camera_reads_plates(client, sign_in):
    response = client.post("/api/v1/sessions/check-in", json={"parking_id": 1}, headers=sign_in())
    assert response.status_code == 409


def test_live_session(client, send, sign_in):
    headers = sign_in()
    with client.websocket_connect("/api/v1/me/live") as socket:
        socket.send_json({"token": headers["Authorization"].removeprefix("Bearer ")})
        assert socket.receive_json()["session"] is None
        send(gate_events=[gate("in", ago(minutes=60, seconds=5))])
        assert socket.receive_json()["session"]["state"] == "open"
        send(gate_events=[gate("out", ago())])
        session = socket.receive_json()["session"]
        assert (session["state"], session["amount"]) == ("awaiting_payment", 500)
        client.post(f"{pay_url(client, headers, session['session_id'])}/succeeded")
        assert socket.receive_json()["session"]["state"] == "paid"


def test_live_session_needs_a_token(client):
    with client.websocket_connect("/api/v1/me/live") as socket:
        socket.send_json({"token": "wrong"})
        assert socket.receive()["code"] == 4401
