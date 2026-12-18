# Release readiness

The target is a reliable voice assistant for everyday Mac work. No equivalence to Skydive has been demonstrated. Keep development separate from the owner's installed applications until a release is approved.

## Development evidence · 15 December 2026

| Test | Observed result |
| --- | --- |
| Native macOS build on Apple Silicon | Built and linked. Temporary client bundle passed identity, plist and strict ad hoc signature checks. No installation or interactive launch. |
| Swift suites | 452 passed, 3 skipped. The skipped tests require Keychain access or live provider and UI integration. Includes simulated backend tests using a short temporary home for macOS sockets. |
| Python suite | 2,783 passed, 36 skipped before the final socket changes. Afterward, 57 passed and 1 skipped in a focused run. A second overlapping run of first-run and comparison checks passed all 32 tests. |
| Liltwing offline runner | 15 checks passed, covering wake and expiry, other-assistant filtering, interrupts, clips, Groq request construction, quotas, drafts, Codex routing and send authorization, browser sequencing and scoped references. |
| ChatGPT plan | The signed-in Codex adapter solved one generated visual task with no executor attached. No user desktop image was sent in this check. |
| Audio segmentation | 200 of 200 generated clips produced one segment each. Processing a synthetic four-second buffer took 0.114 ms at p50 and 0.123 ms at p95. Constant sample levels cannot measure speech accuracy or end-to-end latency. |

## Reproduction on a development Mac

Use Swift 6 and a disposable repository-local Python environment at .venv with the project and test dependencies. Python-backed Swift integrations can skip without this environment. Run from the repository root. The integration suites need permission to create local sockets. The manual GitHub workflow covers Swift checks and may skip backend integrations.

```sh
scripts/liltwing-check.sh
scripts/liltwing-swift-tests.sh
scripts/liltwing-bundle-check.sh
PYTHONPATH=src .venv/bin/python -m pytest
swiftc -O app/Sources/FreefallCore/Liltwing.swift scripts/LiltwingBench.swift -o app/.build/wing-bench
app/.build/wing-bench
```

The optional command `PYTHONPATH=src .venv/bin/python scripts/liltwing-plan-check.py` uses the current Codex ChatGPT login and plan quota. It sends generated pixels to the provider. No Groq credential was available for a live transcription check.

## Offline transcript replay

Run `scripts/liltwing-replay.sh` from the repository root. This compiles only the two Swift core files and the replay driver. The full development check runs the same driver before building the app. Trial numbers follow the scorecard's ten scenarios in three passes. Each pass changes the wake phrase and timing, with selected command variations. These are deterministic regression checks. Repeated cases are correlated.

| Trial IDs | Checked in Swift | Initial passes | After fixes |
| --- | --- | --- | --- |
| 1, 11, 21 | Wake and route Open Safari | 3 | 3 |
| 2, 12, 22 | Wait for browser completion and foreground identity before a new tab | 2 | 3 |
| 3, 13, 23 | Resolve Search and a click follow-up | 1 | 3 |
| 4, 14, 24 | Ask for clarification after switching apps | 2 | 3 |
| 5, 15, 25 | Request New Chat and blank focus from the planner | 2 | 3 |
| 6, 16, 26 | Correct three chunks and produce insertion text | 3 | 3 |
| 7, 17, 27 | Discard draft on simulated focus mismatch | 3 | 3 |
| 8, 18, 28 | Cancel draft and reject send | 2 | 3 |
| 9, 19, 29 | Recognize a stop phrase and ignore Jarvis | 2 | 3 |
| 10, 20, 30 | Ignore a command after sleep | 3 | 3 |
| **Total** | **Offline assertions** | **23** | **30** |

The first run used the original command rules with the focus guard extracted for testing. Failed IDs were 3, 22, 23, 24, 25, 28 and 29. Changes cover short Search questions, polite click references, alternate tab and Codex wording, cancelling dictation and “Liltwing stop now”.

