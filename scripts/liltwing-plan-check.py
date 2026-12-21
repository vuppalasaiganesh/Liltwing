"""Opt-in ChatGPT plan integration check, with generated pixels only."""

import asyncio
import io
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw

from freefall.config import Config
from freefall.providers import get_provider
from freefall.providers.chatgpt import close_all, find_codex, login_status
from freefall.types import Frame, Message


async def check():
    with tempfile.TemporaryDirectory() as root:
        cfg = Config(data_dir=str(Path(root)))
        cli = find_codex(cfg)
        if not cli or login_status(cli) != "chatgpt":
            raise SystemExit("ChatGPT sign-in required. Skipped.")
        image = Image.new("RGB", (640, 360), "white")
        draw = ImageDraw.Draw(image)
        draw.rectangle((80, 120, 250, 240), fill="green")
        draw.rectangle((390, 120, 560, 240), fill="orange")
        output = io.BytesIO()
        image.save(output, "JPEG")
        messages = [
            Message("system", "Use only done with the requested answer. Do not take any actions."),
            Message("user", "Which side of this image has the orange rectangle? Answer left or right."),
        ]
        try:
            planner = get_provider("chatgpt:default", cfg)
            frames = [Frame(output.getvalue(), 640, 360, 0)]
            lines = [line async for line in planner.stream(messages, images=frames)]
            if len(lines) != 1 or not lines[0].startswith("done ") or "right" not in lines[0].lower():
                raise SystemExit("Unexpected response. No commands dispatched.")
            print("Plan authenticated. Synthetic visual check passed. No executor attached.")
        finally:
            await close_all()


if __name__ == "__main__":
    asyncio.run(asyncio.wait_for(check(), 75))
