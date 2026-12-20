# Wing compared with Freefall

Wing is Freefall plus hands-free extras and its own look. This page compares the two as of
20 December 2026. Wing's `wing` branch includes Freefall's latest `main` (commit `67d3757`).

## The short answer

Wing has every Freefall feature, because it runs the same brain: only two small lines differ.
It also adds a wake word, look-and-pinch clicking and dictation. "Hey Wing" now works with
whichever key you already use (Gemini, OpenAI or Groq) or with no key at all, using the Mac's
own recognizer.

Freefall is still the more proven app. It has published benchmarks, a notarized installer and
automatic updates. Wing's installer is ad-hoc signed and it hasn't been benchmarked yet.

## Everything Freefall does, Wing does

| Freefall feature | In Wing | Notes |
|---|---|---|
| Brain (planner, actions, safety gate, memory) | Same code | 2 changed lines: the startup log names Wing.app, and the ChatGPT sign-in check is stricter |
| Modes: Dry-run, Guide, Background, Drive | Yes | |
| Models: Gemini, OpenAI, Anthropic, OpenRouter, DeepSeek, local (Ollama), ChatGPT plan, Demo | Yes | Same Settings > Model |
| Push-to-talk (Control + Space) and typing | Yes | |
| Live mode (Gemini Live, OpenAI Realtime) | Yes | |
| Speech to text: cloud, Parakeet, Canary, Whisper on the Mac | Yes | |
| Spoken replies (system or OpenAI voice) | Yes | |
| Private mode (share one app only) | Yes | |
| Screen frames per step | Same as Freefall | Only Macs with 8 GB or less get the lighter Liltwing setting |
| Drawings, guide arrows, overlays | Yes | |
| Installer (DMG with the brain inside) | Yes | `make dmg` builds `dist/Wing.dmg` (167 MB); `make dmg-check` passes. Ad-hoc signed, not notarized |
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
| Swift tests | 717 pass | 720 pass (3 new hands-free tests) |
| Python brain tests (5,222) | 21 fail on this Mac | 22 fail: the same 21, plus 1 that reads a workflow file Liltwing moved |
| Offline wake-word and voice replay | n/a | 30/30 pass |
| Gaze, pinch, selection and surface checks | n/a | Pass (synthetic) |
| Gemini transcription with a real key | Yes | Word-perfect in about 2.7 s on a test clip; the brain then turned it into the task "Open Safari and go to youtube.com" |
| Live microphone test with a real request | Done by Freefall's maintainer | Not yet done |

The 21 shared failures are the ChatGPT-plan (Codex CLI) tests and one speed bench. They fail the same
way on plain Freefall on this Mac because the Codex CLI isn't installed here. The extra Wing failure and
the skipped Windows installer tests read Freefall's GitHub workflow files, which Liltwing moved to
`docs/upstream/workflows/` so Freefall's release pipeline doesn't run on the fork.

## Which one to use

- **Daily driver with push-to-talk:** either. They plan and act the same way.
- **Hands-free:** Wing. Say "Hey Wing" with your Gemini key, or with no key using the Mac's recognizer.
- **The most proven build:** Freefall, until Wing has a signed, notarized release and its own benchmark run.
