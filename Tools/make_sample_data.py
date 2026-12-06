#!/usr/bin/env python3
"""Writes sample data for screenshots and UI checks into a data folder.

    python3 Tools/make_sample_data.py <data-root>

<data-root> is the folder the app reads when launched with --ui-testing
(UITestSupport.dataRoot: <app tmp>/ProjectTrackerUITests). Dates are relative
to today so the captures never look stale. Nothing here is personal data.
"""
import json
import os
import sys
import uuid
from datetime import date, datetime, timedelta, timezone

root = sys.argv[1]
today = date.today()


def day(offset):
    return (today + timedelta(days=offset)).isoformat()


def stamp(offset, hour=10):
    d = today + timedelta(days=offset)
    return datetime(d.year, d.month, d.day, hour, 0, tzinfo=timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def uid(n):
    return str(uuid.UUID(int=n)).upper()


def stage(n, title, weight, offset, tasks):
    return {
        "id": uid(0x5000 + n * 16),
        "title": title,
        "weight": weight,
        "deadline": day(offset),
        "tasks": [{"id": uid(0x5000 + n * 16 + i + 1), "title": t} for i, t in enumerate(tasks)],
    }


def write(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(obj, f, indent=2, sort_keys=True)


# ---------------------------------------------------------------- project 1
p1 = "00000000-0000-0000-0000-0000000A11CE"
stages = [
    stage(1, "Proposal & Scope", "10%", -95,
          ["Agree the research question with your supervisor", "Write the 1,000-word proposal", "Submit the ethics form"]),
    stage(2, "Literature Review", "20%", -50,
          ["Collect 25 core papers", "Build the comparison matrix", "Write the review chapter"]),
    stage(3, "Methodology & Design", "10%", -12,
          ["Choose models: LSTM and gradient boosting baseline", "Define evaluation metrics (MAE, RMSE, MAPE)",
           "Justify the train, validation and test split"]),
    stage(4, "Implementation", "20%", 5,
          ["Clean the smart-meter data", "Train the baseline model", "Train the LSTM model", "Write the implementation chapter"]),
    stage(5, "Evaluation & Analysis", None, 33,
          ["Run the full comparison", "Plot error by building type", "Write the analysis chapter"]),
    stage(6, "Final Dissertation Draft", None, 61,
          ["Assemble all chapters", "Send the full draft to your supervisor", "Apply feedback", "Check references and formatting"]),
    stage(7, "Final Submission & Viva", "40%", 82,
          ["Submit the dissertation", "Prepare viva slides", "Rehearse the viva"]),
]
done = [t["id"] for s in stages[:3] for t in s["tasks"]] + [t["id"] for t in stages[3]["tasks"][:2]]
write(f"{root}/projects/{p1}.json", {
    "schemaVersion": 1,
    "id": p1,
    "createdAt": stamp(-130),
    "definition": {
        "name": "MSc Dissertation",
        "topic": "Short-term energy-demand forecasting for campus buildings",
        "stages": stages,
    },
    "progress": {"completedTaskIDs": sorted(done)},
})

s = [x["id"] for x in stages]
write(f"{root}/records/{p1}.json", {
    "marks": {s[0]: 72, s[1]: 66, s[2]: 70},
    "gradeTarget": 70,
    "completedAt": {s[0]: stamp(-98), s[1]: stamp(-51), s[2]: stamp(-15)},
    "dueTimes": {s[3]: "13:00", s[6]: "16:00"},
    "wordTargets": {s[1]: 6000, s[3]: 4000, s[5]: 12000},
    "wordLog": (
        [{"id": uid(0x7000), "stageID": s[1], "date": stamp(-52), "count": 6150}]
        + [{"id": uid(0x7001 + i), "stageID": s[3], "date": stamp(off, 18), "count": c}
           for i, (off, c) in enumerate([(-6, 600), (-5, 980), (-4, 1340), (-3, 1720), (-2, 2050), (-1, 2380), (0, 2650)])]
    ),
    "feedback": [
        {"id": uid(0x7100), "stageID": s[1], "sentAt": stamp(-64), "receivedAt": stamp(-58), "revisedAt": stamp(-53),
         "note": "Tighten the gap statement and add two 2025 papers."},
        {"id": uid(0x7101), "stageID": s[3], "sentAt": stamp(-4), "note": ""},
    ],
    "meetings": [
        {"id": uid(0x7200), "date": stamp(-3, 14), "title": "Supervisor meeting",
         "notes": "Baseline results look sensible. Agreed to drop the weekend-only model and focus on the two main ones.",
         "actions": [
             {"id": uid(0x7201), "title": "Send the implementation chapter draft by Friday", "done": False},
             {"id": uid(0x7202), "title": "Add a holiday feature to the dataset", "done": True},
             {"id": uid(0x7203), "title": "Book the next meeting", "done": True},
         ]},
        {"id": uid(0x7210), "date": stamp(-17, 11), "title": "Methodology check-in",
         "notes": "Split approved. Use MAPE as the headline metric.",
         "actions": [{"id": uid(0x7211), "title": "Share the metrics table", "done": True}]},
    ],
    "submissions": [
        {"id": uid(0x7300), "title": "Forecasting campus energy demand with LSTMs", "venue": "Student Research Conference",
         "status": "underReview", "submittedAt": stamp(-20), "link": "", "notes": "Decision expected next month."},
        {"id": uid(0x7301), "title": "Poster: a year of smart-meter data", "venue": "Department showcase",
         "status": "accepted", "submittedAt": stamp(-70), "decisionAt": stamp(-45), "link": "", "notes": ""},
    ],
})

# ---------------------------------------------------------------- project 2
p2 = "00000000-0000-0000-0000-0000000B0B0B"
stages2 = [
    stage(20, "Problem set 3", "15%", -9, ["Finish questions 1 to 4", "Submit on the portal"]),
    stage(21, "Group presentation", "25%", 2, ["Agree the slide outline", "Record the demo", "Rehearse once together"]),
    stage(22, "Final report", "60%", 6, ["Write the results section", "Proofread", "Submit"]),
]
write(f"{root}/projects/{p2}.json", {
    "schemaVersion": 1,
    "id": p2,
    "createdAt": stamp(-60),
    "definition": {"name": "Machine Learning module", "topic": None, "stages": stages2},
    "progress": {"completedTaskIDs": sorted([t["id"] for t in stages2[0]["tasks"]] + [stages2[1]["tasks"][0]["id"]])},
})
write(f"{root}/records/{p2}.json", {
    "marks": {stages2[0]["id"]: 78},
    "completedAt": {stages2[0]["id"]: stamp(-10)},
})

# ---------------------------------------------------------------- library
def ref_date(offset):
    # The library index uses Foundation's default date coding: seconds since 2001-01-01.
    d = today + timedelta(days=offset)
    return (datetime(d.year, d.month, d.day, 10, 0, tzinfo=timezone.utc)
            - datetime(2001, 1, 1, tzinfo=timezone.utc)).total_seconds()


def ref(n, name, authors, year, status, tags, notes, offset, project=p1, link=""):
    return {"id": uid(0x9000 + n), "name": name, "authors": authors, "year": year, "status": status,
            "tags": tags, "notes": notes, "link": link, "addedAt": ref_date(offset), "projectID": project,
            "citationKey": "", "entryType": "article", "doi": ""}


write(f"{root}/research/index.json", [
    ref(1, "Deep learning for short-term load forecasting: a review", "Hong, Fan and Wang", 2024, "read",
        ["review", "LSTM"], "Good overview of where LSTMs beat tree models. Use table 3 in the literature review.", -70),
    ref(2, "Gradient boosting baselines for building energy demand", "Amara and Lindqvist", 2023, "read",
        ["baseline"], "Their feature set is close to mine. Holiday flags mattered most.", -62),
    ref(3, "Smart-meter data cleaning in practice", "Okafor et al.", 2022, "reading",
        ["data"], "Section 4 on gap filling is the useful part.", -30),
    ref(4, "Evaluating forecasts: MAPE and its problems", "Rivera and Chen", 2021, "toRead",
        ["metrics"], "", -9),
    ref(5, "Campus energy use after hybrid teaching", "University Estates report", 2025, "toRead",
        ["context"], "", -4, link="https://example.org/estates-report"),
    ref(6, "Ensemble methods: course notes", "Module handbook", 2026, "reading",
        ["notes"], "", -12, project=p2),
])

print(f"wrote sample data to {root} (active project id {p1})")