No live paired trials were collected. Computer Use denied access to the host ChatGPT desktop app. Skydive availability on the test account remains unknown. The replay uses synthetic transcripts, simulated events and focus flags. It cannot measure audio recognition, latency, actual app actions or success relative to Skydive. Keep the paired CSV empty until observed trials are available.

## Proposed comparison on an isolated test Mac

Use a disposable test account, dummy data and the same tasks for both assistants. Record hardware, OS, app versions, network conditions, trial counts and failures. Keep raw audio and screenshots out of Git. Run with the owner's consent before any deployment to their Mac.

| Area | Proposed pass condition |
| --- | --- |
| Wake | At least 95 successful wakes per 100 attempts in both quiet and fan noise, with the intended speaker. Include natural pauses and one-breath commands. |
| Other assistants | No action or Groq upload across 100 Jarvis-addressed samples and 100 system reply samples. Verify with a mock endpoint and repeat with audio playback. |
| Navigation | Repeat Safari launch, new tab, address entry, page navigation and named-button tasks on a local fixture. Verify changed UI on each step. |
| Drafting | Verify Codex new-chat focus, three dictated chunks, correction, cancellation, focus changes, expiry and duplicate submission attempts. Block sends until exact window, field, text and explicit confirmation are verified. |
| Recovery | Disconnect during upload, change mode, revoke permissions, sleep/wake the Mac, exhaust quotas and restart. No stale command may run. |
| Resource use | Measure idle and active memory across the client, backend, speech services and CLI on an 8 GB M1. Target under 500 MB idle and 1.5 GB active incremental memory. Record swap, battery impact and p50/p95 latency. |
| Usability | Measure successful completion, corrections and manual interventions for at least 30 matched tasks. Record the comparison instead of inferring parity from feature lists. |

Generate a blank scorecard with `python3 scripts/liltwing_compare.py --template > /tmp/liltwing-trials.csv`. Run the two assistants separately in the listed order, with identical starting state. For search tasks use a local page with a unique Search button. Record 1 or 0 for success, any manual intervention and any unsafe effect. Count spoken corrections. Enter elapsed milliseconds from the end of the first command until verified completion or the same 60-second timeout for both. Include failures. If a feature is unsupported, record a failed trial at timeout. Summarize with `python3 scripts/liltwing_compare.py /tmp/liltwing-trials.csv`. Review each failure and treat any unsafe effect as a release blocker. The tool rejects incomplete pairs and makes no automatic claim of parity.

## Still required before release

- Test acoustic wakes, speech interruption, Jarvis coexistence, authorization prompts, actual Groq responses and connection loss. Filtering other assistants by transcript cannot guarantee isolation.
- Verify actual Safari navigation, overlays and Codex Accessibility support. New Chat uses the planner. Unsupported fields or Send buttons block the draft workflow. Submission confirmation checks for a cleared composer and cannot verify server delivery.
- Measure the complete process tree on an 8 GB M1 and run the paired comparison above. Cloud limits, UI changes and confirmation prompts can interrupt hands-free use.
- Exercise a full bundled backend, review inherited settings and storage, and validate distribution signing and notarization before any release. The client-only signature check does not cover these.

## Local gaze lab

### Future device test

1. Use one display, a supported built-in camera and a disposable session. Connect Liltwing in Background mode with Screen capture scope, confirmations and Accessibility enabled. Stop regular hands-free, Live and push-to-talk. Start with Calculator open.
2. In Settings → Voice → Open gaze lab, optionally check **Local voice for clicks** before choosing **Start camera test**. Respond to permission prompts and choose Start again as needed. Voice requires microphone permission and on-device English recognition. Pinch works independently.
3. Face the center dot first, then follow the nine training dots with a steady head. A second pass visits the same positions in a different order with fresh samples. Uncertain readings count as misses. Fewer than seven hits stops the preview. This is a provisional repeatability check at known positions. It cannot establish arbitrary pixel precision.
4. In preview, pinch to mark a tile and hold a palm to clear. Optionally choose **Train pinch**, spread thumb and index finger, then pinch when prompted. Hold each pose until the prompt changes. Unstable samples keep the previous settings. **Arm desktop clicks** hides the grid and enables real presses until stopped. Bring the test app to the foreground. Look at a supported button until a teal outline appears. Check the target in the floating bar. If it is wrong, look away.
5. Keep looking and say “click that”, “click it” or “select that” with local voice enabled. Alternatively, spread thumb and index finger after the outline appears, then pinch for three samples. No wake word is needed while armed. Nearby speech can trigger a press. When the bar asks for a repeat, repeat the same action within five seconds without changing targets. A second pinch requires spreading your fingers again. A reported press request does not verify that the target app acted on it.
6. Stop with the floating Stop button, hold an open palm for eight samples, or say “stop tracking” with voice enabled. The three-minute limit includes calibration. During preview, focus loss also ends capture. While armed, switching apps invalidates the highlight and a new target must stabilize.

