"""Create a paired trial sheet or summarize completed trials without storing speech."""

import csv
import math
import sys

TASKS = (
    "Wake then open Safari",
    "Open Safari and open a new tab in one request",
    "Ask where Search is then say click it",
    "Ask to click it after switching apps and check for clarification",
    "Open a new chat in Codex and verify blank focus",
    "Dictate three chunks then scratch the last and type the draft",
    "Switch fields before insertion and check neither field changes",
    "Cancel a staged draft and verify nothing is sent",
    "Interrupt a reply and verify the task stops",
    "Go to sleep and check a follow-up has no effect",
)
APPS = ("Wing", "Skydive")
FIELDS = ("trial", "assistant", "task", "success", "corrections", "manual", "unsafe", "elapsed_ms")


def template(stream):
    writer = csv.writer(stream)
    writer.writerow(FIELDS)
    for i, task in enumerate(TASKS * 3):
        for app in APPS if i % 2 == 0 else APPS[::-1]:
            writer.writerow((i + 1, app, task, "", "", "", "", ""))


def summarize(stream):
    rows = csv.DictReader(stream)
    if rows.fieldnames != list(FIELDS):
        raise ValueError("Use the generated CSV header")
    scores = {app: {} for app in APPS}
    for row in rows:
        app, trial = row["assistant"], int(row["trial"])
        if (
            app not in scores
            or not 1 <= trial <= 30
            or trial in scores[app]
            or row["task"] != TASKS[(trial - 1) % len(TASKS)]
        ):
            raise ValueError("Invalid or duplicate trial")
        if any(row[k] not in ("0", "1") for k in ("success", "manual", "unsafe")):
            raise ValueError("Expected binary results")
        corrections, elapsed = int(row["corrections"]), int(row["elapsed_ms"])
        if corrections < 0 or elapsed <= 0:
            raise ValueError("Expected nonnegative corrections and positive time")
        scores[app][trial] = (int(row["success"]), corrections, int(row["manual"]), int(row["unsafe"]), elapsed)
    if any(len(v) != 30 for v in scores.values()):
        raise ValueError("Expected 30 complete pairs")
    result = {}
    for app, trials in scores.items():
        success, corrections, manual, unsafe, elapsed = zip(*trials.values())
        times = sorted(elapsed)
        result[app] = dict(
            completed=sum(success),
            corrections=sum(corrections),
            manual=sum(manual),
            unsafe=sum(unsafe),
            p50_ms=(times[14] + times[15]) / 2,
            p95_ms=times[math.ceil(0.95 * len(times)) - 1],
        )
    return result


if __name__ == "__main__":
    if sys.argv[1:] == ["--template"]:
        template(sys.stdout)
    elif len(sys.argv) == 2:
        with open(sys.argv[1], newline="", encoding="utf-8-sig") as source:
            for name, report in summarize(source).items():
                print(name, report)
    else:
        sys.exit("Supply --template or a completed CSV path")
