"""Live updates over WebSocket. Subscribers are kept in memory, so the backend
must run as one process (one uvicorn worker), as planned for the pilot."""

import asyncio
from collections import defaultdict
from collections.abc import Hashable
from contextlib import suppress

from fastapi import WebSocket, WebSocketDisconnect
from pydantic import BaseModel


class Subscriber:
    def __init__(self) -> None:
        self.queue: asyncio.Queue[str | None] = asyncio.Queue(maxsize=50)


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

    def publish(self, topic: Hashable, message: BaseModel) -> None:
        text = message.model_dump_json()
        for subscriber in list(self._subscribers.get(topic, ())):
            if subscriber.queue.full():
                # The phone does not read. Drop the connection: after it
                # reconnects it gets a new snapshot.
                while not subscriber.queue.empty():
                    subscriber.queue.get_nowait()
                subscriber.queue.put_nowait(None)
                self.unsubscribe(topic, subscriber)
            else:
                subscriber.queue.put_nowait(text)


async def stream(socket: WebSocket, subscriber: Subscriber) -> None:
    """Sends queued messages until the client leaves or falls behind."""

    async def send() -> None:
        while (text := await subscriber.queue.get()) is not None:
            await socket.send_text(text)
        await socket.close(code=1013)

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