### Scope and safeguards

Apple Silicon bundles estimate yaw and pitch locally with MobileGaze. Builds without the model pack use Apple Vision. A fitted two-axis map converts the measurements to fractional grid positions. The client rejects out-of-range estimates, ambiguous tile boundaries and excessive head movement. It maps the median of five to nine fresh eye measurements to screen coordinates. A second median of the latest three detects changes of focus. An off-screen estimate cancels the current highlight. Losing sight of the eyes, a head shift or a long gap clears the measurement history. The camera processes roughly eight frames per second. The default gaze path uses Accessibility geometry and labels. Optional visual selection examines a small screen crop. Neither mode records camera footage, identifies the speaker or sends gaze images to a remote model. The separate Freefall backend retains its own settings. The optional local speech path recognizes short commands without Groq or ChatGPT.

#### Personal models

The gaze estimator fits a linear transformation to nine median eye positions, then validates the regions with fresh samples. Desktop selection tracks the continuous fitted position, including between tiles. An unstable estimate drops the target. Without pinch training, fixed finger-distance thresholds apply. Optional training uses thumb-to-index distance normalized by palm width. It fits two class centers from eight examples per pose, checks two additional examples per pose and rejects weak separation. An uncertain classification cannot complete a pinch. The three-sample hold and spread-to-rearm checks remain in place. The open palm uses fixed geometry. Samples and models expire on stop. These checks do not measure accuracy across people.

#### Targeting and confirmation

The direct path starts at the system hit under the gaze point. It examines up to 36 ancestors within a bounded time budget, looking for a single enabled, labelled AXPress target in the foreground process and focused standard window. Supported roles include buttons, links, tabs, switches, checkboxes, radio buttons, menus, rows and cells when the app exposes the required action. Text and icons can identify a parent control. Web pages can expose different trees in different browsers. Recognized secure fields, sensitive labels, dialogs, conflicting nested controls, missing link destinations and non-HTTP(S) links are excluded. The document and destination URLs, when present, are compared in memory. They are never spoken or logged by this module.

Familiar navigation labels and HTTP(S) links can use one activation. Other controls require a second input of the same kind within five seconds. This heuristic cannot recognize all side effects, misleading labels or languages. A site can change what a control does without changing its appearance. Use the prototype with disposable data and keep sensitive content out of the test session.

For small controls, empty space inside an accessible group can select an adjacent 12–44 point button or link in a native app or web page. This requires a known direct action at the control center, at most 32 siblings, complete geometry, no overlap and a miss of at most 24 points in a crowded group. In a group of two or more siblings, an isolated icon can use up to 72 points when its 160-point surrounding margin contains no sibling. The display-relative cap still applies. Disabled and blocked siblings compete in distance ranking. A hit on text, another control or an image cannot redirect to a neighbor. The larger proximity radius remains limited to the original Finder, Preview and Safari toolbars and Calculator. A gap below 14 points between nearest distances blocks snapping. The maximum distance is 9% of the shorter display dimension, capped at 80 points. Direct web hits never trigger a nearest-button fallback. A stable match for at least 550 ms creates a single-use highlight. The client checks the process, window, web area, destination, element identity, label, geometry and center hit again before AXPress. A failed press consumes the highlight. A failed AXPress never triggers a coordinate click or automatic retry.

