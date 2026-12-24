from conftest import ago, seen
from sqlalchemy import select, update

from parkit.models import Closure, SpaceState, StateHistory
from parkit.seed import DEVICE_ID


def states(client):
    body = client.get("/api/v1/parkings/1/states").json()
    return body, {s["space_id"]: s for s in body["spaces"]}


def test_nothing_is_free_before_the_first_observation(client):
    body, spaces = states(client)
    assert (body["free"], body["occupied"], body["updated_at"]) == (None, None, None)
    assert spaces[1]["state"] == "unknown"


def test_observations_reach_the_map(client, send):
    send([seen(1, "occupied"), seen(2, "free"), seen(3, "free")])
    body, spaces = states(client)
    assert (body["free"], body["occupied"]) == (2, 1)
    assert spaces[1]["state"] == "occupied"
    assert spaces[1]["source"] == "camera"
    parking = client.get("/api/v1/parkings").json()[0]
    assert (parking["free"], parking["occupied"]) == (2, 1)
    assert parking["tariff"] == {"price_per_hour": 500, "grace_minutes": 15}
    assert len(client.get("/api/v1/parkings/1/layout").json()) == 20


def test_closure_wins_over_the_camera(client, send, db):
    send([seen(5, "free"), seen(6, "free")])
    body, spaces = states(client)
    assert spaces[5]["state"] == "unavailable"
    assert spaces[5]["reason"] == "Уборка снега"
    assert body["free"] == 1

    db.execute(update(Closure).values(closed_at=ago()))
    db.commit()
    assert states(client)[1][5]["state"] == "free"


def test_late_data_does_not_replace_newer_data(client, send):
    send([seen(1, "occupied")])
    send([seen(1, "free", ago(seconds=10))])
    assert states(client)[1][1]["state"] == "occupied"


def test_bad_items_are_rejected_without_losing_the_rest(client, send):
    result = send([seen(1, "free"), seen(2, "free", ago(seconds=-60)), seen(999, "free")])
    assert result == {"accepted": 1, "rejected": 2}
    assert states(client)[1][2]["state"] == "unknown"


def test_ingest_needs_the_device_token(client, sign_in):
    body = {"device_id": DEVICE_ID, "observations": [seen(1, "free")]}
    assert client.post("/api/v1/ingest", json=body).status_code == 401
    assert client.post("/api/v1/ingest", json=body, headers=sign_in()).status_code == 401


def test_live_channel(client, send, db):
    with client.websocket_connect("/api/v1/parkings/1/live") as socket:
        first = socket.receive_json()
        assert first["type"] == "states"
        assert first["free"] is None
        # The first sweep may also have sent the initial states.
        send([seen(1, "free"), seen(2, "occupied")])
        while (message := socket.receive_json())["free"] is None:
            pass
        assert (message["free"], message["occupied"]) == (1, 1)

        # The camera stops: the backend itself reports Unknown within a second.
        db.execute(update(SpaceState).values(observed_at=ago(seconds=31)))
        db.commit()
        message = socket.receive_json()
        assert message["free"] is None
        assert {s["state"] for s in message["spaces"]} == {"unknown", "unavailable"}


def test_repeated_state_is_sent_but_not_stored_again(client, send, db):
    with client.websocket_connect("/api/v1/parkings/1/live") as socket:
        socket.receive_json()
        times = []
        for _ in range(2):
            send([seen(1, "free")])
            while not (message := socket.receive_json())["updated_at"]:
                pass
            times.append(message["updated_at"])
        assert times[0] < times[1]
    history = db.scalars(select(StateHistory).where(StateHistory.space_id == 1)).all()
    assert [row.state for row in history][-1] == "free"
    assert [row.state for row in history].count("free") == 1


def test_unknown_parking(client):
    assert client.get("/api/v1/parkings/2/states").status_code == 404
