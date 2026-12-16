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
