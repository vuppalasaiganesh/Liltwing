"""Executable Python scripts for tests (a stub `codex` and the like)."""

import shlex
import stat
import sys
from pathlib import Path

# What /bin/sh adds to the environment of what it runs.
SH_ADDS = ("PWD", "OLDPWD", "SHLVL", "_")


def python_exe(exe: Path, body: str) -> Path:
    """Make `exe` a command that runs `body` with this Python, arguments and
    environment unchanged. A `#!` line cannot name a Python whose path has a
    space (macOS cuts it at the first space: ~/Library/Application Support/
    ...); then `exe` is a small sh script that runs `body` from a file beside
    it, without what sh adds to the environment."""
    if " " not in sys.executable:
        exe.write_text(f"#!{sys.executable}\n{body}", encoding="utf-8")
    else:
        script = exe.with_name(exe.name + ".py")
        script.write_text(body, encoding="utf-8")
        unset = " ".join(f"-u {name}" for name in SH_ADDS)
        python, path = shlex.quote(sys.executable), shlex.quote(str(script))
        exe.write_text(f'#!/bin/sh\nexec /usr/bin/env {unset} {python} {path} "$@"\n', encoding="utf-8")
    exe.chmod(exe.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return exe