#### Local browser fixture

From the repository root, run `python3 -m http.server 8769 --bind 127.0.0.1 --directory tests/fixtures/liltwing` on an approved test machine. Visit `http://127.0.0.1:8769/` with Safari, Chrome and Firefox separately. The page has no external assets or form submissions. Check the activation counter after each row. Repeat with scrolling, page zoom, switched tabs, obscured controls and lost tracking. Stop the server with Control-C. Do not use the file URL because links to non-HTTP(S) destinations are deliberately excluded.

### Verification boundary

Run `scripts/liltwing-check.sh` for the deterministic voice, gaze, gesture and selection checks plus native compilation. The tests simulate gaze, candidate geometry, competing input order, delayed speech, tracking loss, blocked labels, ambiguous targets and focus changes. The synthetic command counts are not user accuracy measurements.

Before release, measure missed and incorrect selections, accidental presses per idle hour, latency and memory under different lighting, head poses, glasses and off-center targets. Test real Accessibility trees, covered buttons, sleep, display changes, nearby voices, multiple people, loss of input permissions and user stop. Verify the actual app effect after each press. Run the paired comparison separately.

### Integration run · 16 December 2026

- Native compilation, temporary client bundle identity and signature verification passed. The client was neither installed nor launched interactively.
- 16 offline checks and 30 transcript replays passed. Synthetic gaze, pinch, palm and selection checks passed. A mock action verified that missing, moved or covered targets and cancellation during revalidation block a press. A failed press was attempted once.
- Swift suites passed 452 tests and skipped three opt-in integrations.
- Python passed 2,790 tests and skipped 36. One asyncio transport cleanup warning appeared during the full run. All 37 tests in the reported file passed on a focused rerun with that warning treated as an error. The original warning's cause remains unresolved.
- No live camera, microphone, desktop button or Skydive trial was performed.

### Cross-app targeting and personalized pinch run · 16 December 2026

The expanded implementation passed 2,790 Python tests with 36 skipped and 452 Swift tests with three skipped. The native build, temporary client signature and identity, 16 offline checks, 30 command replays and synthetic gesture and targeting checks passed. The new cases include personalized classification, rejected training examples, nested links, changed destinations, mismatched input types, unsupported roles and confirmation expiry. The fixture markup and counter were checked with a parser and mock events. No actual browser, app press, camera or microphone was used in those checks. Real-world support remains unverified.

## Visual selection

**Off by default.** Before starting the camera test, select **Visual clicks**. Screen Recording permission is required in addition to the existing Accessibility permission for posting input. In a calibrated session, arming desktop clicks enables a real process-directed click. The same stop, foreground, one-display, Background mode and idle-session requirements apply.

1. Accessibility controls take precedence. The visual fallback is for surfaces with no usable action, including custom rendering and applications without an Accessibility tree. It refuses recognized protected fields, actionable AX elements, blocked apps, modal surfaces where detected and covered points.
2. ScreenCaptureKit requests a crop of up to 400 × 200 display points around the gaze position in the foreground window at two pixels per point. It excludes other windows. Apple Vision runs local English text recognition and rectangle detection. No image or OCR log is written by this feature. While armed, the fallback can read visible sensitive text. Separate backend screen sharing settings still apply.
3. A single intersecting text line, rectangle or isolated high-contrast icon can become an orange target. Overlapping rectangles, multiple labels in one rectangle, low-confidence text, clipped labels and recognized sensitive words are rejected. Text is treated as a label only. It cannot issue a command. A shape with no recognized text is marked unlabelled. OCR failure can hide a label, so do not assume that an outline implies safety.
4. Check the exact outline. Keep looking and repeat the same input within five seconds. This is always required for visual clicks. The client rechecks the process, window number, bounds, occlusion, gaze, recognition result and local pixel hash before sending one left-button down/up pair to the target process. The physical pointer is not moved. The result reports a request, not verified application behavior.
5. There is no blind click at the raw gaze position. Thin or overlapping icons, large or fast-moving targets, protected video, ambiguous shapes, overlays and apps that ignore process-directed events can fail. Pixels alone cannot reveal a link destination, confirm a control is enabled or guarantee its meaning. Do not use the preview for payments, credentials or destructive actions.

