"""Live updates over WebSocket. Subscribers are kept in memory, so the backend
must run as one process (one uvicorn worker), as planned for the pilot."""

import asyncio
from collections import defaultdict
from collections.abc import Hashable
from contextlib import suppress

from fastapi import WebSocket, WebSocketDisconnect
from pydantic import BaseModel, ValidationError


class Subscriber:
    def __init__(self) -> None:
        self.queue: asyncio.Queue[str | None] = asyncio.Queue(maxsize=50)
        self.close_code = 1013

    def close(self, code: int) -> None:
        """Drops what is waiting and closes the connection."""
        while not self.queue.empty():
            self.queue.get_nowait()
        self.close_code = code
        self.queue.put_nowait(None)


class Hub:
    """Topics are ("parking", id) and ("driver", id)."""

    def __init__(self) -> None:
        self._subscribers: defaultdict[Hashable, set[Subscriber]] = defaultdict(set)

    def subscribe(self, topic: Hashable) -> Subscriber:
        subscriber = Subscriber()
        self._subscribers[topic].add(subscriber)
        return subscriber

    def unsubscribe(self, topic: Hashable, subscriber: Subscriber) -> None:
        self._subscribers[topic].discard(subscriber)
        if not self._subscribers[topic]:
            del self._subscribers[topic]

    def has_subscribers(self, topic: Hashable) -> bool:
        return topic in self._subscribers

    def publish(self, topic: Hashable, message: BaseModel) -> None:
        text = message.model_dump_json()
        for subscriber in list(self._subscribers.get(topic, ())):
            if subscriber.queue.full():
                # The phone does not read. Drop the connection: after it
                # reconnects it gets a new snapshot.
                subscriber.close(1013)
                self.unsubscribe(topic, subscriber)
            else:
                subscriber.queue.put_nowait(text)


class _Auth(BaseModel):
    token: str


async def receive_token(socket: WebSocket) -> str | None:
    """Private channels start with the message {"token": "..."}: browsers cannot
    set headers here, and tokens in the address end up in server logs.
    Without a valid message closes the connection and returns None."""
    try:
        async with asyncio.timeout(10):
            return _Auth.model_validate_json(await socket.receive_text()).token
    except WebSocketDisconnect:
        return None
    except (ValidationError, TimeoutError, KeyError):
        await socket.close(code=4401)
        return None


async def stream(socket: WebSocket, subscriber: Subscriber) -> None:
    """Sends queued messages until the client leaves or falls behind."""

    async def send() -> None:
        while (text := await subscriber.queue.get()) is not None:
            await socket.send_text(text)
        await socket.close(code=subscriber.close_code)

    async def wait_for_disconnect() -> None:
        while (await socket.receive())["type"] != "websocket.disconnect":
            pass

    tasks = {asyncio.create_task(send()), asyncio.create_task(wait_for_disconnect())}
    try:
        await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
    finally:
        for task in tasks:
            task.cancel()
        for task in tasks:
            with suppress(asyncio.CancelledError, WebSocketDisconnect, RuntimeError):
                await task
