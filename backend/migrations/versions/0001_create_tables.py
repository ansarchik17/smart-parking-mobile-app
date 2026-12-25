"""Create tables"""

import sqlalchemy as sa
from alembic import op

revision = "0001"
down_revision = None


def upgrade() -> None:
    op.create_table(
        "driver",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("phone", sa.String(), nullable=False),
        sa.Column("consent_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_driver")),
        sa.UniqueConstraint("phone", name=op.f("uq_driver_phone")),
    )
    op.create_table(
        "parking",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("name", sa.String(), nullable=False),
        sa.Column("lat", sa.Double(), nullable=False),
        sa.Column("lon", sa.Double(), nullable=False),
        sa.Column("entry_mode", sa.String(), nullable=False),
        sa.Column("freshness_limit_s", sa.Integer(), nullable=False),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_parking")),
    )
    op.create_table(
        "sms_code",
        sa.Column("phone", sa.String(), nullable=False),
        sa.Column("code", sa.String(), nullable=True),
        sa.Column("sent_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("failed_attempts", sa.Integer(), nullable=False),
        sa.Column("locked_until", sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint("phone", name=op.f("pk_sms_code")),
    )
    op.create_table(
        "device",
        sa.Column("id", sa.String(), nullable=False),
        sa.Column("parking_id", sa.Integer(), nullable=False),
        sa.Column("token_hash", sa.String(), nullable=False),
        sa.Column("last_seen_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("clock_error", sa.Boolean(), nullable=False),
        sa.ForeignKeyConstraint(["parking_id"], ["parking.id"], name=op.f("fk_device_parking_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_device")),
        sa.UniqueConstraint("token_hash", name=op.f("uq_device_token_hash")),
    )
    op.create_table(
        "driver_token",
        sa.Column("token_hash", sa.String(), nullable=False),
        sa.Column("driver_id", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["driver_id"], ["driver.id"], name=op.f("fk_driver_token_driver_id")
        ),
        sa.PrimaryKeyConstraint("token_hash", name=op.f("pk_driver_token")),
    )
    op.create_table(
        "space",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("parking_id", sa.Integer(), nullable=False),
        sa.Column("label", sa.String(), nullable=False),
        sa.Column("map_x", sa.Double(), nullable=False),
        sa.Column("map_y", sa.Double(), nullable=False),
        sa.Column("distance_from_entrance_m", sa.Integer(), nullable=False),
        sa.ForeignKeyConstraint(["parking_id"], ["parking.id"], name=op.f("fk_space_parking_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_space")),
    )
    op.create_index(op.f("ix_space_parking_id"), "space", ["parking_id"], unique=False)
    op.create_table(
        "tariff",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("parking_id", sa.Integer(), nullable=False),
        sa.Column("price_per_hour", sa.Integer(), nullable=False),
        sa.Column("rounding_grace_min", sa.Integer(), nullable=False),
        sa.Column("valid_from", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["parking_id"], ["parking.id"], name=op.f("fk_tariff_parking_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_tariff")),
    )
    op.create_table(
        "vehicle",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("driver_id", sa.Integer(), nullable=False),
        sa.Column("plate", sa.String(), nullable=False),
        sa.ForeignKeyConstraint(["driver_id"], ["driver.id"], name=op.f("fk_vehicle_driver_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_vehicle")),
        sa.UniqueConstraint("driver_id", name=op.f("uq_vehicle_driver_id")),
        sa.UniqueConstraint("plate", name=op.f("uq_vehicle_plate")),
    )
    op.create_table(
        "closure",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("space_id", sa.Integer(), nullable=False),
        sa.Column("reason", sa.String(), nullable=False),
        sa.Column("opened_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(["space_id"], ["space.id"], name=op.f("fk_closure_space_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_closure")),
    )
    op.create_index(op.f("ix_closure_space_id"), "closure", ["space_id"], unique=False)
    op.create_table(
        "gate_event",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("device_id", sa.String(), nullable=False),
        sa.Column("direction", sa.String(), nullable=False),
        sa.Column("plate_text", sa.String(), nullable=True),
        sa.Column("confidence", sa.Double(), nullable=True),
        sa.Column("recognized", sa.Boolean(), nullable=False),
        sa.Column("occurred_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["device_id"], ["device.id"], name=op.f("fk_gate_event_device_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_gate_event")),
        sa.UniqueConstraint(
            "device_id", "direction", "occurred_at", name=op.f("uq_gate_event_device_id")
        ),
    )
    op.create_table(
        "parking_session",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("parking_id", sa.Integer(), nullable=False),
        sa.Column("driver_id", sa.Integer(), nullable=True),
        sa.Column("plate", sa.String(), nullable=True),
        sa.Column("entry_method", sa.String(), nullable=False),
        sa.Column("entry_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("exit_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("duration_min", sa.Integer(), nullable=True),
        sa.Column("amount", sa.Integer(), nullable=True),
        sa.Column("tariff_id", sa.Integer(), nullable=False),
        sa.Column("state", sa.String(), nullable=False),
        sa.Column("closed_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(
            ["driver_id"], ["driver.id"], name=op.f("fk_parking_session_driver_id")
        ),
        sa.ForeignKeyConstraint(
            ["parking_id"], ["parking.id"], name=op.f("fk_parking_session_parking_id")
        ),
        sa.ForeignKeyConstraint(
            ["tariff_id"], ["tariff.id"], name=op.f("fk_parking_session_tariff_id")
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_parking_session")),
    )
    op.create_index(
        "ix_parking_session_driver", "parking_session", ["driver_id", "id"], unique=False
    )
    op.create_index(
        "uq_parking_session_active_driver",
        "parking_session",
        ["driver_id"],
        unique=True,
        postgresql_where=sa.text("state IN ('open', 'awaiting_payment', 'payment_failed')"),
    )
    op.create_index(
        "uq_parking_session_active_plate",
        "parking_session",
        ["plate"],
        unique=True,
        postgresql_where=sa.text("state IN ('open', 'awaiting_payment', 'payment_failed')"),
    )
    op.create_table(
        "space_state",
        sa.Column("space_id", sa.Integer(), nullable=False),
        sa.Column("detected", sa.String(), nullable=True),
        sa.Column("detected_reason", sa.String(), nullable=True),
        sa.Column("confidence", sa.Double(), nullable=True),
        sa.Column("observed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("shown", sa.String(), nullable=False),
        sa.Column("source", sa.String(), nullable=False),
        sa.Column("reason", sa.String(), nullable=True),
        sa.ForeignKeyConstraint(["space_id"], ["space.id"], name=op.f("fk_space_state_space_id")),
        sa.PrimaryKeyConstraint("space_id", name=op.f("pk_space_state")),
    )
    op.create_table(
        "state_history",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("space_id", sa.Integer(), nullable=False),
        sa.Column("state", sa.String(), nullable=False),
        sa.Column("source", sa.String(), nullable=False),
        sa.Column("reason", sa.String(), nullable=True),
        sa.Column("started_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["space_id"], ["space.id"], name=op.f("fk_state_history_space_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_state_history")),
    )
    op.create_index(
        "ix_state_history_space_time", "state_history", ["space_id", "started_at"], unique=False
    )
    op.create_table(
        "payment",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("session_id", sa.Integer(), nullable=False),
        sa.Column("provider_payment_id", sa.String(), nullable=False),
        sa.Column("idempotency_key", sa.String(), nullable=False),
        sa.Column("amount", sa.Integer(), nullable=False),
        sa.Column("status", sa.String(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("confirmed_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(
            ["session_id"], ["parking_session.id"], name=op.f("fk_payment_session_id")
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_payment")),
        sa.UniqueConstraint("idempotency_key", name=op.f("uq_payment_idempotency_key")),
        sa.UniqueConstraint("provider_payment_id", name=op.f("uq_payment_provider_payment_id")),
    )
    op.create_index(op.f("ix_payment_session_id"), "payment", ["session_id"], unique=False)
    op.create_index(
        "uq_payment_one_live_attempt",
        "payment",
        ["session_id"],
        unique=True,
        postgresql_where=sa.text("status IN ('pending', 'succeeded')"),
    )


def downgrade() -> None:
    op.drop_index(
        "uq_payment_one_live_attempt",
        table_name="payment",
        postgresql_where=sa.text("status IN ('pending', 'succeeded')"),
    )
    op.drop_index(op.f("ix_payment_session_id"), table_name="payment")
    op.drop_table("payment")
    op.drop_index("ix_state_history_space_time", table_name="state_history")
    op.drop_table("state_history")
    op.drop_table("space_state")
    op.drop_index(
        "uq_parking_session_active_plate",
        table_name="parking_session",
        postgresql_where=sa.text("state IN ('open', 'awaiting_payment', 'payment_failed')"),
    )
    op.drop_index(
        "uq_parking_session_active_driver",
        table_name="parking_session",
        postgresql_where=sa.text("state IN ('open', 'awaiting_payment', 'payment_failed')"),
    )
    op.drop_index("ix_parking_session_driver", table_name="parking_session")
    op.drop_table("parking_session")
    op.drop_table("gate_event")
    op.drop_index(op.f("ix_closure_space_id"), table_name="closure")
    op.drop_table("closure")
    op.drop_table("vehicle")
    op.drop_table("tariff")
    op.drop_index(op.f("ix_space_parking_id"), table_name="space")
    op.drop_table("space")
    op.drop_table("driver_token")
    op.drop_table("device")
    op.drop_table("sms_code")
    op.drop_table("parking")
    op.drop_table("driver")
