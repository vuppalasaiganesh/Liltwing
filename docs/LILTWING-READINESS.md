# Release readiness

The target is a reliable voice assistant for everyday Mac work. No equivalence to Skydive has been demonstrated. Keep development separate from the owner's installed applications until a release is approved.

## Evidence so far

- Compiled the macOS FreefallApp target on Apple Silicon. No app launch or installation.
- Offline checks cover unaddressed speech, combined wake and command, expiry, other assistants, stopping, audio framing, long clips, upload formatting, noise recovery and draft isolation.
- The full Swift test suite is outstanding. The local Command Line Tools could not load TestingMacros. Run the full suite with a complete Swift Testing toolchain before release. Python integration tests are also outstanding.
- Tests use synthetic PCM and text. They do not establish speech recognition accuracy, desktop correctness, network latency, or memory use.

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

## Open work

1. Validate real recognition, permission prompts and safe stop during recognition or playback. Current playback suppression prevents spoken interruption while replies play.
2. Verify focus down to the window and editable field, including background launches. Add independent task outcome checks before reporting success.
3. Exercise the ChatGPT and Groq paths against authorized test accounts. Confirm limits and fail-closed behavior. Add accessible in-context status and quota feedback.
4. Audit inherited storage paths, update checks, packaging and branding. Keep the upstream release workflow disabled. Require explicit approval before distribution or installation.
