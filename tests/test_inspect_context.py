"""Keep the planner's zooms and accessibility hints tied to the same region."""

import asyncio

import pytest

from freefall.types import DisplayGeometry, Frame

from test_guide import guide_brain
from brain_host import as_brain_host


@pytest.fixture(autouse=True)
def _mac_brain(monkeypatch):
    # The gates here (guide_brain) name macOS: the brain reads key names like a Mac
    # on every runner (tests/conftest.py).
    as_brain_host(monkeypatch, "macos")


@pytest.mark.parametrize("screens", [1, 2, 3])
def test_inspect_numbers_crops_after_the_actual_screen_frames(screens):
    brain, _ = guide_brain(["inspect 96 64 80 70\ninspect 4 5 10 8\n", 'say "OK"\n'])
    brain.cfg.frames_per_turn = 3
    frame = brain.ring.newest()
    for i in range(1, screens):
        brain.ring.push(Frame(frame.jpeg, frame.width, frame.height, 0.1 + i))
    asyncio.run(brain.run("Explain the fields"))

    call = brain.provider.calls[1]
    context = call["messages"][1].content
    assert call["images"] == screens + 2
    assert f"image {screens} for screen coordinates" in context
    assert f"Image {screens + 1} shows inspect (96, 64, 128, 96)" in context
    assert f"Image {screens + 2} shows inspect (4, 5, 14, 13)" in context


@pytest.mark.parametrize(
    ("region", "center"),
    [
        ("96 64 80 70", (112, 80)),  # clipped right and bottom
        ("-8 -4 20 14", (6, 5)),  # clipped left and top
        ("4 5 1 1", (4.5, 5.5)),  # one pixel
    ],
)
def test_inspect_queries_the_center_of_the_visible_pixels(region, center):
    brain, _ = guide_brain([f"inspect {region}\n", 'say "OK"\n'])
    brain.ring.newest().display = DisplayGeometry(1, -300, -50, 256, 192)
    seen = []
    brain.ax_chain = lambda x, y: seen.append((x, y)) or []
    asyncio.run(brain.run("Explain the field"))
    assert seen == [(-300 + 2 * center[0], -50 + 2 * center[1])]
    assert brain.provider.calls[1]["images"] == 2


def test_outside_inspect_does_not_report_an_unrelated_edge_control():
    brain, _ = guide_brain(["inspect 180 120 20 10\n", 'say "OK"\n'])
    brain.ring.newest().display = DisplayGeometry(1, 0, 0, 128, 96)
    seen = []
    brain.ax_chain = lambda x, y: seen.append((x, y)) or []
    asyncio.run(brain.run("Explain the field"))
    assert not seen
    call = brain.provider.calls[1]
    assert call["images"] == 1
    assert "outside the screenshot" in call["messages"][1].content


@pytest.mark.parametrize("screens", [1, 2, 3])
def test_a_capped_provider_keeps_the_newest_screen_and_numbers_what_it_sends(screens):
    sent, crops = 1, 2
    # Groq takes 3 images a request: with 2 zooms pending, only the newest screen goes.
    brain, _ = guide_brain(["inspect 96 64 80 70\ninspect 4 5 10 8\n", 'say "OK"\n'])
    brain.cfg.frames_per_turn = 3
    brain.provider.max_images = 3
    frame = brain.ring.newest()
    for i in range(1, screens):
        brain.ring.push(Frame(frame.jpeg, frame.width, frame.height, 0.1 + i))
    asyncio.run(brain.run("Explain the fields"))

    call = brain.provider.calls[1]
    context = call["messages"][1].content
    assert call["images"] == sent + crops == 3
    assert f"image {sent} for screen coordinates" in context
    assert f"Image {sent + 1} shows inspect (96, 64, 128, 96)" in context


def test_a_capped_provider_without_zooms_sends_the_newest_screens():
    brain, _ = guide_brain(['say "OK"\n'])
    brain.cfg.frames_per_turn = 4
    brain.provider.max_images = 3
    frame = brain.ring.newest()
    for i in range(1, 4):
        brain.ring.push(Frame(frame.jpeg, frame.width, frame.height, 0.1 + i))
    asyncio.run(brain.run("Explain the fields"))

    call = brain.provider.calls[0]
    assert call["images"] == 3
    assert "Images 1 to 3 are the last 3 screens" in call["messages"][1].content
