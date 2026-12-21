"""A blinking text cursor does not make a click stale.

TextEdit, Groq's free plan: the line reached the client about 6 s after the
turn's frame (the model, then a 2.5 s risk check). The stale-target check
then compared the pixels around the click exactly, so in a document, where
the text cursor blinks next to the click, every click came back
`stale_target`, the brain planned again (another ~50 s rate-limit wait) and
the task never got past its first click.

The check now asks whether what is under the click differs from what the
model saw: JPEG noise and a blinking cursor (a short line a few px wide)
do not; a sheet, a scroll or a divider that moved still do.
"""

from io import BytesIO

from PIL import Image, ImageDraw

from freefall.commands import parse_line
from freefall.server.dispatch import stale
from freefall.types import Frame

LINE = "Wing test apples bananas cherries"


def frame(t, *, cursor_at=None, text_y=300, sheet=False, divider_x=None, quality=70):
    im = Image.new("RGB", (640, 400), "white")
    d = ImageDraw.Draw(im)
    d.text((100, text_y), LINE, fill="black")
    if cursor_at is not None:
        d.rectangle([cursor_at, 298, cursor_at + 1, 315], fill="black")
    if divider_x is not None:
        d.rectangle([divider_x, 100, divider_x + 1, 380], fill="gray")
    if sheet:
        d.rectangle([150, 250, 500, 380], fill=(236, 236, 236), outline="gray")
        d.text((180, 290), "Do you want to save?", fill="black")
    buf = BytesIO()
    im.save(buf, "JPEG", quality=quality)
    return Frame(buf.getvalue(), 640, 400, t, seq=int(t * 10))


def test_a_blinking_cursor_at_or_next_to_the_click_is_not_stale():
    seen = frame(1.0, cursor_at=304)
    for x in (300, 304, 306, 312):  # on the cursor, and next to it
        assert not stale(parse_line(f"click {x} 306"), seen, frame(7.0), 7.1), x
        assert not stale(parse_line(f"double {x} 306"), seen, frame(7.0), 7.1), x
    # Off in the model's frame, on in the newest: the same.
    assert not stale(parse_line("click 304 306"), frame(1.0), frame(7.0, cursor_at=304), 7.1)


def test_the_same_picture_encoded_again_is_not_stale():
    assert not stale(parse_line("click 200 306"), frame(1.0, quality=70), frame(7.0, quality=72), 7.1)


def test_a_sheet_over_the_target_is_stale():
    assert stale(parse_line("click 200 306"), frame(1.0), frame(7.0, sheet=True), 7.1)


def test_text_that_scrolled_under_the_target_is_stale():
    assert stale(parse_line("click 200 306"), frame(1.0), frame(7.0, text_y=318), 7.1)


def test_a_long_thin_line_that_moved_is_not_a_cursor():
    # A split-view divider dragged under the click: thin, but far taller than a cursor.
    assert stale(parse_line("click 304 306"), frame(1.0), frame(7.0, divider_x=304), 7.1)


def test_a_drag_across_a_changed_span_is_stale():
    assert stale(parse_line("drag 120 306 400 306"), frame(1.0), frame(7.0, sheet=True), 7.1)
