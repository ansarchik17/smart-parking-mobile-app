from conftest import PHONE, ago, gate
from sqlalchemy import update

from parkit.models import SmsCode


def verify(client, code="1234", **extra):
    return client.post(
        "/api/v1/auth/sms/verify", json={"phone": PHONE, "code": code, "consent": True, **extra}
    )


def test_sign_in_and_out(client, sign_in):
    headers = sign_in()
    assert client.get("/api/v1/me", headers=headers).json() == {
        "phone": PHONE,
        "plate": "777ABA01",
    }
    assert client.post("/api/v1/auth/sign-out", headers=headers).status_code == 204
    assert client.get("/api/v1/me", headers=headers).status_code == 401


def test_code_works_once_and_needs_consent(client):
    client.post("/api/v1/auth/sms", json={"phone": PHONE})
    assert verify(client, consent=False).status_code == 422
    assert verify(client).status_code == 200
    assert verify(client).status_code == 400


def test_expired_code(client, db):
    client.post("/api/v1/auth/sms", json={"phone": PHONE})
    db.execute(update(SmsCode).values(expires_at=ago(seconds=1)))
    db.commit()
    assert verify(client).status_code == 400


def test_three_wrong_codes_lock_the_phone(client, db):
    client.post("/api/v1/auth/sms", json={"phone": PHONE})
    assert [verify(client, "0000").status_code for _ in range(2)] == [400, 400]
    # A new code does not give new guesses.
    db.execute(update(SmsCode).values(sent_at=ago(minutes=1)))
    db.commit()
    assert client.post("/api/v1/auth/sms", json={"phone": PHONE}).status_code == 204
    assert verify(client, "0000").status_code == 400
    assert verify(client).status_code == 429
    assert client.post("/api/v1/auth/sms", json={"phone": PHONE}).status_code == 429

    db.execute(update(SmsCode).values(locked_until=ago(seconds=1)))
    db.commit()
    client.post("/api/v1/auth/sms", json={"phone": PHONE})
    assert verify(client).status_code == 200


def test_codes_are_not_sent_too_often(client):
    assert client.post("/api/v1/auth/sms", json={"phone": PHONE}).status_code == 204
    assert client.post("/api/v1/auth/sms", json={"phone": PHONE}).status_code == 429


def test_plate_belongs_to_one_driver(client, sign_in):
    sign_in()
    other = sign_in("+77017654321", plate=None)
    response = client.post("/api/v1/me/vehicles", json={"plate": "777 ABA 01"}, headers=other)
    assert response.status_code == 409
    assert client.get("/api/v1/me", headers=other).json()["plate"] is None


def test_plate_added_after_entry_links_the_session(client, send, sign_in):
    send(gate_events=[gate("in", ago(minutes=20))])
    headers = sign_in()
    session = client.get("/api/v1/me/sessions/current", headers=headers).json()
    assert session["state"] == "open"
    # The plate cannot change and the driver cannot leave while the car is inside.
    response = client.post("/api/v1/me/vehicles", json={"plate": "001AAA01"}, headers=headers)
    assert response.status_code == 409
    assert client.post("/api/v1/auth/sign-out", headers=headers).status_code == 409
