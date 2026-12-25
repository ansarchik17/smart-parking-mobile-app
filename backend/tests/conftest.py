"""Tests run against a real PostgreSQL. Its address is in PARKIT_TEST_DATABASE_URL;
the database is wiped before every test."""

import os
from datetime import UTC, datetime, timedelta
from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

from parkit.add_operator import save_operator
from parkit.config import Settings
from parkit.main import create_app
from parkit.models import Base, EntryMode, Parking
from parkit.seed import DEVICE_ID, PARKING_ID, seed

DEVICE_TOKEN = "test-device-token"
OPERATOR_PASSWORD = "correct horse"
PLATE = "777ABA01"
PHONE = "+77011234567"


@pytest.fixture(scope="session")
def settings() -> Settings:
    return Settings(
        database_url=os.environ.get(
            "PARKIT_TEST_DATABASE_URL",
            "postgresql+psycopg://parkit:parkit@localhost:5432/parkit_test",
        ),
        device_token=DEVICE_TOKEN,
        webhook_secret="test-webhook-secret",
        demo_sms_code="1234",
    )


@pytest.fixture(scope="session")
def engine(settings):
    config = Config(Path(__file__).parent.parent / "alembic.ini")
    config.set_main_option("sqlalchemy.url", settings.database_url)
    command.upgrade(config, "head")
    engine = create_engine(settings.database_url)
    yield engine
    engine.dispose()


@pytest.fixture
def db(engine):
    tables = ", ".join(Base.metadata.tables)
    with Session(engine) as session:
        session.execute(text(f"TRUNCATE {tables} RESTART IDENTITY CASCADE"))
        session.commit()
        seed(session, DEVICE_TOKEN)
        yield session


@pytest.fixture
def client(db, settings):
    with TestClient(create_app(settings)) as client:
        yield client


@pytest.fixture
def app_mode(db):
    db.get(Parking, PARKING_ID).entry_mode = EntryMode.APP
    db.commit()


def ago(**kwargs) -> datetime:
    return datetime.now(UTC) - timedelta(**kwargs)


@pytest.fixture
def send(client):
    """Sends a batch like the edge device does."""

    def _send(observations=(), gate_events=()):
        response = client.post(
            "/api/v1/ingest",
            headers={"Authorization": f"Bearer {DEVICE_TOKEN}"},
            json={
                "device_id": DEVICE_ID,
                "observations": list(observations),
                "gate_events": list(gate_events),
            },
        )
        assert response.status_code == 200, response.text
        return response.json()

    return _send


def seen(space_id: int, state: str, at: datetime | None = None, **extra) -> dict:
    return {"space_id": space_id, "state": state, "observed_at": str(at or ago()), **extra}


def gate(direction: str, at: datetime, plate: str | None = PLATE) -> dict:
    return {
        "direction": direction,
        "plate_text": plate,
        "recognized": plate is not None,
        "occurred_at": str(at),
    }


@pytest.fixture
def sign_in(client):
    def _sign_in(phone=PHONE, plate=PLATE) -> dict:
        assert client.post("/api/v1/auth/sms", json={"phone": phone}).status_code == 204
        response = client.post(
            "/api/v1/auth/sms/verify", json={"phone": phone, "code": "1234", "consent": True}
        )
        assert response.status_code == 200, response.text
        headers = {"Authorization": f"Bearer {response.json()['token']}"}
        if plate:
            response = client.post("/api/v1/me/vehicles", json={"plate": plate}, headers=headers)
            assert response.status_code == 200, response.text
        return headers

    return _sign_in


@pytest.fixture
def operator(client, db) -> dict:
    """Headers of a logged-in operator of the pilot parking."""
    save_operator(db, "aigerim", OPERATOR_PASSWORD, PARKING_ID)
    return log_in(client, "aigerim")


def log_in(client, login: str) -> dict:
    response = client.post(
        "/api/v1/auth/login", json={"login": login, "password": OPERATOR_PASSWORD}
    )
    assert response.status_code == 200, response.text
    return {"Authorization": f"Bearer {response.json()['token']}"}
