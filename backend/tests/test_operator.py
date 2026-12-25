from datetime import timedelta

import pytest
from conftest import OPERATOR_PASSWORD, PLATE, ago, gate, log_in, seen
from sqlalchemy import delete, select, update
from sqlalchemy.exc import DBAPIError
from test_sessions import current, pay_url

from parkit.models import (
    AuditLog,
    Correction,
    ParkingSession,
    StateHistory,
    UserParking,
    UserToken,
)

API = "/api/v1"


def shown(client, space_id):
    spaces = client.get(f"{API}/parkings/1/states").json()["spaces"]
    return next(s for s in spaces if s["space_id"] == space_id)


def audit(client, operator):
    return client.get(f"{API}/audit?parking_id=1", headers=operator).json()


def listed(client, operator, query=""):
    return client.get(f"{API}/parkings/1/sessions{query}", headers=operator).json()


def resolve(client, operator, session_id, action, reason="проверил на месте", **extra):
    return client.post(
        f"{API}/sessions/{session_id}/resolve",
        json={"action": action, "reason": reason, **extra},
        headers=operator,
    )


# Access


def test_login_and_logout(client, operator):
    assert client.get(f"{API}/parkings/1/sessions", headers=operator).status_code == 200
    assert client.post(f"{API}/auth/logout", headers=operator).status_code == 204
    assert client.get(f"{API}/parkings/1/sessions", headers=operator).status_code == 401


def test_session_ends_after_15_idle_minutes(client, operator, db):
    db.execute(update(UserToken).values(last_used_at=ago(minutes=14)))
    db.commit()
    assert client.get(f"{API}/parkings/1/sessions", headers=operator).status_code == 200
    # That request counted as activity.
    assert db.scalar(select(UserToken.last_used_at)) > ago(minutes=1)
    db.execute(update(UserToken).values(last_used_at=ago(minutes=15, seconds=1)))
    db.commit()
    assert client.get(f"{API}/parkings/1/sessions", headers=operator).status_code == 401


def test_five_wrong_passwords_lock_the_login(client, operator):
    def attempt(password, login="aigerim"):
        body = {"login": login, "password": password}
        return client.post(f"{API}/auth/login", json=body).status_code

    assert attempt("wrong", login="nobody") == 401
    assert [attempt("wrong") for _ in range(5)] == [401] * 5
    assert attempt(OPERATOR_PASSWORD) == 429


def test_operator_without_the_parking_sees_and_changes_nothing(client, operator, send, db):
    send([seen(1, "free")], [gate("in", ago(), None)])
    db.execute(delete(UserParking))
    db.commit()
    session_id = db.scalar(select(ParkingSession.id))
    reads = ["closures", "corrections", "sessions", "barrier"]
    urls = [f"{API}/parkings/1/{name}" for name in reads]
    urls += [
        f"{API}/audit?parking_id=1",
        f"{API}/reports/quality?parking_id=1&from=2026-01-01T00:00:00Z&to=2027-01-01T00:00:00Z",
    ]
    assert {client.get(url, headers=operator).status_code for url in urls} == {403}
    writes = [
        client.post(f"{API}/closures", json={"parking_id": 1, "reason": "x"}, headers=operator),
        client.delete(f"{API}/closures/1", headers=operator),
        client.post(
            f"{API}/corrections",
            json={"space_id": 1, "state": "free", "reason": "x"},
            headers=operator,
        ),
        client.put(
            f"{API}/parkings/1/tariff",
            json={"price_per_hour": 1, "grace_minutes": 1, "reason": "x"},
            headers=operator,
        ),
        resolve(client, operator, session_id, "close"),
    ]
    assert {response.status_code for response in writes} == {403}


def test_a_driver_is_not_an_operator(client, sign_in):
    assert client.get(f"{API}/parkings/1/sessions", headers=sign_in()).status_code == 401


# Spaces


def test_close_and_open_spaces(client, operator, send):
    send([seen(3, "free"), seen(4, "free")])
    body = {"parking_id": 1, "space_ids": [3, 4], "reason": " снег "}
    response = client.post(f"{API}/closures", json=body, headers=operator)
    assert response.status_code == 201
    assert (shown(client, 3)["state"], shown(client, 3)["reason"]) == ("unavailable", "снег")
    assert client.post(f"{API}/closures", json=body, headers=operator).status_code == 409

    url = f"{API}/closures/{response.json()[0]['id']}"
    assert client.delete(url, headers=operator).status_code == 204
    assert client.delete(url, headers=operator).status_code == 409
    assert shown(client, 3)["state"] == "free"
    assert [row["action"] for row in audit(client, operator)] == [
        "open_space",
        "close_space",
        "close_space",
    ]


