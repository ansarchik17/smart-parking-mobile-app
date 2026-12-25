"""SMS gateway. No provider is chosen yet, so the code goes to the server log."""

import logging

log = logging.getLogger("uvicorn.error")


async def send_code(phone: str, code: str) -> None:
    log.info("SMS to %s: your Parkit code is %s", phone, code)
