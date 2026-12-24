from datetime import UTC, datetime, timedelta

import pytest

from parkit.rules import (
    SpaceStatus,
    amount_for,
    displayed_state,
    normalize_phone,
    normalize_plate,
    summarize,
)

NOW = datetime(2026, 12, 24, 12, tzinfo=UTC)
LIMIT = timedelta(seconds=30)


@pytest.mark.parametrize(
    ("minutes", "amount"),
    [(0, 0), (10, 0), (15, 0), (16, 500), (75, 500), (76, 1000), (130, 1000), (136, 1500)],
)
def test_amount(minutes, amount):
    assert amount_for(minutes, price_per_hour=500, grace_minutes=15) == amount


@pytest.mark.parametrize(
    ("closure", "age_s", "status", "reason"),
    [
        (None, 5, "free", None),
        (None, 30, "free", None),
        (None, 31, "unknown", "stale"),
        (None, None, "unknown", "stale"),
        ("snow", 5, "unavailable", "snow"),
        ("snow", 60, "unavailable", "snow"),
    ],
)
def test_displayed_state(closure, age_s, status, reason):
    shown = displayed_state(
        closure_reason=closure,
        detected=SpaceStatus.FREE if age_s is not None else None,
        detected_reason=None,
        observed_at=NOW - timedelta(seconds=age_s) if age_s is not None else None,
        now=NOW,
        limit=LIMIT,
    )
    assert (shown.status, shown.reason) == (status, reason)


def test_summary_counts_only_free_and_occupied():
    summary = summarize(list(SpaceStatus) + [SpaceStatus.FREE], NOW, NOW, LIMIT)
    assert (summary.free, summary.occupied) == (2, 1)


def test_stale_summary_has_no_numbers():
    summary = summarize([SpaceStatus.UNAVAILABLE], NOW - timedelta(seconds=31), NOW, LIMIT)
    assert (summary.free, summary.occupied) == (None, None)


@pytest.mark.parametrize(
    ("text", "plate"),
    [("777 aba 01", "777ABA01"), ("777АВА01", "777ABA01"), ("777AB01", "777AB01"), ("ABC", None)],
)
def test_plate(text, plate):
    assert normalize_plate(text) == plate


@pytest.mark.parametrize(
    ("text", "phone"),
    [
        ("8 701 123-45-67", "+77011234567"),
        ("+7 701 123 45 67", "+77011234567"),
        ("701 123", None),
        ("+7 912 123 45 67", None),
    ],
)
def test_phone(text, phone):
    assert normalize_phone(text) == phone
