"""Payment provider in test mode. A real provider replaces this file and test_provider.py."""

import hashlib
import hmac
import uuid


def create_payment(idempotency_key: str, amount: int) -> str:
    """Returns the provider's payment id. It is random: whoever knows it can open the page."""
    return uuid.uuid4().hex


def sign(secret: str, body: bytes) -> str:
    return hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()


def signature_is_valid(secret: str, body: bytes, signature: str) -> bool:
    return hmac.compare_digest(sign(secret, body).encode(), signature.encode())