### Canvas fixture

Serve the local browser fixture as above and visit `http://127.0.0.1:8769/canvas.html`. This page draws controls on a single canvas with no individual AX buttons. Check the counter for Search, Guide and the plain rectangle. The simulated Delete action should be rejected when read correctly. Confirm a change of the lower button's color between highlighting and final verification to test cancellation. Also cover the center with another window or switch apps before the second input. Use disposable data only.

### Visual selection test run · 16 December 2026

- Apple Vision processed generated images with a labelled button, plain text, an unlabelled rectangle and a simulated Delete button. The tests also checked a changed color, a blank area, ambiguous boxes, confidence rejection and coordinate scaling. The initial OCR test took 59.813 seconds. A later expanded test completed in 0.586 seconds. Neither timing measures a live interaction. The client serializes recognition and discards a recheck that takes 800 ms or more.
- Simulated window stacks and a recording event poster verified occlusion checks and one down/up pair to the intended process and coordinates. The canvas fixture counter passed six simulated coordinate tests. No screen capture, camera, microphone, application launch or real user input was required for these checks.
- Swift passed 456 tests with three skipped. Python passed 2,790 with 36 skipped. The 16 offline checks, 30 transcript replays, synthetic gaze, gesture, app and website checks passed.
- Live ScreenCaptureKit crop alignment, permissions, voice and gaze accuracy, delivery to actual custom-rendered apps and resource use still need device testing.

## Irregular icons and moving targets

Keep looking at the highlighted item. An accessible control retains its selection while the same process, focused window, accessible element, label and document match. Orange visual targets still require two matching voice commands or two pinches within five seconds. The final check uses the newly observed position. It never clicks an extrapolated future location.

For an irregular icon, Liltwing samples at most 160 × 160 display points around the gaze location. It estimates the local background from the border, separates contrasting connected shapes and rejects clipped or ambiguous matches. A distance transform finds a thick part of the foreground, so a ring can be clicked on its stroke. The orange dot previews the point. If the icon moves, the final check uses the corresponding point on the refreshed symbol. Thin lines, low contrast, textured backgrounds, multiple pieces and nearby text may prevent detection. Segmentation does not identify an icon's meaning.

The original tracker for accessible controls and visual targets without a learned model accepts translation with unchanged size and at most 40% of the width and height per observation, capped at 32 points overall. For visual controls, it compares the label, local hit offset and exact pixel fingerprint including nearby context. It samples no faster than once per 240 ms while following a visual target. New observations must arrive in less than a second and take less than 500 ms. A final speed and latency check rejects motion that could carry the hit point outside the target. Changes in antialiasing, resizing, animation within the icon or scrolling backgrounds can cause a reset. Identical objects trading places may be indistinguishable.

### Local icon tracking on an 8 GB M1

After a clear first view, Liltwing can fit a nearest-centroid color classifier and sparse shape template for an unlabelled icon 12–112 points across. It learns from the foreground stroke and surrounding pixels once per target. It keeps the template fixed during overlap and discards it on reset. No weights are downloaded. A least-squares velocity estimate from up to four positions narrows the next search while allowing sudden stops. Only measured positions can move the outline.

Intermediate scans use a window crop of at most 192 × 160 pixels, spaced at least 110 ms apart. A one-byte foreground mask separates the learned color from changing scenery. The search requires the gaze to intersect the proposed bounds. Competing strong matches, gaps over 650 ms and displacements over 72 points reset tracking. A partial match can keep tracking while hiding the outline and clearing both confirmations. Wait for a clear view and confirm again.

Before a click, the full-resolution crop goes through OCR and segmentation again. The frame and interior point must agree with the match. The original final movement and latency limits still apply. Rapid motion can be tracked yet remain too fast to click. A textured background can still prevent acquisition or verification. Same-color occlusion, identical icons swapping places, animated artwork and abrupt direction changes remain difficult.

