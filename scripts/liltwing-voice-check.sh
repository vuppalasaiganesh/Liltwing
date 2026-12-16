#!/bin/bash
# Local speech synthesis into files. No speaker playback or microphone.
set -eu
cd "$(dirname "$0")/../app"
mkdir -p .build/cache
tmp="$(mktemp -d "$PWD/.build/voice-test.XXXXXXXX")"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$tmp"' EXIT
say -o "$tmp/click.wav" --file-format=WAVE --data-format=LEI16@24000 "Click that"
say -o "$tmp/select.wav" --file-format=WAVE --data-format=LEI16@24000 "Select that"
python3 - "$tmp" <<'PY'
import pathlib
import sys
import wave

base = pathlib.Path(sys.argv[1])
with (base / 'commands.pcm').open('wb') as stream:
    for name in ('click', 'select'):
        with wave.open(str(base / (name + '.wav')), 'rb') as audio:
            assert audio.getnframes() > 2000 and audio.getnchannels() == 1
            assert audio.getframerate() == 24000 and audio.getsampwidth() == 2
            stream.write(audio.readframes(audio.getnframes()))
            stream.write(bytes(28800))
PY
swiftc -module-cache-path .build/cache Sources/FreefallCore/{Liltwing,WingGaze,WingSelection}.swift \
  ../scripts/WingSelectionChecks.swift -o "$tmp/check"
"$tmp/check" "$tmp/commands.pcm"
