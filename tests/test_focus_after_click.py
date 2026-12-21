"""Typing words after a click, with no element table (Screen capture).

Typed text with a space asks when nothing names the focused element, since a
space presses a focused button. The check runs while the model is still
writing, before the click in front of the text has run, so `click` then
`type "two words"` always asked, and with the 3 s countdown most typing was
refused. Now the line waits for the client's focus report after the click:
a text field or text area of the app the keys go to lets it run. Anything
else still asks. Replayed with the fake planner; no real model is called.
"""

import asyncio
import json

from freefall.providers.fake import FakeProvider

from brain_host import as_brain_host
from test_elements import client
from test_server import send

TEXT_AREA = dict(role="AXTextArea", title="")
STATE = dict(held=[], frontmost_app="TextEdit", pointer=dict(x=1, y=1))


async def replay(monkeypatch, script, focus=None, bundle="com.apple.TextEdit", after_s=1.3):
    """Run the fake planner's `script` with no element table. `after_s` after
    each command ran, the client reports `focus` (None: no report), read
    after that command, with `bundle` as the app keys go to (None: keys
    go to an app that is not in front). Every confirmation is refused.
    Returns (lines run, confirmations)."""
    monkeypatch.setenv("FREEFALL_FAKE_ANSWERS", json.dumps({"risk": 0.1, "step_done": 1.0}))
    planner = FakeProvider(script=[script])
    monkeypatch.setattr("freefall.server.session.get_provider", lambda *_: planner)
    ran, asked, later = [], [], []
    as_brain_host(monkeypatch, "macos")

    async def report(ws, cmd_id):
        await asyncio.sleep(after_s)
        state = dict(STATE, ax_focus=dict(focus, after_cmd=cmd_id))
        if bundle:
            state["frontmost_bundle"] = bundle
        await send(ws, "client.state", **state)

    async with client(decider="fake", platform="macos") as (ws, s):
        # Like the app, which reports focus from the start: an older focus.
        first = dict(STATE, ax_focus=dict(role="AXButton", title="Earlier")) if focus is not None else STATE
        await send(ws, "client.state", **first)
        await asyncio.sleep(0.05)
        await send(ws, "input.text.append", text="Type the words in TextEdit.")
        async with asyncio.timeout(10):
            while True:
                event = json.loads(await ws.recv())
                kind, data = event["type"], event["data"]
                if kind == "computer.commands":
                    for c in data["cmds"]:
                        ran.append(c["line"])
                        await send(ws, "computer.command.results", results=[dict(cmd_id=c["cmd_id"], at=1, ok=True)])
                        if focus is not None:
                            # Like the app: a fresh read after each command.
                            later.append(asyncio.create_task(report(ws, c["cmd_id"])))
                elif kind == "confirm.request":
                    asked.append(data["summary"])
                    await send(ws, "confirm.reply", confirm_id=data["confirm_id"], approved=False)
                elif kind == "task.updated" and data.get("state") in ("done", "failed", "stopped", "cancelled"):
                    for t in later:
                        t.cancel()
                    return ran, asked


def run(monkeypatch, *args, **kw):
    return asyncio.run(replay(monkeypatch, *args, **kw))


def test_words_typed_into_the_text_area_a_click_focused_run(monkeypatch):
    ran, asked = run(monkeypatch, 'click 60 50\ntype "Wing test apples"\ndone "typed"\n', focus=TEXT_AREA)
    assert asked == []
    assert ran[:2] == ["click 60 50", 'type "Wing test apples"']


def test_a_search_field_counts_too(monkeypatch):
    ran, asked = run(
        monkeypatch, 'click 60 50\ntype "two words"\ndone "ok"\n', focus=dict(role="AXSearchField", title="Search")
    )
    assert asked == [] and 'type "two words"' in ran


def test_words_typed_while_a_button_has_focus_still_ask(monkeypatch):
    ran, asked = run(
        monkeypatch, 'click 60 50\ntype "two words"\ndone "ok"\n', focus=dict(role="AXButton", title="Options")
    )
    assert asked == ['type "two words" (the focused element is unknown)']
    assert 'type "two words"' not in ran


def test_a_field_whose_name_asks_still_asks(monkeypatch):
    ran, asked = run(
        monkeypatch, 'click 60 50\ntype "two words"\ndone "ok"\n', focus=dict(role="AXTextField", title="Send")
    )
    assert len(asked) == 1 and 'type "two words"' not in ran


def test_no_focus_report_still_asks(monkeypatch):
    ran, asked = run(monkeypatch, 'click 60 50\ntype "two words"\ndone "ok"\n')
    assert asked == ['type "two words" (the focused element is unknown)']


def test_keys_going_to_an_app_that_is_not_in_front_still_ask(monkeypatch):
    # The report reads the app in front; keys go elsewhere (Background mode
    # with another window in front): it says nothing about where they land.
    ran, asked = run(monkeypatch, 'click 60 50\ntype "two words"\ndone "ok"\n', focus=TEXT_AREA, bundle=None)
    assert asked == ['type "two words" (the focused element is unknown)']


def test_a_tab_in_the_text_still_asks(monkeypatch):
    # Tab can move focus out of the field mid-text: what the space after it
    # presses is unknown.
    ran, asked = run(monkeypatch, 'click 60 50\ntype "a\\tb c"\ndone "ok"\n', focus=TEXT_AREA)
    assert len(asked) == 1 and not any(line.startswith("type") for line in ran)


def test_a_report_too_late_still_asks(monkeypatch):
    ran, asked = run(monkeypatch, 'click 60 50\ntype "two words"\ndone "ok"\n', focus=TEXT_AREA, after_s=4.0)
    assert asked == ['type "two words" (the focused element is unknown)']


def test_return_in_the_find_field_runs(monkeypatch):
    # TextEdit's Find: cmd+f, the word, Return. The field reports as a search field.
    ran, asked = run(
        monkeypatch,
        'press cmd+f\ntype "bananas"\npress return\ndone "found"\n',
        focus=dict(role="AXSearchField", title=""),
    )
    assert asked == [] and "press return" in ran


def test_return_in_a_document_of_an_editor_app_runs(monkeypatch):
    ran, asked = run(monkeypatch, 'click 60 50\npress return\ndone "new line"\n', focus=TEXT_AREA)
    assert asked == [] and "press return" in ran


def test_return_in_a_text_area_of_another_app_still_asks(monkeypatch):
    # A chat box is a text area too: Return sends there.
    ran, asked = run(
        monkeypatch, 'click 60 50\npress return\ndone "sent"\n', focus=TEXT_AREA, bundle="com.tinyspeck.slackmacgap"
    )
    assert len(asked) == 1 and "press return" not in ran


def test_space_on_a_focused_delete_button_still_asks(monkeypatch):
    ran, asked = run(
        monkeypatch, 'click 60 50\npress space\ndone "x"\n', focus=dict(role="AXButton", title="Delete selected")
    )
    assert asked == ['press space (button "Delete selected")'] and "press space" not in ran
