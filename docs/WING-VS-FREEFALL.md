# Wing compared with Freefall

Wing is Freefall plus hands-free extras and its own look. This page compares the two as of
20 December 2026. Wing's `wing` branch includes Freefall's latest `main` (commit `67d3757`).

## The short answer

Wing has every Freefall feature, because it runs the same brain with a few small changes. It
also adds a wake word, look-and-pinch clicking, dictation, and several screens per step.
"Hey Wing" works with whichever key you already use (Gemini, OpenAI or Groq), or with no key
using the Mac's own recognizer.

Freefall is still the more proven app. It has published benchmarks, a signed update feed and
real-world use. Neither app's download is notarized yet. Wing hasn't been benchmarked or
tested live with a microphone.

## Score out of 100

| Category (points) | Freefall | Wing before | Wing now |
|---|---|---|---|
| Task accuracy and planning (25): same brain; 87% on Freefall's best benchmark, Wing unmeasured | 21 | 21 | 21 |
| Models and keys (10): Groq added as a model (Qwen 3.8, 3 screenshots a request; not yet tried on real tasks) | 9 | 8 | 9 |
| Push-to-talk, Live, local speech (10) | 8 | 8 | 8 |
| Hands-free: wake word, follow-ups, stop (10) | 3 | 8 | 9 |
| Gaze, pinch, dictation (5) | 0 | 3 | 3 |
| Setup and permissions (10): hover help on every control, Hey Wing in setup, Freefall key import, Screen Recording fix | 7 | 5 | 8 |
| Install and updates (10) | 7 | 4 | 5 |
| Proven in real use: benchmarks, live testing (15) | 12 | 6 | 6 |
| Look and polish (5) | 4 | 4 | 4 |
| **Total** | **71** | **67** | **73** |

Wing's remaining gap is proof, not features. A live end-to-end run and a benchmark on Freefall's 30
tasks would show whether the extra screens raise accuracy, and could add up to 9 points. A notarized
download with signed updates would add up to 5 more.

## Everything Freefall does, Wing does

| Freefall feature | In Wing | Notes |
|---|---|---|
| Brain (planner, actions, safety gate, memory) | Same code | Small changes: the startup log names Wing.app, the ChatGPT sign-in check is stricter, the update feed can be renamed, and with several screens the model is told which one is current |
| Modes: Dry-run, Guide, Background, Drive | Yes | |
| Models: Gemini, OpenAI, Anthropic, OpenRouter, DeepSeek, local (Ollama), ChatGPT plan, Demo | Yes | Same Settings > Model |
| Push-to-talk (Control + Space) and typing | Yes | |
| Live mode (Gemini Live, OpenAI Realtime) | Yes | |
| Speech to text: cloud, Parakeet, Canary, Whisper on the Mac | Yes | |
| Spoken replies (system or OpenAI voice) | Yes | |
| Private mode (share one app only) | Yes | |
| Screens per step | 2 by default, up to 4 | Freefall sends 1. Wing sends the last 2 so the model sees what just changed, and always clicks on the newest. Settings > General > Screens per step (1 to 4) and Screen detail (1280, 1600 or 1920 px). Macs with 8 GB or less default to 1 |
| Drawings, guide arrows, overlays | Yes | |
| Installer (DMG with the brain inside) | Yes | `make dmg` builds `dist/Wing.dmg` (165 MB); `make dmg-check` passes. Ad-hoc signed, not notarized. `make install-app` puts a locally built Wing in /Applications |
| Automatic updates | Own feed | Checks Wing's GitHub releases (vuppalasaiganesh/Liltwing), so it is never offered Freefall's app. No signed Wing release exists yet |
| Windows and Linux previews | No | Wing's extras are macOS-only |

## What Wing adds

| Feature | How it works |
|---|---|
| "Hey Wing" wake word | The Mac listens for the name on its own. Then the request goes to your speech service and your model |
| Any speech service for hands-free | Automatic picks the key that matches your model (Gemini, OpenAI or Groq), then any saved key, then the Mac's own recognizer, which needs no key |
| Follow-ups | 30 seconds of follow-ups without saying the wake word again |
| "Wing stop" | Stops the current task by voice |
| Start on launch | Optional: Settings > Voice > "Start Hey Wing when Wing opens" |
| Look and click | Camera gaze plus "click that" or a pinch, processed on the Mac (preview; calibrate in the gaze lab) |
| Dictation | "Start dictation", "Scratch that", "Read it back", "Type draft", "Send it" then "Confirm send" |
| Look | Nothing-inspired cream and black with one red accent, dot-matrix headings and icon |
| Separate data | `~/.wing`, its own Keychain entries and settings, so it can run beside Freefall |
| Use Freefall's keys | First-run setup offers "Use your Freefall keys"; Settings > Keys has "Import keys from Freefall". macOS asks once per key |
| Screen Recording help | Wing makes a real capture request, so macOS lists it under Screen & System Audio Recording. If it's still missing, "Show Wing in Finder" helps you add it with + |
| Hover help | Point at any setting or button for a plain-language explanation of what it does |
| Groq option | Groq is a model choice in setup and Settings (Qwen 3.8, a vision model, capped at 3 screenshots a request), is in every key list, and is in the Hey Wing speech dropdown with a key box right there |
| Faster hands-free | One kept-open connection, warmed when Wing hears its name, and 16 kHz audio (a third smaller). Gemini median went from 4.9 s to 3.4 s in a small test |

## Hands-free in each app

| | Freefall | Wing |
|---|---|---|
| Start talking | Hold Control + Space, or turn on Live | Say "Hey Wing" (or use either Freefall way) |
| Keys needed | Your model's key | Your model's key; speech uses the same key or none |
| Cost per request | One speech call plus model calls | Same. The wake check is free and runs on the Mac |
| Privacy while idle | Microphone off unless held or Live | Microphone on; audio stays on the Mac until it hears "Hey Wing" |
| Who can command it | You, while you hold the keys | Anyone in earshot who says "Hey Wing" (confirmations still apply) |
| Drive mode | Yes | Push-to-talk only. Hands-free stays off in Drive, because a nearby voice could start it |

## Tests run on 20 December 2026

| Check | Freefall | Wing |
|---|---|---|
| Swift tests | 717 pass | 721 pass (4 new hands-free tests) |
| Python brain tests (5,222) | 21 fail on this Mac | 22 fail: the same 21, plus 1 that reads a workflow file Liltwing moved |
| Offline wake-word and voice replay | n/a | 30/30 pass |
| Gaze, pinch, selection and surface checks | n/a | Pass (synthetic) |
| Gemini transcription with a real key | Yes | Word-perfect on a test clip; the brain then turned it into the task "Open Safari and go to youtube.com" |
| Live microphone test with a real request | Done by Freefall's maintainer | Not yet done |

The 21 shared failures are the ChatGPT-plan (Codex CLI) tests and one speed bench. They fail the same
way on plain Freefall on this Mac because the Codex CLI isn't installed here. The extra Wing failure and
the skipped Windows installer tests read Freefall's GitHub workflow files, which Liltwing moved to
`docs/upstream/workflows/` so Freefall's release pipeline doesn't run on the fork.

## Which one to use

- **Daily driver with push-to-talk:** either. They plan and act the same way.
- **Hands-free:** Wing. Say "Hey Wing" with your Gemini key, or with no key using the Mac's recognizer.
- **More screen context:** Wing, with 2 to 4 screens per step. Costs a little more per step.
- **The most proven build:** Freefall, until Wing has a live test, a benchmark run and a notarized release.