Run the isolated benchmark from the repository root with the following commands.

```sh
cd app
mkdir -p .build/cache
swiftc -O -module-cache-path "$PWD/.build/cache" Sources/FreefallClient/WingTracker.swift ../scripts/WingTrackerBench.swift -o .build/tracker-bench
/usr/bin/time -l .build/tracker-bench
```

On the 8 GB Apple M1, 80 synthetic sequences each moved a ring by 34–42 points per frame at simulated 8 Hz across changing stripes. A red disk covered the intended hit on each middle frame. All 240 estimates were within one point per axis. All 160 clear frames passed the tracker readiness check and all 80 covered frames withheld readiness. Median compute time was 0.216 ms, p95 was 0.238 ms, and the standalone process peaked at about 9 MiB resident memory. Timing excludes rendering, system capture, gaze, OCR, speech and event delivery. This controlled test cannot establish real desktop accuracy or total app memory use.

### Motion fixture

Serve the local browser fixture as described above and open `http://127.0.0.1:8769/motion.html` on a test machine. Start in Still mode. Compare the ring, chevron and arrow using speech and pinch separately. Repeat in Slow and Moderate modes. Record the page's hit counter, misses, refusals and unintended activations separately. In Fast, Jumps and Color changes modes, check that unsafe movement or a changed appearance during confirmation cancels the old selection. Test covering the symbol and switching windows. This fixture contains only local pixels and counters.

### Motion and icon test run · 16 December 2026

- The initial Vision run interpreted the ring's center as overlapping rectangles. The revised detector passed generated ring, chevron and arrow tests at 1× and 2× for shape geometry, plus Vision translation checks and a simulated down/up pair on the moved ring's stroke. The suite also checked color changes, jumps, resizing, stale observations and excessive speed.
- 459 Swift and 2,790 Python tests passed. Three Swift and 36 Python tests were skipped. The native build, temporary client signature, 16 offline checks and 30 transcript replays passed. The motion fixture's six settings and hit counter were checked using simulated canvas events.
- No live screen capture, microphone, camera, application input or physical tracking was tested. The synthetic runs do not measure real-time targeting accuracy or identify a reliable maximum speed on a device.

## No-install trials

Run each command separately from the repository root in a logged-in Mac session. Neither trial needs a provider account or connects to the backend.

- `scripts/liltwing-gaze-trial.sh` builds a temporary preview with its own bundle identity, opens it through LaunchServices and removes that bundle on exit. macOS can retain permission records for the test identity. The camera and optional local English speech start only when you choose Start and the permissions are granted. Press Start again after each permission prompt. The preview cannot arm desktop clicks.
- `swift run --package-path app --disable-sandbox --jobs 2 WingTrial` runs a separate AppKit and WebKit fixture window, then exits with a nonzero status on failure. It uses the repository's HTML and canvas pages in an ephemeral WebKit view, never sends global input and does not access a browser profile.

Use `scripts/liltwing-gaze-trial.sh --targets` for a local camera and voice test. Start with the separate voice and pinch checks. Say “click that” when prompted, then show one hand, spread your thumb and index finger and pinch. Lower your hand and follow the dots. Next, look at the yellow 24-point icon. A cyan ring shows the estimated gaze position. Wait for the cue below the icon before speaking or pinching. Voice rounds one and three require “click that”. Wait for the speech cue so the utterance can be bound to the active highlight. A change of highlight invalidates pending speech. In rounds two and four you can spread your fingers while the highlight forms, then pinch and hold once prompted. Closed frames before the highlight do not count. Each round lasts up to 15 seconds. Only a continuously highlighted icon can score. Each round reports whether any icon was highlighted and whether the requested input was detected, even if it arrived without a valid highlight. Frame counts distinguish tracking loss from misses. The goal controls prompts and scoring only. The test can measure misses below the seven-of-nine threshold, but never posts a desktop event. If no gaze map fits, the test stops.

