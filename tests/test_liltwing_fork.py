"""Release boundaries for the research fork. No credentials or installed applications."""
import plistlib
from pathlib import Path

from freefall.instant import match

ROOT = Path(__file__).resolve().parents[1]


def test_no_push_to_release_or_write_permissions():
    for wf in (ROOT / ".github/workflows").iterdir():
        text = wf.read_text()
        assert "workflow_dispatch:" in text
        assert "contents: read" in text
        for forbidden in ("push:", "release:", ": write", "secrets.", "gh release", "pull_request_target:"):
            assert forbidden not in text


def test_independent_identity():
    info = plistlib.loads((ROOT / "app/Resources/Freefall-Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == "dev.liltwing.mac"
    assert info["CFBundleDisplayName"] == "Liltwing"
    assert info["NSSpeechRecognitionUsageDescription"]
    assert info["NSMicrophoneUsageDescription"]


def test_browser_followup_only_sends_shortcut_to_browser():
    for app in ("Safari", "Google Chrome"):
        action = match("new tab", platform="macos", app=app)
        assert action.kind == "press" and action.keys == ("cmd", "t")
    assert match("new tab", platform="macos", app="Notes") is None
