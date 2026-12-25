"""JSON bodies of the API."""

from datetime import datetime, timedelta
from typing import Annotated, Any, Literal

from pydantic import AwareDatetime, BaseModel, Field, StringConstraints, model_validator

from .models import EntryMode, ParkingSession, SessionState
from .rules import SpaceStatus, StateSource


class TariffOut(BaseModel):
    price_per_hour: int
    grace_minutes: int


class ParkingOut(BaseModel):
    id: int
    name: str
    lat: float
    lon: float
    entry_mode: EntryMode
    freshness_limit_s: int
    tariff: TariffOut
    # Both are null when the data is older than the freshness limit.
    free: int | None
    occupied: int | None
    updated_at: AwareDatetime | None


class SpaceOut(BaseModel):
    id: int
    label: str
    x: float
    y: float
    distance_from_entrance_m: int


class SpaceStateOut(BaseModel):
    space_id: int
    state: SpaceStatus
    source: StateSource
    reason: str | None
    state_time: AwareDatetime | None


class StatesOut(BaseModel):
    """Everything the schematic needs. `GET .../states` and the live channel use the same body."""

    type: Literal["states"] = "states"
    parking_id: int
    server_time: AwareDatetime
    updated_at: AwareDatetime | None
    free: int | None
    occupied: int | None
    spaces: list[SpaceStateOut]


class SessionOut(BaseModel):
    session_id: int
    state: SessionState
    plate: str | None
    entry_mode: EntryMode
    entry_at: AwareDatetime | None
    exit_at: AwareDatetime | None
    duration_min: int | None
    amount: int | None
    tariff: TariffOut

    @classmethod
    def of(cls, session: ParkingSession) -> "SessionOut":
        return cls(
            session_id=session.id,
            state=SessionState(session.state),
            plate=session.plate,
            entry_mode=EntryMode(session.entry_method),
            entry_at=session.entry_at,
            exit_at=session.exit_at,
            duration_min=session.duration_min,
            amount=session.amount,
            tariff=TariffOut(
                price_per_hour=session.tariff.price_per_hour,
                grace_minutes=session.tariff.rounding_grace_min,
            ),
        )


class SessionMessage(BaseModel):
    """Live channel of a driver. `session` is null when there is none to show."""

    type: Literal["session"] = "session"
    server_time: AwareDatetime
    session: SessionOut | None


class SmsRequest(BaseModel):
    phone: str


class SmsVerify(BaseModel):
    phone: str
    code: str = Field(max_length=10)
    # A driver cannot sign in without agreeing to data processing (NFR-05).
    consent: Literal[True]


class DriverOut(BaseModel):
    phone: str
    plate: str | None


class SignedInOut(BaseModel):
    token: str
    driver: DriverOut


class VehicleIn(BaseModel):
    plate: str


class CheckInIn(BaseModel):
    parking_id: int


class PaymentOut(BaseModel):
    id: int
    session_id: int
    amount: int
    payment_url: str


class ObservationIn(BaseModel):
    space_id: int
    observed_at: AwareDatetime
    state: Literal["free", "occupied", "unknown"]
    confidence: float | None = Field(default=None, ge=0, le=1)
    reason: Literal["low_confidence", "view_lost"] | None = None


class GateEventIn(BaseModel):
    direction: Literal["in", "out"]
    plate_text: str | None = Field(default=None, max_length=20)
    confidence: float | None = Field(default=None, ge=0, le=1)
    recognized: bool
    occurred_at: AwareDatetime


class IngestIn(BaseModel):
    device_id: str
    observations: list[ObservationIn] = Field(default=[], max_length=1000)
    gate_events: list[GateEventIn] = Field(default=[], max_length=1000)


class IngestOut(BaseModel):
    """Rejected items must not be sent again: they would be rejected every time."""

    accepted: int
    rejected: int


class WebhookIn(BaseModel):
    payment_id: str
    status: Literal["succeeded", "declined"]


# Operator panel

Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=300)]

# After this time an open session is shown as "entry without exit" (FR-36).
NO_EXIT_AFTER = timedelta(hours=24)


class LoginIn(BaseModel):
    login: str = Field(max_length=100)
    password: str = Field(max_length=200)


class LoggedInOut(BaseModel):
    token: str
    parking_ids: list[int]


class OperatorSessionOut(SessionOut):
    # Why the operator should look at it, or null.
    problem: Literal["plate_not_recognized", "no_entry", "payment_failed", "no_exit"] | None

    @classmethod
    def of(cls, session: ParkingSession, now: datetime) -> "OperatorSessionOut":
        problem = None
        if session.state == SessionState.NEEDS_REVIEW:
            problem = "no_entry" if session.plate else "plate_not_recognized"
        elif session.state == SessionState.PAYMENT_FAILED:
            problem = "payment_failed"
        elif session.state == SessionState.OPEN and now - session.entry_at > NO_EXIT_AFTER:
            problem = "no_exit"
        return cls(**SessionOut.of(session).model_dump(), problem=problem)


class OperatorSessionsMessage(BaseModel):
    """Live channel of the operator: all unfinished sessions."""

    type: Literal["sessions"] = "sessions"
    server_time: AwareDatetime
    sessions: list[OperatorSessionOut]


class BarrierMessage(BaseModel):
    type: Literal["barrier"] = "barrier"
    session_id: int
    plate: str | None
    state: Literal["open"] = "open"


class BarrierEventOut(BaseModel):
    session_id: int
    plate: str | None
    reason: Literal["paid", "operator"]
    created_at: AwareDatetime


class ResolveIn(BaseModel):
    action: Literal["enter_plate", "allow_exit", "close"]
    plate: str | None = None
    reason: Reason

    @model_validator(mode="after")
    def _plate_is_given(self) -> "ResolveIn":
        if (self.action == "enter_plate") != (self.plate is not None):
            raise ValueError("plate is required for enter_plate and only for it")
        return self


class ClosureIn(BaseModel):
    parking_id: int
    # Without it the whole parking is closed.
    space_ids: list[int] | None = Field(default=None, min_length=1)
    reason: Reason


class ClosureOut(BaseModel):
    id: int
    space_id: int
    reason: str
    opened_at: AwareDatetime


class CorrectionIn(BaseModel):
    space_id: int
    state: Literal["free", "occupied"]
    reason: Reason


class CorrectionOut(BaseModel):
    id: int
    space_id: int
    detected_state: SpaceStatus
    corrected_state: SpaceStatus
    reason: str
    created_at: AwareDatetime
    expires_at: AwareDatetime


class TariffIn(BaseModel):
    price_per_hour: int = Field(ge=0, le=100_000)
    grace_minutes: int = Field(ge=0, le=59)
    reason: Reason


class AuditOut(BaseModel):
    id: int
    login: str
    action: str
    target: str
    before: dict[str, Any] | None
    after: dict[str, Any] | None
    reason: str | None
    created_at: AwareDatetime


class QualityReportOut(BaseModel):
    from_: AwareDatetime = Field(serialization_alias="from")
    to: AwareDatetime
    # Share of time from 0 to 1 over all spaces, null if there is no data.
    unknown_share: float | None
    corrections: int
    gate_reads: int
    failed_gate_reads: int