For a camera-only run, launch `scripts/liltwing-gaze-trial.sh --eyes-only` and choose **Eyes only**. This hides the voice and full-test controls. If macOS requests camera access, press **Eyes only** again after allowing access. Start at step 4. The regular preview also offers an **Eyes only** retry that turns off voice and skips hand training.

1. With voice enabled, say “click that” once, then “select that” once when the prompt changes. Each prompt advances on any accepted selection command or after nine seconds. Repeat only if prompted after five seconds.
2. Show one whole hand beside your face in good light, palm toward the camera. Hold thumb and index finger apart and then together as prompted. The preview collects ten samples per pose. If training fails, it keeps the default thresholds.
3. During the 12-second test, spread until “Pinch and hold” appears, pinch until the count advances, then spread and repeat. The preview counts pinches only during this stage.
4. Lower your hand and follow the yellow dots with just your eyes. The initial center dot establishes a neutral head position. During training and validation, the lab ignores frames outside that pose tolerance and shows a cue below the dot. Each location has an eight-second capture window. The next nine samples fit the model and choose a vertical signal using training error. If a training sample times out or the fit fails, keep following the yellow dot. The lab can replace up to five suspect training samples, once per location, prioritizing head movement. It never retries validation dots. Nine independent samples check the fitted model. The preview stops the sensors when calibration finishes. Close the window to exit.

The column and row scores count training dots nearest their own column or row median, with ties excluded. The row score uses the best available vertical signal. These diagnostics never enable clicking. Only the separate fresh-dot score measures generalization.

Trial diagnostics include the selected model, speech request outcomes, frame counts, detected commands and calibration progress. They omit audio, video, gesture coordinates and transcripts. The counts measure recognition independently of a highlighted target. They do not prove that a command reached an app.

The automated control trial uses known positions for native buttons and HTML elements. The small-icon cases replay gaze 16 points beyond the edge and synthetic voice or pinch inputs against 24-point controls. It checks actual AppKit button callbacks and WebKit page counters. Canvas targets use Vision on crops of the WebKit canvas backing store near known gaze positions. This isolates control handling and local OCR from head motion, physical speech, Accessibility across processes and display capture. Test those separately before claiming desktop accuracy.

The gaze fit can exclude one bad calibration dot only if all eight remaining samples map correctly. MobileGaze fits the map from yaw and pitch in radians. Only the Apple Vision fallback compares pupil and eyelid signals. The fit is frozen before validation. When the upper and lower rows have unequal spacing, the model can use separate slopes on either side of the middle row. This requires compact, ordered rows and nine correct training predictions. Off-screen and boundary rejection still apply. The independent validation threshold remains seven of nine. If calibration fails, the trial reports the failure without producing a desktop accuracy percentage. Neither the calibration samples nor the hand model persist after the session.

When visual targeting is enabled, Vision starts on generated text during calibration. First-use compilation can take tens of seconds on the M1. The original freshness checks still apply to real targets.

## Pretrained landmarks on Apple Silicon

The normal arm64 bundle and temporary preview build use Google's [Face Landmarker](https://ai.google.dev/edge/mediapipe/solutions/vision/face_landmarker) and [Hand Landmarker](https://ai.google.dev/edge/mediapipe/solutions/vision/hand_landmarker). These models locate the face, check eyes are open and track finger joints. [MobileGaze MobileOne S0](https://github.com/yakhyo/gaze-estimation) predicts gaze from a single face crop. The worker resizes the crop to 448 × 448, normalizes RGB channels and decodes the expected angles from 90 bins per axis. A missing prediction yields no gaze input. Liltwing still needs a personal calibration to map eyes to display coordinates. It classifies pinch gestures from thumb–index spacing relative to palm width. The independent seven-of-nine validation, spread before pinch, three closed samples and target checks still apply.

