"""Payments (architecture, section 7.3). A session becomes Paid only from the
provider's signed webhook, and the database allows one live attempt per session."""

from typing import Annotated

from fastapi import APIRouter, Header, HTTPException, Request
from pydantic import ValidationError
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from . import provider, sessions
from .config import Settings
from .deps import CurrentDriver, Db, HubDep, SettingsDep, utcnow
from .models import ParkingSession, Payment, PaymentStatus, SessionState
from .realtime import Hub
from .schemas import PaymentOut, WebhookIn

router = APIRouter(prefix="/api/v1", tags=["payments"])


@router.post("/sessions/{session_id}/payments")
async def start_payment(
    session_id: int, driver: CurrentDriver, db: Db, request: Request
) -> PaymentOut:
    # The lock makes two quick taps run one after another.
    session = await db.scalar(
        select(ParkingSession)
        .where(ParkingSession.id == session_id, ParkingSession.driver_id == driver.id)
        .with_for_update(of=ParkingSession)
    )
    if session is None:
        raise HTTPException(404, "Сессия не найдена.")
    if session.state == SessionState.OPEN:
        raise HTTPException(409, "Оплатить можно после выезда.")
    if session.state not in (SessionState.AWAITING_PAYMENT, SessionState.PAYMENT_FAILED):
        raise HTTPException(409, "Эта стоянка уже оплачена.")

    payment = await db.scalar(
        select(Payment).where(
            Payment.session_id == session.id, Payment.status == PaymentStatus.PENDING
        )
    )
    if payment is None:
        attempt = 1 + await db.scalar(
            select(func.count()).select_from(Payment).where(Payment.session_id == session.id)
        )
        key = f"{session.id}:{session.amount}:{attempt}"
        payment = Payment(
            session_id=session.id,
            provider_payment_id=provider.create_payment(key, session.amount),
            idempotency_key=key,
            amount=session.amount,
            status=PaymentStatus.PENDING,
            created_at=utcnow(),
        )
        db.add(payment)
        await db.flush()
    out = PaymentOut(
        id=payment.id,
        session_id=session.id,
        amount=payment.amount,
        payment_url=str(request.url_for("payment_page", payment_id=payment.provider_payment_id)),
    )
    await db.commit()
    return out


@router.post("/payments/webhook", status_code=204)
async def webhook(
    request: Request,
    db: Db,
    hub: HubDep,
    settings: SettingsDep,
    x_signature: Annotated[str, Header()] = "",
) -> None:
    await handle_webhook(db, hub, settings, await request.body(), x_signature)


async def handle_webhook(
    db: AsyncSession, hub: Hub, settings: Settings, body: bytes, signature: str
) -> None:
    if not provider.signature_is_valid(settings.webhook_secret, body, signature):
        raise HTTPException(401, "Wrong signature")
    try:
        result = WebhookIn.model_validate_json(body)
    except ValidationError:
        raise HTTPException(422, "Wrong body") from None

    session = await db.scalar(
        select(ParkingSession)
        .join(Payment, Payment.session_id == ParkingSession.id)
        .where(Payment.provider_payment_id == result.payment_id)
        .with_for_update(of=ParkingSession)
    )
    if session is None:
        raise HTTPException(404, "Unknown payment")
    payment = await db.scalar(
        select(Payment).where(Payment.provider_payment_id == result.payment_id)
    )
    if payment.status != PaymentStatus.PENDING:
        return  # A duplicate webhook changes nothing (FR-25).

    now = utcnow()
    payment.status = PaymentStatus(result.status)
    payment.confirmed_at = now
    session.state = (
        SessionState.PAID
        if payment.status == PaymentStatus.SUCCEEDED
        else SessionState.PAYMENT_FAILED
    )
    driver_id = session.driver_id
    await db.commit()
    await sessions.publish_session(db, hub, driver_id, now)