def test_close_the_whole_parking(client, operator):
    # A5 is closed by the seed already.
    body = {"parking_id": 1, "reason": "ремонт"}
    assert len(client.post(f"{API}/closures", json=body, headers=operator).json()) == 19
    assert len(client.get(f"{API}/parkings/1/closures", headers=operator).json()) == 20


@pytest.mark.parametrize(
    ("path", "body"),
    [
        ("closures", {"parking_id": 1, "space_ids": [3], "reason": "  "}),
        ("corrections", {"space_id": 3, "state": "free", "reason": ""}),
    ],
)
def test_reason_is_required(client, operator, path, body):
    assert client.post(f"{API}/{path}", json=body, headers=operator).status_code == 422
    assert audit(client, operator) == []


def test_correction_overrides_the_camera_until_it_ends(client, operator, send, db):
    send([seen(1, "occupied")])

    def correct():
        return client.post(
            f"{API}/corrections",
            json={"space_id": 1, "state": "free", "reason": "место пустое"},
            headers=operator,
        ).json()

    correction = correct()
    assert correction["detected_state"] == "occupied"
    send([seen(1, "occupied")])
    assert (shown(client, 1)["state"], shown(client, 1)["source"]) == ("free", "operator")
    entry = audit(client, operator)[0]
    assert (entry["login"], entry["before"], entry["after"], entry["reason"]) == (
        "aigerim",
        {"detected": "occupied"},
        {"corrected": "free"},
        "место пустое",
    )

    url = f"{API}/corrections/{correction['id']}"
    assert client.delete(url, headers=operator).status_code == 204
    assert shown(client, 1)["state"] == "occupied"

    correct()
    db.execute(update(Correction).values(expires_at=ago(seconds=1)))
    db.commit()
    assert shown(client, 1)["state"] == "occupied"
    assert client.get(f"{API}/parkings/1/corrections", headers=operator).json() == []


# Sessions


def test_plate_entered_at_the_entry(client, operator, send, sign_in):
    headers = sign_in()
    send(gate_events=[gate("in", ago(minutes=61), None)])
    [session] = listed(client, operator, "?problems=true")
    assert session["problem"] == "plate_not_recognized"
    response = resolve(client, operator, session["session_id"], "enter_plate", plate="777 aba 01")
    assert (response.json()["state"], response.json()["problem"]) == ("open", None)
    # The driver sees the session with the real entry time and leaves as usual.
    assert current(client, headers)["state"] == "open"
    send(gate_events=[gate("out", ago())])
    assert current(client, headers)["amount"] == 500


def test_plate_entered_at_the_exit(client, operator, send, sign_in):
    headers = sign_in()
    send(gate_events=[gate("in", ago(minutes=130, seconds=5)), gate("out", ago(), None)])
    [problem] = listed(client, operator, "?problems=true")
    wrong = resolve(client, operator, problem["session_id"], "enter_plate", plate="001AAA01")
    assert wrong.status_code == 409
    response = resolve(client, operator, problem["session_id"], "enter_plate", plate=PLATE)
    assert (response.json()["state"], response.json()["amount"]) == ("awaiting_payment", 1000)
    assert current(client, headers)["state"] == "awaiting_payment"
    assert listed(client, operator, "?problems=true") == []


def test_operator_lets_the_car_out_without_payment(client, operator, send, sign_in):
    headers = sign_in()
    send(gate_events=[gate("in", ago(minutes=60)), gate("out", ago())])
    session_id = current(client, headers)["session_id"]
    client.post(f"{pay_url(client, headers, session_id)}/declined")
    assert listed(client, operator, "?problems=true")[0]["problem"] == "payment_failed"
    assert client.get(f"{API}/parkings/1/barrier", headers=operator).json() == []

    url = pay_url(client, headers, session_id)
    assert resolve(client, operator, session_id, "allow_exit").json()["state"] == "paid"
    [event] = client.get(f"{API}/parkings/1/barrier", headers=operator).json()
    assert (event["session_id"], event["reason"]) == (session_id, "operator")
    # The driver cannot be charged any more.
    assert "Платёж отменён" in client.post(f"{url}/succeeded").text
    assert len(client.get(f"{API}/parkings/1/barrier", headers=operator).json()) == 1
    entry = audit(client, operator)[0]
    assert (entry["action"], entry["before"]["state"], entry["after"]["state"]) == (
        "allow_exit",
        "payment_failed",
        "paid",
    )


