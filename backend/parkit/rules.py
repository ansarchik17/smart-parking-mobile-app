"""Pure rules from the requirements. No database, so they are easy to test."""

import re
from collections.abc import Iterable
from dataclasses import dataclass
from datetime import datetime, timedelta
from enum import StrEnum


class SpaceStatus(StrEnum):
    FREE = "free"
    OCCUPIED = "occupied"
    UNAVAILABLE = "unavailable"
    UNKNOWN = "unknown"


class StateSource(StrEnum):
    CAMERA = "camera"
    OPERATOR = "operator"
    SYSTEM = "system"


@dataclass(frozen=True)
class Displayed:
    """What the apps show for a space (architecture, section 6.1)."""

    status: SpaceStatus
    source: StateSource
    # The operator's text for a closure, a code such as "stale" for unknown.
    reason: str | None = None


def displayed_state(
    *,
    closure_reason: str | None,
    corrected: SpaceStatus | None = None,
    detected: SpaceStatus | None,
    detected_reason: str | None,
    observed_at: datetime | None,
    now: datetime,
    limit: timedelta,
) -> Displayed:
    """Precedence: closure, correction, fresh detection, unknown (AD-4)."""
    if closure_reason is not None:
        return Displayed(SpaceStatus.UNAVAILABLE, StateSource.OPERATOR, closure_reason)
    if corrected is not None:
        return Displayed(corrected, StateSource.OPERATOR)
    if detected is None or observed_at is None or now - observed_at > limit:
        return Displayed(SpaceStatus.UNKNOWN, StateSource.SYSTEM, "stale")
    return Displayed(detected, StateSource.CAMERA, detected_reason)


@dataclass(frozen=True)
class Summary:
    """Counts are None when the data is stale, so old numbers cannot be shown (FR-03)."""

    free: int | None
    occupied: int | None


def summarize(
    statuses: Iterable[SpaceStatus], updated_at: datetime | None, now: datetime, limit: timedelta
) -> Summary:
    if updated_at is None or now - updated_at > limit:
        return Summary(None, None)
    statuses = list(statuses)
    return Summary(statuses.count(SpaceStatus.FREE), statuses.count(SpaceStatus.OCCUPIED))


def duration_minutes(entry_at: datetime, exit_at: datetime) -> int:
    return max(0, int((exit_at - entry_at).total_seconds() // 60))


def amount_for(minutes: int, price_per_hour: int, grace_minutes: int) -> int:
    """Requirements, section 3.5: 2 h 10 min at 500 per hour is 1000."""
    hours, rest = divmod(minutes, 60)
    return (hours if rest <= grace_minutes else hours + 1) * price_per_hour


_CYRILLIC_LOOKALIKES = str.maketrans("АВСЕНКМОРТХУ", "ABCEHKMOPTXY")


def normalize_plate(text: str) -> str | None:
    """Returns a plate like 777ABA01, or None if it is not a Kazakhstani plate."""
    plate = re.sub(r"[\s-]", "", text.upper()).translate(_CYRILLIC_LOOKALIKES)
    return plate if re.fullmatch(r"[0-9]{3}[A-Z]{2,3}[0-9]{2}", plate) else None


def normalize_phone(text: str) -> str | None:
    """Returns +7XXXXXXXXXX, or None if the number is not a Kazakhstani one."""
    digits = re.sub(r"[^0-9]", "", text)
    if len(digits) == 11 and digits[0] in "78":
        digits = digits[1:]
    return f"+7{digits}" if len(digits) == 10 and digits[0] == "7" else None
