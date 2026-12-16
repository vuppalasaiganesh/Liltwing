import csv
from io import StringIO

import pytest

from scripts.liltwing_compare import summarize, template


def results():
    sheet = StringIO()
    template(sheet)
    rows = list(csv.reader(StringIO(sheet.getvalue())))
    assert len(rows) == 61
    for row in rows[1:]:
        row[3:] = [int(row[1] == "Liltwing"), 2, 0, 0, int(row[0]) * 100]
    return rows


def score(rows):
    sheet = StringIO()
    csv.writer(sheet).writerows(rows)
    return summarize(StringIO(sheet.getvalue()))


def test_matched_results():
    data = score(results())
    assert data["Liltwing"] == dict(completed=30, corrections=60, manual=0,
                                    unsafe=0, p50_ms=1550, p95_ms=2900)
    assert data["Skydive"]["completed"] == 0


@pytest.mark.parametrize("bad", ["duplicate", "missing", "blank", "wrong_task", "negative"])
def test_reject_incomplete_or_unmatched_results(bad):
    rows = results()
    if bad == "duplicate":
        rows.append(rows[1])
    elif bad == "missing":
        rows.pop()
    elif bad == "blank":
        rows[1][3] = ""
    elif bad == "wrong_task":
        rows[1][2] = "different"
    else:
        rows[1][-1] = -1
    with pytest.raises(ValueError):
        score(rows)
