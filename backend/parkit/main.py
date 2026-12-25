import asyncio
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager, suppress

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from . import (
    driver_api,
    ingest,
    operator_api,
    operator_auth,
    payments,
    public_api,
    test_provider,
)
from .config import Settings
from .deps import Db, utcnow
from .realtime import Hub
from .status import sweep

log = logging.getLogger("uvicorn.error")


async def _sweep_forever(app: FastAPI) -> None:
    while True:
        try:
            async with app.state.sessionmaker() as db:
                await sweep(db, app.state.hub, utcnow())
        except Exception:
            # For example the database restarts. Keep trying.
            log.exception("Freshness check failed")
        await asyncio.sleep(1)


@asynccontextmanager
async def _lifespan(app: FastAPI) -> AsyncIterator[None]:
    engine = create_async_engine(app.state.settings.database_url, pool_pre_ping=True)
    app.state.sessionmaker = async_sessionmaker(engine, expire_on_commit=False)
    sweeper = asyncio.create_task(_sweep_forever(app))
    yield
    sweeper.cancel()
    with suppress(asyncio.CancelledError):
        await sweeper
    await engine.dispose()


def create_app(settings: Settings | None = None) -> FastAPI:
    app = FastAPI(title="Parkit", version="0.1.0", lifespan=_lifespan)
    app.state.settings = settings or Settings()
    app.state.hub = Hub()
    # The app also runs in a browser. Tokens go in a header, not in cookies,
    # so other sites cannot act for a driver.
    app.add_middleware(
        CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"]
    )
    for module in (
        public_api,
        driver_api,
        payments,
        operator_auth,
        operator_api,
        ingest,
        test_provider,
    ):
        app.include_router(module.router)

    @app.get("/health", include_in_schema=False)
    async def health(db: Db) -> dict[str, str]:
        await db.execute(text("SELECT 1"))
        return {"status": "ok"}

    return app
