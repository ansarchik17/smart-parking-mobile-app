"""The page of the stand-in payment provider. No card is asked for and no money moves."""

from typing import Literal

from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import HTMLResponse, RedirectResponse
from sqlalchemy import select

from . import provider
from .deps import Db, HubDep, SettingsDep
from .models import Payment, PaymentStatus
from .payments import handle_webhook
from .schemas import WebhookIn

router = APIRouter(prefix="/test-provider", include_in_schema=False)


PAGE = """<!doctype html>
<html lang="ru">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Тестовая оплата</title>
<style>
  body {{ font: 17px/1.5 system-ui, sans-serif; max-width: 26rem; margin: 0 auto;
         padding: 2rem 1rem; color: #1b1b1b; background: #fff }}
  h1 {{ font-size: 1.1rem; font-weight: 600; margin: 0 }}
  .amount {{ font-size: 2.5rem; font-weight: 700; margin: 1rem 0 }}
  button {{ font: inherit; width: 100%; padding: .9rem; margin-top: .75rem; border-radius: .6rem;
            border: 1px solid #1b1b1b; background: #fff; color: #1b1b1b; cursor: pointer }}
  button.main {{ background: #1b1b1b; color: #fff }}
</style>
<h1>Тестовый платёжный провайдер</h1>
<p class="amount">{amount} ₸</p>
{content}
</html>"""

FORM = """<p>Деньги не списываются. Выберите, какой картой оплатить.</p>
<form method="post" action="{id}/succeeded">
  <button class="main">Карта, оплата пройдёт</button>
</form>
<form method="post" action="{id}/declined">
  <button>Карта, банк откажет</button>
</form>"""

DONE = {
    PaymentStatus.SUCCEEDED: "<p>Оплата прошла. Вернитесь в приложение.</p>",
    PaymentStatus.CANCELLED: "<p>Платёж отменён, платить не нужно.</p>",
    PaymentStatus.DECLINED: (
        "<p>Банк отклонил оплату. Вернитесь в приложение и попробуйте ещё раз.</p>"
    ),
}


async def _get_payment(db: Db, payment_id: str) -> Payment:
    payment = await db.scalar(select(Payment).where(Payment.provider_payment_id == payment_id))
    if payment is None:
        raise HTTPException(404, "Платёж не найден.")
    return payment


@router.get("/{payment_id}", name="payment_page")
async def payment_page(payment_id: str, db: Db) -> HTMLResponse:
    payment = await _get_payment(db, payment_id)
    content = DONE.get(PaymentStatus(payment.status)) or FORM.format(id=payment_id)
    amount = f"{payment.amount:,}".replace(",", " ")
    return HTMLResponse(PAGE.format(amount=amount, content=content))


@router.post("/{payment_id}/{result}")
async def finish(
    request: Request,
    payment_id: str,
    result: Literal["succeeded", "declined"],
    db: Db,
    hub: HubDep,
    settings: SettingsDep,
) -> RedirectResponse:
    await _get_payment(db, payment_id)
    # The same signed body that a real provider would send to the webhook.
    body = WebhookIn(payment_id=payment_id, status=result).model_dump_json().encode()
    signature = provider.sign(settings.webhook_secret, body)
    await handle_webhook(db, hub, settings, body, signature)
    return RedirectResponse(request.url_for("payment_page", payment_id=payment_id), 303)
