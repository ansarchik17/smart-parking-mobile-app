"""Database tables (architecture, section 8)."""

from datetime import datetime
from enum import StrEnum
from typing import Any

from sqlalchemy import (
    BigInteger,
    DateTime,
    ForeignKey,
    Index,
    MetaData,
    UniqueConstraint,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


class EntryMode(StrEnum):
    PLATE = "plate"
    APP = "app"


class SessionState(StrEnum):
    OPEN = "open"
    AWAITING_PAYMENT = "awaiting_payment"
    PAID = "paid"
    PAYMENT_FAILED = "payment_failed"
    NEEDS_REVIEW = "needs_review"
    CLOSED = "closed"


ACTIVE_STATES = (SessionState.OPEN, SessionState.AWAITING_PAYMENT, SessionState.PAYMENT_FAILED)


class PaymentStatus(StrEnum):
    PENDING = "pending"
    SUCCEEDED = "succeeded"
    DECLINED = "declined"
    # The operator let the car out or closed the session without this payment.
    CANCELLED = "cancelled"


class Base(DeclarativeBase):
    metadata = MetaData(
        naming_convention={
            "ix": "ix_%(column_0_label)s",
            "uq": "uq_%(table_name)s_%(column_0_name)s",
            "fk": "fk_%(table_name)s_%(column_0_name)s",
            "pk": "pk_%(table_name)s",
        }
    )
    type_annotation_map = {datetime: DateTime(timezone=True)}


class Parking(Base):
    __tablename__ = "parking"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str]
    lat: Mapped[float]
    lon: Mapped[float]
    entry_mode: Mapped[str]
    freshness_limit_s: Mapped[int] = mapped_column(default=30)


class Space(Base):
    __tablename__ = "space"

    id: Mapped[int] = mapped_column(primary_key=True)
    parking_id: Mapped[int] = mapped_column(ForeignKey("parking.id"), index=True)
    label: Mapped[str]
    map_x: Mapped[float]
    map_y: Mapped[float]
    distance_from_entrance_m: Mapped[int]


class Device(Base):
    """An edge device at the site."""

    __tablename__ = "device"

    id: Mapped[str] = mapped_column(primary_key=True)
    parking_id: Mapped[int] = mapped_column(ForeignKey("parking.id"))
    token_hash: Mapped[str] = mapped_column(unique=True)
    last_seen_at: Mapped[datetime | None]
    # True when the last batch had times from the future.
    clock_error: Mapped[bool] = mapped_column(default=False)


class SpaceState(Base):
    """The last camera result for a space and the state shown to drivers."""

    __tablename__ = "space_state"

    space_id: Mapped[int] = mapped_column(ForeignKey("space.id"), primary_key=True)
    detected: Mapped[str | None]
    detected_reason: Mapped[str | None]
    confidence: Mapped[float | None]
    observed_at: Mapped[datetime | None]
    shown: Mapped[str]
    source: Mapped[str]
    reason: Mapped[str | None]