def test_car_without_exit_can_be_closed(client, operator, send, sign_in):
    headers = sign_in()
    send(gate_events=[gate("in", ago(hours=25))])
    [session] = listed(client, operator, "?problems=true")
    assert session["problem"] == "no_exit"
    session_id = session["session_id"]
    assert resolve(client, operator, session_id, "allow_exit").status_code == 409
    assert resolve(client, operator, session_id, "close", reason=" ").status_code == 422
    assert resolve(client, operator, session_id, "close").json()["state"] == "closed"
    assert resolve(client, operator, session_id, "close").status_code == 409
    assert current(client, headers) is None
    assert client.get(f"{API}/me/sessions", headers=headers).json() == []
    assert client.get(f"{API}/parkings/1/barrier", headers=operator).json() == []


def test_live_channel_shows_sessions_and_the_barrier(client, operator, send, sign_in, db):
    headers = sign_in()
    with client.websocket_connect(f"{API}/parkings/1/operator-live") as socket:
        socket.send_json({"token": operator["Authorization"].removeprefix("Bearer ")})
        assert socket.receive_json()["sessions"] == []
        send(gate_events=[gate("in", ago(minutes=60)), gate("out", ago())])
        [session] = socket.receive_json()["sessions"]
        assert session["state"] == "awaiting_payment"
        client.post(f"{pay_url(client, headers, session['session_id'])}/succeeded")
        assert socket.receive_json()["sessions"] == []
        assert socket.receive_json() == {
            "type": "barrier",
            "session_id": session["session_id"],
            "plate": PLATE,
            "state": "open",
        }


def test_live_channel_closes_with_the_operator_session(client, operator, db, monkeypatch):
    monkeypatch.setattr("parkit.operator_api.LIVE_CHECK_S", 0.1)
    with client.websocket_connect(f"{API}/parkings/1/operator-live") as socket:
        socket.send_json({"token": operator["Authorization"].removeprefix("Bearer ")})
        socket.receive_json()
        db.execute(update(UserToken).values(last_used_at=ago(minutes=16)))
        db.commit()
        assert socket.receive()["code"] == 4401


# Tariff, log and report


def test_new_tariff_applies_to_new_sessions_only(client, operator, send):
    send(gate_events=[gate("in", ago(minutes=60))])
    response = client.put(
        f"{API}/parkings/1/tariff",
        json={"price_per_hour": 700, "grace_minutes": 10, "reason": "новый договор"},
        headers=operator,
    )
    assert response.status_code == 200
    assert client.get(f"{API}/parkings").json()[0]["tariff"]["price_per_hour"] == 700
    send(gate_events=[gate("out", ago()), gate("in", ago(), "001AAA01")])
    prices = {s["plate"]: s["tariff"]["price_per_hour"] for s in listed(client, operator)}
    assert prices == {PLATE: 500, "001AAA01": 700}


def test_audit_log_cannot_be_changed(client, operator, db):
    client.post(f"{API}/closures", json={"parking_id": 1, "reason": "снег"}, headers=operator)
    for statement in (update(AuditLog).values(reason="другое"), delete(AuditLog)):
        with pytest.raises(DBAPIError, match="append-only"):
            db.execute(statement)
        db.rollback()


def test_quality_report(client, operator, send, db):
    # One space: 10 min free, 30 min unknown, 20 min occupied.
    db.execute(delete(StateHistory))
    start = ago(hours=1)
    for minutes, state in ((0, "free"), (10, "unknown"), (40, "occupied")):
        db.add(
            StateHistory(
                space_id=1,
                state=state,
                source="camera",
                started_at=start + timedelta(minutes=minutes),
            )
        )
    db.commit()
    send(gate_events=[gate("in", ago(minutes=5)), gate("in", ago(minutes=4), None)])
    client.post(
        f"{API}/corrections",
        json={"space_id": 2, "state": "free", "reason": "x"},
        headers=operator,
    )

    def report(begin, end):
        return client.get(
            f"{API}/reports/quality",
            params={"parking_id": 1, "from": begin.isoformat(), "to": end.isoformat()},
            headers=operator,
        ).json()

    full = report(start, start + timedelta(minutes=59))
    assert full["unknown_share"] == pytest.approx(30 / 59, abs=0.01)
    assert (full["gate_reads"], full["failed_gate_reads"]) == (2, 1)
    # A period that starts and ends inside states.
    assert report(start + timedelta(minutes=5), start + timedelta(minutes=20))[
        "unknown_share"
    ] == pytest.approx(10 / 15, abs=0.01)
    assert report(start, ago(minutes=-1))["corrections"] == 1
    empty = report(start - timedelta(days=2), start - timedelta(days=1))
    assert (empty["unknown_share"], empty["corrections"]) == (None, 0)


def test_logout_ends_only_one_of_two_logins(client, operator):
    other = log_in(client, "aigerim")
    client.post(f"{API}/auth/logout", headers=operator)
    assert client.get(f"{API}/parkings/1/sessions", headers=other).status_code == 200
