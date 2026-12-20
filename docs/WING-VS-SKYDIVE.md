# Wing compared with OpenAI Skydive

Wing is a hands-free Mac assistant built on [Freefall](https://github.com/walidboulanouar/freefall)
(MIT), through the Liltwing fork. OpenAI Skydive is the voice and screen agent inside the
ChatGPT desktop app for Mac, launched on 14 December 2026.

Skydive facts come from press coverage of its launch, not from running it. Wing facts come from this
repository as of 20 December 2026: the build, 717 Swift tests, and 30 offline voice-logic cases
(`scripts/liltwing-check.sh`). Neither app's real-world accuracy has been measured side by side.

## At a glance

| | Wing | OpenAI Skydive |
|---|---|---|
| Status | Development preview, no installer; runs in Dry-run by default | Shipping product (since 14 Dec 2026) |
| Source | Open source, MIT | Closed |
| Price | Free; you pay your own model use | Included in ChatGPT Pro (from $100 a month) or Business Premium; capped weekly (about 5 h a week on Pro $100) |
| Regions | Anywhere | Pro not offered in the EEA, UK or Switzerland yet |
| Platforms | macOS (Apple Silicon); Freefall base also has Windows and Linux previews | macOS; Windows "coming soon" |
| Models | Any model Freefall supports: OpenAI, Anthropic, Gemini, OpenRouter, local (Ollama). The hands-free path is built for a ChatGPT plan plus Groq Whisper | OpenAI only |

## Talking to it

| | Wing | OpenAI Skydive |
|---|---|---|
| Start | Wake word "Hey Wing" (also "Hey Liltwing", "Hey Freefall"), push-to-talk (Control + Space), or typing | Voice or typing in the ChatGPT app, switchable mid-session |
| Follow-ups | 30 s of follow-ups after waking, no wake word needed | Continuous session |
| Stop | "Wing stop", Esc twice, or touching the mouse or keyboard | Stop or redirect at any time |
| Wake-word check | Apple's on-device recognizer; both recognizers must hear the name | Not applicable |
| Dictation | "Start dictation", "Scratch that", "Read it back", "Type draft", "Send it" then "Confirm send" | Not documented |

## Seeing and acting

| | Wing | OpenAI Skydive |
|---|---|---|
| Screen | Screenshots or one app only (Private mode); accessibility tree first | Live video feed of the screen |
| Acting | Clicks and types through a safety gate; modes: Dry-run, Guide, Background, Drive | Clicks, types and moves between apps |
| Look and click | Camera gaze plus "click that" or a pinch, processed on the Mac (preview) | Not offered |
| Speed | Not measured live for Wing; Freefall's offline bench is in BENCHMARKS.md | OpenAI reports about 2 min per test task, against 11 min for its older computer use |

## Safety and privacy

| | Wing | OpenAI Skydive |
|---|---|---|
| Risky actions | Asks before sends, deletes, purchases, payments and passwords; no answer means no | User can watch, redirect or stop |
| Data kept | Keys in your login Keychain; memory only in `~/.wing`; no telemetry | No screen images or audio saved unless flagged by safety checks |
| Data sent | Only to the providers you pick; one-app Private mode available | To OpenAI |
| Voice on device | Optional local speech models (Parakeet, Whisper); camera frames never leave the Mac | No |

## Where each one wins

**Skydive** is finished, tested at scale, and fast. It's the safer choice for real work today, if you pay
for ChatGPT Pro and live outside the excluded regions.

**Wing** is free, open, works with any model, keeps more on your Mac, and adds things Skydive doesn't
have: a wake word, gaze and pinch clicking, and a dry-run mode that never acts. It's still a preview,
though: its live accuracy is unmeasured, and the microphone, cloud and desktop control haven't been
tested together on a real Mac.

## What Wing still needs before everyday use

1. A live end-to-end test with a real model and microphone, then measured accuracy.
2. An installer and signed release (today it builds from source with `make app`).
3. A broader model path for hands-free mode (today it expects a ChatGPT plan and a Groq key).
4. Finishing the rename in a few internals (Freefall's update checker and `freefall doctor`).

## Sources

- [Forbes: OpenAI's Skydive runs your Mac by voice, starting at $100 a month](https://www.forbes.com/sites/gabrielalinzainescu/2026/12/15/openais-skydive-runs-your-mac-by-voice-starting-at-100-a-month/)
- [Yahoo Tech: OpenAI's Skydive puts a voice-controlled agent on your Mac](https://tech.yahoo.com/ai/chatgpt/articles/openai-skydive-puts-voice-controlled-183852252.html)
- [DataCamp: What is OpenAI Skydive?](https://www.datacamp.com/blog/openai-skydive)
- [FinanceFeeds: Skydive cost per hour](https://financefeeds.com/openai-skydive-chatgpt-mac-voice-cost-per-hour/)
- [Freefall README, "Freefall compared"](https://github.com/walidboulanouar/freefall#freefall-compared)
