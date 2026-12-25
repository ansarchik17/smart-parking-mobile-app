"""Add operator tables"""

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision = "0002"
down_revision = "0001"


def upgrade() -> None:
    op.create_table(
        "user_account",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("login", sa.String(), nullable=False),
        sa.Column("password_hash", sa.String(), nullable=False),
        sa.Column("failed_attempts", sa.Integer(), nullable=False),
        sa.Column("locked_until", sa.DateTime(timezone=True), nullable=True),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_user_account")),
        sa.UniqueConstraint("login", name=op.f("uq_user_account_login")),
    )
    op.create_table(
        "audit_log",
        sa.Column("id", sa.BigInteger(), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("parking_id", sa.Integer(), nullable=False),
        sa.Column("action", sa.String(), nullable=False),
        sa.Column("target", sa.String(), nullable=False),
        sa.Column(
            "before", postgresql.JSONB(none_as_null=True, astext_type=sa.Text()), nullable=True
        ),
        sa.Column(
            "after", postgresql.JSONB(none_as_null=True, astext_type=sa.Text()), nullable=True
        ),
        sa.Column("reason", sa.String(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["parking_id"], ["parking.id"], name=op.f("fk_audit_log_parking_id")
        ),
        sa.ForeignKeyConstraint(
            ["user_id"], ["user_account.id"], name=op.f("fk_audit_log_user_id")
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_audit_log")),
    )
    op.create_index(op.f("ix_audit_log_parking_id"), "audit_log", ["parking_id"], unique=False)
    op.create_table(
        "user_parking",
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("parking_id", sa.Integer(), nullable=False),
        sa.ForeignKeyConstraint(
            ["parking_id"], ["parking.id"], name=op.f("fk_user_parking_parking_id")
        ),
        sa.ForeignKeyConstraint(
            ["user_id"], ["user_account.id"], name=op.f("fk_user_parking_user_id")
        ),
        sa.PrimaryKeyConstraint("user_id", "parking_id", name=op.f("pk_user_parking")),
    )
    op.create_table(
        "user_token",
        sa.Column("token_hash", sa.String(), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("last_used_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["user_id"], ["user_account.id"], name=op.f("fk_user_token_user_id")
        ),
        sa.PrimaryKeyConstraint("token_hash", name=op.f("pk_user_token")),
    )
    op.create_table(
        "correction",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("space_id", sa.Integer(), nullable=False),
        sa.Column("detected_state", sa.String(), nullable=False),
        sa.Column("corrected_state", sa.String(), nullable=False),
        sa.Column("reason", sa.String(), nullable=False),
        sa.Column("created_by", sa.Integer(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("removed_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(
            ["created_by"], ["user_account.id"], name=op.f("fk_correction_created_by")
        ),
        sa.ForeignKeyConstraint(["space_id"], ["space.id"], name=op.f("fk_correction_space_id")),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_correction")),
    )
    op.create_index(op.f("ix_correction_space_id"), "correction", ["space_id"], unique=False)
    op.create_table(
        "barrier_event",
        sa.Column("id", sa.Integer(), nullable=False),
        sa.Column("session_id", sa.Integer(), nullable=False),
        sa.Column("reason", sa.String(), nullable=False),
        sa.Column("user_id", sa.Integer(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(
            ["session_id"], ["parking_session.id"], name=op.f("fk_barrier_event_session_id")
        ),
        sa.ForeignKeyConstraint(
            ["user_id"], ["user_account.id"], name=op.f("fk_barrier_event_user_id")
        ),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_barrier_event")),
    )
    op.create_index(
        op.f("ix_barrier_event_session_id"), "barrier_event", ["session_id"], unique=False
    )
    op.add_column("closure", sa.Column("opened_by", sa.Integer(), nullable=True))
    op.add_column("closure", sa.Column("closed_by", sa.Integer(), nullable=True))
    op.create_foreign_key(
        op.f("fk_closure_closed_by"), "closure", "user_account", ["closed_by"], ["id"]
    )
    op.create_foreign_key(
        op.f("fk_closure_opened_by"), "closure", "user_account", ["opened_by"], ["id"]
    )
    op.execute("""
        CREATE FUNCTION forbid_audit_change() RETURNS trigger LANGUAGE plpgsql AS $$
        BEGIN
            RAISE EXCEPTION 'audit_log is append-only';
        END $$
    """)
    op.execute("""
        CREATE TRIGGER audit_log_append_only BEFORE UPDATE OR DELETE ON audit_log
        FOR EACH ROW EXECUTE FUNCTION forbid_audit_change()
    """)


def downgrade() -> None:
    op.drop_constraint(op.f("fk_closure_opened_by"), "closure", type_="foreignkey")
    op.drop_constraint(op.f("fk_closure_closed_by"), "closure", type_="foreignkey")
    op.drop_column("closure", "closed_by")
    op.drop_column("closure", "opened_by")
    op.drop_index(op.f("ix_barrier_event_session_id"), table_name="barrier_event")
    op.drop_table("barrier_event")
    op.drop_index(op.f("ix_correction_space_id"), table_name="correction")
    op.drop_table("correction")
    op.drop_table("user_token")
    op.drop_table("user_parking")
    op.drop_index(op.f("ix_audit_log_parking_id"), table_name="audit_log")
    op.drop_table("audit_log")
    op.execute("DROP FUNCTION forbid_audit_change")
    op.drop_table("user_account")
