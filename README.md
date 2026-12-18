# Liltwing

A hands-free Mac assistant for short spoken tasks, built on [Freefall](https://github.com/walidboulanouar/freefall). Designed for an 8 GB Apple Silicon Mac.

**Development preview · no installer or release yet.** The native target builds and the offline checks run. A live microphone, cloud services and desktop control have not been validated together. [Read the readiness checklist](docs/LILTWING-READINESS.md).

## Look, then speak or pinch

The [local gaze lab](docs/LILTWING-READINESS.md#local-gaze-lab) starts in preview. After calibration, **Arm desktop clicks** enables real presses in supported apps. Wait for the teal outline on the intended button. Say **“click that”** with local voice enabled, or spread your thumb and index finger and then pinch. Holding an open palm stops tracking. Looking alone never presses a button.

Liltwing uses macOS Accessibility to find labelled buttons, links, tabs and other pressable controls across apps and browser pages. It follows the visible control under your gaze. A teal outline shows the actual target. Familiar navigation buttons and ordinary HTTP(S) links can be pressed once. When prompted, repeat the same input within five seconds for an unfamiliar control. Recognized sensitive actions are blocked. Labels can be misleading, so check the outline and use disposable data during testing.

Apple Silicon bundles use MobileGaze MobileOne S0 for local gaze estimation and MediaPipe for face and hand landmarks. [Model setup and test results](docs/LILTWING-READINESS.md#pretrained-landmarks-on-apple-silicon) cover the build downloads, the Apple Vision fallback and hardware limits. Nine-point calibration fits a personal gaze model. **Train pinch** optionally learns from your own finger spacing in memory. No camera frames or gesture samples are sent to a provider. This separate local voice listener needs no wake word while armed. Regular hands-free mode must be off.

**Visual clicks** is an optional fallback for pixel-only controls such as canvas buttons. Enable it before calibration. It requires Screen Recording permission and processes a small crop locally. When no accessible action is available, an **orange outline** marks recognized English text, rectangular controls or isolated high-contrast icons. Keep looking at the highlighted item and repeat “click that” twice, or pinch twice with a release between them, within five seconds. Liltwing takes another look before sending a click to the foreground process. See [visual selection](docs/LILTWING-READINESS.md#visual-selection) for limits.

The prototype requires macOS Accessibility permission and one display. An app does not need to expose an accessibility tree for visual clicks. Protected content, fast or changing targets and unrecognized objects may have no selectable target. OCR can misread labels and geometry cannot determine what an icon does. Use non-sensitive test content. Real accuracy and compatibility remain unmeasured.

**Test without installing.** [Run the local camera preview or the AppKit and WebKit control checks](docs/LILTWING-READINESS.md#no-install-trials). The preview counts speech and pinches without pressing anything on your desktop.

**Following movement.** Keep looking at the same highlighted item as it moves. The outline can follow small movements of accessible controls. For distinct, high-contrast icons, a local model learns the foreground and follows faster movement across changing backgrounds. For hollow and concave icons, an orange dot previews the intended click inside a visible stroke. If another icon covers the dot, wait for the outline to return and repeat your confirmation. Ambiguous matches or excessive motion can cancel the click. [Motion test and limits](docs/LILTWING-READINESS.md#irregular-icons-and-moving-targets)

## How conversations work

Once enabled for the session, say **“Hey Liltwing”**. The older “Hey Freefall” phrase is also recognized. Close spellings such as “Lil Twing” or “Little Wing” count, and an “okay” may come first. A chime means Liltwing is listening; start speaking right away. A command can follow in the same breath, after a pause, or in the next 30 seconds. Speak one request at a time.

| Example | Intended behavior |
| --- | --- |
| “Hey Liltwing, open Safari.” | Request an app launch through the existing mode and safety checks. |
| “New tab.” | Use the browser shortcut when Freefall recognizes the active browser. |
| “Where is the Search button?” | Ask the planner to interpret screen context. Use Guide mode for explanation only. |
| “Click it.” | Reuse the last named button in the same foreground app for up to 30 seconds, or ask for its name. |
| “Open Safari and open a new tab.” | Wait for the launch task and foreground browser before requesting the tab. |
| “Remember that I prefer short answers.” | Save an explicit preference when memory is enabled. |
| “Open a new chat in Codex.” | Ask the planner to open a new conversation and focus the blank composer. Check the result before dictating. |
| “Start dictation.” | Stage spoken chunks for a focused, empty, editable field in Background mode. |
| “Scratch that.” / “Read it back.” | Remove the latest chunk or review the draft. |
| “Type draft.” | Insert through the normal action gate and check the field contents. |
| “Send it.” → “Confirm send.” | Only for a verified Codex draft. Confirm within 15 seconds. |
| “Cancel draft.” | Discard the staged text. |
| “Go to sleep.” | End follow-ups and return to local wake detection. |
| “Stop.” | While awake, stop the task and disable hands-free. Say “Liltwing stop” during spoken replies or uploads. |

Drafts are capped at 1,800 UTF-8 bytes. The client checks the app, window, field and text. To request submission, say “send it” within 30 seconds of verified insertion. Both recognizers must agree on each confirmation phrase. A changed Send button cancels submission. Clearing the composer cannot prove delivery. Voice recognition cannot authenticate the speaker. Use only disposable data during testing. Other requests use Freefall's usual action and confirmation rules.

## Data and cost

- The native Mac client buffers mono 24 kHz audio in memory. Short segments go to Apple's on-device English speech recognizer. If on-device recognition is unavailable, hands-free stays off.
- While asleep, a locally recognized wake phrase is required. Commands and follow-ups can send the full clip, including brief pre-roll, to Groq Whisper Large V3. Misrecognition can cause unintended sharing. Local stop and other-assistant checks run before upload. An utterance longer than the clip limit is dropped.
- The planner uses the existing ChatGPT sign-in through Freefall's restricted Codex CLI adapter. Commands and selected screen context may be sent to OpenAI. Local shortcuts can skip planning. Normal Freefall history and memory settings still apply. Review them before live use.
- Use only a Groq **Free** organization. The app requires acknowledgement and stores a key in login Keychain. It cannot verify billing status. [Groq quotas](https://console.groq.com/docs/rate-limits) and ChatGPT plan limits apply. A local guard allows up to nine attempts per rolling minute and 95 per rolling day. Provider quotas can be lower. No automatic paid fallback. Stop at quota or authentication errors. No credentials belong in Git.
- The native app defaults to loopback port 18765. No Jarvis service, keybinding, files or settings are needed. The inherited standalone CLI has separate defaults. Avoid running it on Jarvis's port.
- No local LLM or Whisper model download is needed for this path. Existing Freefall options are still present. The custom hands-free path is separate from Live and push-to-talk. Enable system spoken replies for audio feedback.

## Development

Run `scripts/liltwing-check.sh` with macOS Swift 6 tools. It builds a standalone offline test runner and compiles the native FreefallApp target with two jobs. It does not launch the app, install software, read keys, use the microphone, or make provider calls.

The hands-free UI lives in Settings → Voice. It defaults to off on every launch. Future test sessions require ChatGPT plan mode, a local backend, a Free-tier Groq key, speech and microphone permissions, confirmations on, and system voice. Start in Dry-run with synthetic data. Keep Live, Drive and local-only transcription off for this cloud path.

| Code | Purpose |
| --- | --- |
| [Core](app/Sources/FreefallCore/Liltwing.swift) | Turn state, audio segmentation, request formatting and draft handling |
| [Conversation](app/Sources/FreefallCore/LiltwingSession.swift) | Context, browser workflow, submission checks and request limits |
| [Editor](app/Sources/FreefallClient/WingEditor.swift) | Accessibility focus, text verification and Codex button matching |
| [Mac integration](app/Sources/FreefallApp/LiltwingVoice.swift) | Permissions, recognition, playback suppression, Groq transport, dispatch |
| [ChatGPT adapter](src/freefall/providers/chatgpt.py) | Restricted Codex CLI planning and ChatGPT account check |
| [Checks](scripts/LiltwingChecks.swift) | Offline regression cases using synthetic data |

Based on upstream commit `818960335a6a40b18035f57f6173a510d3bdac7c`. The [MIT license](LICENSE) and upstream history are preserved. [Freefall documentation](FREEFALL.md) describes the original project. Its releases and installation instructions are for Freefall. Inherited CI and publishing workflows are archived under docs/upstream.