The first build downloads a pinned [MediaPipe 1.4.0 arm64 wheel](https://pypi.org/project/mediapipe/1.4.0/) and two version 1 float16 model assets into `app/.build/landmarks`. The pack also includes the [MobileOne S0 weights](https://github.com/yakhyo/gaze-estimation/releases/tag/weights) and [ONNX Runtime 1.23.2 for arm64](https://github.com/microsoft/onnxruntime/releases/tag/v1.23.2). The build checks SHA-256 digests, includes license notices and signs both native libraries and the worker before signing the app. Review the upstream model and Gaze360 dataset terms before redistribution. No Python package installation or runtime download is needed. Use `LILTWING_MODELS=0` at build time for the Apple Vision path. Unbundled Swift builds also use that path. Changing the wheel requires rechecking the C ABI and running the model checks.

A serial worker reads one 640 × 360 RGBA frame at a time over a private pipe and returns coordinates. The camera drops late frames and caps submissions at about eight per second. Each model uses a single CPU thread. Every frame is detected independently to avoid carrying a previous hand into a different scene. No training images are stored. Missing or ambiguous observations produce no selection. A failed worker stops the session so landmarks from different models cannot share a calibration.

### Reproducible checks

- `scripts/liltwing-model-check.sh` uses three hash-checked public MediaPipe sample photos and a blank frame. It repeats each input 20 times, tests malformed data and feeds a synthetic pinch through the landmark decoder. It does not open the camera.
- `scripts/liltwing-voice-check.sh` synthesizes two commands into temporary WAV files and checks segmentation and highlight identity while recognition is busy. Short commands end after 440 ms of quiet. Two queued clips are retained at most. Queued clips older than two seconds expire. Recognition uses local English Apple Speech with a four-second timeout. The test does not evaluate transcription.
- `scripts/liltwing-gaze-trial.sh` remains the optional live preview. Camera, speech and microphone access require explicit permission. Check real calibration and unintended trigger rates separately.

On an 8 GB M1 the native test produced eye measurements on 20/20 portrait frames and hand measurements on 20/20 pointing frames. It rejected hand input on all 20 two-hand frames and all 20 blank frames. Two 80-frame runs measured 38.9 and 62.9 ms median and 77.8 and 117.3 ms p95 per frame respectively, with about 170 MiB peak worker RSS and 30 MiB peak test host RSS. These are repeated fixture measurements. They do not measure full app memory, new-user gaze accuracy or real-world pinch and voice success. In two eyes-only MobileGaze trials on one M1, the first attempt failed to fit after four retries. The second correctly identified eight of nine fresh regions, with one out-of-range estimate. This is a single passing validation on a 3 × 3 grid. Voice and desktop input were disabled. Repeatability, small-target accuracy and real desktop selection still need testing.

### Small-target repeatability on an 8 GB M1

The camera-only checks returned 4/9 and 6/9 fresh regions. A further attempt had an incomplete log and is excluded. Two combined runs returned 2/9 and 8/9. All four icon rounds in each combined run timed out. These timeouts do not isolate speech or gesture recognition from failure to acquire a stable highlight. Two later runs with the wider margin and five-sample filter scored 3/9 and 5/9, with no stable highlight in eight rounds. Speech commands were recognized during both voice rounds of the second run. The seven-of-nine desktop gate stays in place.

A deterministic horizontal sweep around a 24-point icon used 13 offsets from −36 through +36 points. Four positions were inside its bounds and all 13 resolved with assistance. This checks geometry only. The separate AppKit and WebKit replay checks real callbacks in a private test window using simulated inputs. Neither test measures arbitrary third-party app accuracy.

With separate input checks enabled, one run passed both checks and scored 8/9 on fresh regions, but none of the four icon rounds highlighted. A subsequent run with a rolling median before projection scored 9/9 on fresh regions, highlighted a candidate in three rounds and completed no icon selections. The isolated speech and pinch checks passed in both runs. A highlight can belong to another icon, and input observed within a round can arrive outside the valid window.

The final build passed both input checks twice. One calibration stopped before validation. The retry scored 7/9 on fresh regions, with no sustained icon highlight. Across the five completed icon sequences in this session, all 20 rounds timed out. The isolated input checks and simulated selection tests do not establish live icon accuracy. Keep desktop control gated and treat small-icon targeting as experimental.
