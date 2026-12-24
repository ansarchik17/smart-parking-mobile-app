"""Pretends to be the edge device with cameras: python -m parkit.simulator

It uses the same POST /ingest as the real device will, so the backend cannot
tell the difference. Type "help" to see the commands."""

import argparse
import os
import random
import shlex
import threading
import time
from datetime import UTC, datetime, timedelta

import httpx

HELP = """
  occupy A3        машина заняла место
  free A3          место освободилось
  full             занять все места
  in 777ABA01      машина въехала
  in 777ABA01 130  машина въехала 130 минут назад
  in ?             въезд, номер не распознан
  out 777ABA01     машина подъехала к выезду, после оплаты: уехала
  offline, online  камера пропала, вернулась
  traffic on, off  случайные машины
  quit             выход (для выхода из docker attach: Ctrl+P, Ctrl+Q)
"""

HEARTBEAT_S = 5
UNSEEN_LABEL = "A10"  # The camera cannot see this space.


class Camera:
    def __init__(self, client: httpx.Client, device_id: str, spaces: dict[str, int]) -> None:
        self._client = client
        self._device_id = device_id
        self._spaces = spaces
        self._lock = threading.Lock()
        self.occupied = {"A1", "A4", "A8", "B1", "B3", "B6"} & spaces.keys()
        self.online = True
        self.traffic = False

    def _post(self, **data: list[dict]) -> None:
        response = self._client.post("/api/v1/ingest", json={"device_id": self._device_id, **data})
        response.raise_for_status()

    def observe(self) -> None:
        if not self.online:
            return
        now = datetime.now(UTC).isoformat()
        with self._lock:
            observations = []
            for label, space_id in self._spaces.items():
                item = {"space_id": space_id, "observed_at": now}
                if label == UNSEEN_LABEL:
                    item |= {"state": "unknown", "reason": "view_lost"}
                else:
                    state = "occupied" if label in self.occupied else "free"
                    item |= {"state": state, "confidence": 0.97}
                observations.append(item)
            self._post(observations=observations)

    def gate(self, direction: str, plate: str, minutes_ago: float = 0) -> None:
        event = {
            "direction": direction,
            "recognized": plate != "?",
            "plate_text": None if plate == "?" else plate,
            "confidence": 0.3 if plate == "?" else 0.95,
            "occurred_at": (datetime.now(UTC) - timedelta(minutes=minutes_ago)).isoformat(),
        }
        self._post(gate_events=[event])

    def move_random_car(self) -> None:
        self.occupied ^= {random.choice([s for s in self._spaces if s != UNSEEN_LABEL])}

    def run_command(self, line: str) -> None:
        match shlex.split(line):
            case []:
                return
            case ["occupy" | "free" as action, label] if label.upper() in self._spaces:
                if action == "occupy":
                    self.occupied.add(label.upper())
                else:
                    self.occupied.discard(label.upper())
                self.observe()
            case ["full"]:
                self.occupied = set(self._spaces)
                self.observe()
            case ["in" | "out" as direction, plate]:
                self.gate(direction, plate)
            case ["in", plate, minutes] if minutes.isdecimal():
                self.gate("in", plate, int(minutes))
            case ["offline" | "online" as mode]:
                self.online = mode == "online"
                self.observe()
            case ["traffic", "on" | "off" as value]:
                self.traffic = value == "on"
            case _:
                print(HELP)
                return
        print("ok")

    def run_forever(self) -> None:
        while True:
            if self.traffic and random.random() < 0.5:
                self.move_random_car()
            try:
                self.observe()
            except httpx.HTTPError as error:
                print(f"Нет связи с сервером: {error}")
            time.sleep(HEARTBEAT_S)


def main() -> None:
    parser = argparse.ArgumentParser(description="Simulated cameras")
    parser.add_argument("--url", default="http://localhost:8000")
    parser.add_argument("--parking", type=int, default=1)
    parser.add_argument("--device", default="edge-01")
    parser.add_argument("--traffic", action="store_true", help="cars come and go at random")
    args = parser.parse_args()

    headers = {"Authorization": f"Bearer {os.environ['PARKIT_DEVICE_TOKEN']}"}
    with httpx.Client(base_url=args.url, headers=headers, timeout=5) as client:
        layout = client.get(f"/api/v1/parkings/{args.parking}/layout").raise_for_status().json()
        camera = Camera(client, args.device, {s["label"]: s["id"] for s in layout})
        camera.traffic = args.traffic
        worker = threading.Thread(target=camera.run_forever, daemon=True)
        worker.start()
        print(f"Камера работает, мест: {len(layout)}. Команды: help")
        while True:
            try:
                line = input("> ")
            except EOFError:
                worker.join()  # No keyboard: just keep sending.
                return
            except KeyboardInterrupt:
                return
            if line.strip() == "quit":
                return
            try:
                camera.run_command(line)
            except (httpx.HTTPError, ValueError) as error:
                print(f"Не получилось: {error}")


if __name__ == "__main__":
    main()