class StateHistory(Base):
    """One row per change of the shown state (FR-45)."""

    __tablename__ = "state_history"
    __table_args__ = (Index("ix_state_history_space_time", "space_id", "started_at"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    space_id: Mapped[int] = mapped_column(ForeignKey("space.id"))
    state: Mapped[str]
    source: Mapped[str]
    reason: Mapped[str | None]
    started_at: Mapped[datetime]


class Closure(Base):
    __tablename__ = "closure"

    id: Mapped[int] = mapped_column(primary_key=True)
    space_id: Mapped[int] = mapped_column(ForeignKey("space.id"), index=True)
    reason: Mapped[str]
    # None for a closure made by the seed.
    opened_by: Mapped[int | None] = mapped_column(ForeignKey("user_account.id"))
    opened_at: Mapped[datetime]
    closed_by: Mapped[int | None] = mapped_column(ForeignKey("user_account.id"))
    closed_at: Mapped[datetime | None]


class Correction(Base):
    """An operator's state that overrides the camera until it expires (FR-35)."""

    __tablename__ = "correction"

    id: Mapped[int] = mapped_column(primary_key=True)
    space_id: Mapped[int] = mapped_column(ForeignKey("space.id"), index=True)
    detected_state: Mapped[str]
    corrected_state: Mapped[str]
    reason: Mapped[str]
    created_by: Mapped[int] = mapped_column(ForeignKey("user_account.id"))
    created_at: Mapped[datetime]
    expires_at: Mapped[datetime]
    removed_at: Mapped[datetime | None]


class Tariff(Base):
    __tablename__ = "tariff"

    id: Mapped[int] = mapped_column(primary_key=True)
    parking_id: Mapped[int] = mapped_column(ForeignKey("parking.id"))
    price_per_hour: Mapped[int]
    rounding_grace_min: Mapped[int]
    valid_from: Mapped[datetime]


class Driver(Base):
    __tablename__ = "driver"

    id: Mapped[int] = mapped_column(primary_key=True)
    phone: Mapped[str] = mapped_column(unique=True)
    consent_at: Mapped[datetime]
    created_at: Mapped[datetime]


class DriverToken(Base):
    __tablename__ = "driver_token"

    token_hash: Mapped[str] = mapped_column(primary_key=True)
    driver_id: Mapped[int] = mapped_column(ForeignKey("driver.id"))
    created_at: Mapped[datetime]


class SmsCode(Base):
    __tablename__ = "sms_code"

    phone: Mapped[str] = mapped_column(primary_key=True)
    # None after the code was used.
    code: Mapped[str | None]
    sent_at: Mapped[datetime]
    expires_at: Mapped[datetime]
    failed_attempts: Mapped[int] = mapped_column(default=0)
    locked_until: Mapped[datetime | None]


class Vehicle(Base):
    """The app supports one vehicle per driver. A plate belongs to one driver,
    otherwise another person could see someone's sessions by adding their plate."""

    __tablename__ = "vehicle"

    id: Mapped[int] = mapped_column(primary_key=True)
    driver_id: Mapped[int] = mapped_column(ForeignKey("driver.id"), unique=True)
    plate: Mapped[str] = mapped_column(unique=True)


class GateEvent(Base):
    __tablename__ = "gate_event"
    # The edge device resends events after a lost connection.
    __table_args__ = (UniqueConstraint("device_id", "direction", "occurred_at"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    device_id: Mapped[str] = mapped_column(ForeignKey("device.id"))
    direction: Mapped[str]
    plate_text: Mapped[str | None]
    confidence: Mapped[float | None]
    recognized: Mapped[bool]
    occurred_at: Mapped[datetime]


class ParkingSession(Base):
    __tablename__ = "parking_session"
    __table_args__ = (
        Index(
            "uq_parking_session_active_plate",
            "plate",
            unique=True,
            postgresql_where=text("state IN ('open', 'awaiting_payment', 'payment_failed')"),
        ),
        Index(
            "uq_parking_session_active_driver",
            "driver_id",
            unique=True,
            postgresql_where=text("state IN ('open', 'awaiting_payment', 'payment_failed')"),
        ),
        Index("ix_parking_session_driver", "driver_id", "id"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    parking_id: Mapped[int] = mapped_column(ForeignKey("parking.id"))
    driver_id: Mapped[int | None] = mapped_column(ForeignKey("driver.id"))
    # Plate and times are None only in sessions that need review.
    plate: Mapped[str | None]
    entry_method: Mapped[str]
    entry_at: Mapped[datetime | None]
    exit_at: Mapped[datetime | None]
    duration_min: Mapped[int | None]
    amount: Mapped[int | None]
    # Fixed at entry, so later tariff changes do not affect this session.
    tariff_id: Mapped[int] = mapped_column(ForeignKey("tariff.id"))
    state: Mapped[str]
    closed_at: Mapped[datetime | None]

    tariff: Mapped[Tariff] = relationship(lazy="joined", innerjoin=True)


class Payment(Base):
    """One attempt to pay for a session. Never holds card data (NFR-07)."""

    __tablename__ = "payment"
    __table_args__ = (
        # The database itself refuses a second charge (FR-25).
        Index(
            "uq_payment_one_live_attempt",
            "session_id",
            unique=True,
            postgresql_where=text("status IN ('pending', 'succeeded')"),
        ),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    session_id: Mapped[int] = mapped_column(ForeignKey("parking_session.id"), index=True)
    provider_payment_id: Mapped[str] = mapped_column(unique=True)
    idempotency_key: Mapped[str] = mapped_column(unique=True)
    amount: Mapped[int]
    status: Mapped[str]
    created_at: Mapped[datetime]
    confirmed_at: Mapped[datetime | None]


class BarrierEvent(Base):
    """The simulated barrier opened for a session (FR-30)."""

    __tablename__ = "barrier_event"

    id: Mapped[int] = mapped_column(primary_key=True)
    session_id: Mapped[int] = mapped_column(ForeignKey("parking_session.id"), index=True)
    # "paid", also for a free stay, or "operator".
    reason: Mapped[str]
    user_id: Mapped[int | None] = mapped_column(ForeignKey("user_account.id"))
    created_at: Mapped[datetime]


class UserAccount(Base):
    """A parking operator."""

    __tablename__ = "user_account"

    id: Mapped[int] = mapped_column(primary_key=True)
    login: Mapped[str] = mapped_column(unique=True)
    password_hash: Mapped[str]
    failed_attempts: Mapped[int] = mapped_column(default=0)
    locked_until: Mapped[datetime | None]


class UserParking(Base):
    """Which parkings an operator may see and change (FR-31)."""

    __tablename__ = "user_parking"

    user_id: Mapped[int] = mapped_column(ForeignKey("user_account.id"), primary_key=True)
    parking_id: Mapped[int] = mapped_column(ForeignKey("parking.id"), primary_key=True)


class UserToken(Base):
    __tablename__ = "user_token"

    token_hash: Mapped[str] = mapped_column(primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user_account.id"))
    last_used_at: Mapped[datetime]


class AuditLog(Base):
    """Who did what, when and why. A database trigger forbids changes (FR-38)."""

    __tablename__ = "audit_log"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("user_account.id"))
    parking_id: Mapped[int] = mapped_column(ForeignKey("parking.id"), index=True)
    action: Mapped[str]
    target: Mapped[str]
    before: Mapped[dict[str, Any] | None] = mapped_column(JSONB(none_as_null=True))
    after: Mapped[dict[str, Any] | None] = mapped_column(JSONB(none_as_null=True))
    reason: Mapped[str | None]
    created_at: Mapped[datetime]
