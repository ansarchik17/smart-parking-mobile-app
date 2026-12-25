from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Read from environment variables with the PARKIT_ prefix."""

    model_config = SettingsConfigDict(env_prefix="PARKIT_")

    database_url: str = "postgresql+psycopg://parkit:parkit@localhost:5432/parkit"
    device_token: str = Field(min_length=8)
    webhook_secret: str = Field(min_length=8)
    # If set, every SMS code is this one. For demos only: with it, anyone can
    # sign in with any phone number.
    demo_sms_code: str | None = None
    # If set, the seed creates the operator "operator" with this password.
    demo_operator_password: str | None = None
