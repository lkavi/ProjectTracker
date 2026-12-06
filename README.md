# Project Tracker

A stage-by-stage deadline tracker for university and academic projects (thesis, dissertation, final-year or capstone project) and for smaller personal projects that run through a fixed sequence of milestones. Native SwiftUI for iPhone, iPad and Mac, with iCloud sync, a home-screen widget, and no accounts or analytics.

<p align="center">
  <img src="docs/screenshots/ios-pipeline.png" width="200" alt="Pipeline view on iPhone: progress bar, urgent banner, next-up stage with checklist">
  <img src="docs/screenshots/ios-stage-notes.png" width="200" alt="An expanded stage on iPhone with tasks, deadline, target date, notes and PDF slots">
  <img src="docs/screenshots/ios-library.png" width="200" alt="Reference library on iPhone with papers, links and notes">
  <img src="docs/screenshots/ios-settings.png" width="200" alt="Settings on iPhone: personal target buffer, daily reminders per stage, iCloud status">
</p>
<p align="center">
  <img src="docs/screenshots/mac-pipeline.png" width="820" alt="Pipeline view on Mac">
</p>

## Who it is for

- **Students** working through a final-year project, dissertation or thesis: proposal, literature review, methodology, implementation, evaluation, final submission, each with a real deadline and often a weighting.
- **Researchers** running a small study with a handful of dated milestones.
- **Anyone with a personal project** that breaks into ordered stages with dates: a certification, a portfolio, a side-project launch.

It is deliberately a single-person tool. One person, their stages, their deadlines. There is no collaboration, no server and no account.

## What it does

- **Templates and a date wizard.** Pick a template (final-year project, master's dissertation, PhD year plan, certification, personal project, or blank), give it a start date and a final deadline, and the stage deadlines are spread to fit.
- **Stages with deadlines and weights.** Every stage has a title, an optional deadline, an optional weighting such as "15%", and a checklist of tasks. A stage is done when every task is ticked. Add, rename, reorder and delete stages and tasks in the built-in editor.
- **Status at a glance.** Each stage is *done*, *in progress*, *overdue* or *upcoming*, computed from the deadline and your personal buffer.
- **Next-up spotlight and urgent banner.** The first unfinished stage is pinned at the top with its checklist. Anything due within three days gets a red banner.
- **Personal target buffer.** Aim to finish 0 to 7 days before the official date. The app and the widget show "your target" next to the real deadline.
- **Notes and PDFs per stage.** Free-form notes, plus draft PDFs and a final-submission PDF attached to each stage.
- **Reference library.** Papers, links, notes and PDFs in their own tab, with search, a To read / Reading / Read status, tags, a project filter, swipe actions, and BibTeX import and export.
- **Grades from the weightings.** Add a mark when a stage comes back. The app shows your weighted grade so far and the average you need on the remaining stages to reach your target.
- **Overview tab.** Everything due this week across all projects, plus a timeline of the stages of any project.
- **Word count targets.** Give a stage a word target, log your total as you write, and see the pace you need to finish by your target date.
- **Feedback rounds.** Record when a draft was sent, when feedback came back and when you revised it.
- **Meetings.** Log supervisor meetings with notes and action items, and turn an action into a task on a stage.
- **Submission tracker.** Papers and posters with a venue, a status (draft, submitted, under review, revisions, accepted, rejected) and dates.
- **Share progress.** A progress picture or a read-only PDF report to send to a supervisor.
- **Siri and Shortcuts.** "What's my next deadline" and "Log words".
- **Undo and keyboard shortcuts.** Undo a ticked or deleted task; on Mac, shortcuts for a new project, the editor, settings and the four tabs.
- **Daily reminders and deadline alerts.** Per-stage local notifications on the weekdays and time you choose, for every project, plus optional alerts 7 days and 1 day before a deadline. Deadlines can carry a due time. Nothing is scheduled until you ask for it.
- **Multiple projects.** Create, switch, rename and delete projects. Resetting progress requires typing CONFIRM.
- **Lock Screen countdown.** A Lock Screen widget with the days left to the next deadline.
- **Widget in three sizes.** Next stage, deadline, target, task checklist and notes. Long-press the widget to pin it to one project or let it follow whichever project is active.
- **iCloud sync.** Projects, notes, PDFs and references sync between your Mac and iPhone through your own iCloud Drive. It also works offline and without an iCloud account, using local storage.
- **Tailor the template with an AI assistant.** Copy a ready-made prompt, paste it into any assistant, answer its questions, then paste its reply back with Import from Clipboard. A preview shows what will change before anything is saved, and ticked tasks survive the round-trip.
- **Share to Project Tracker from any app.** On iPhone and iPad the app appears in the share sheet, so the assistant's reply, or a project file someone sent you, can be shared straight into it. Files also open directly from Files, Mail or Finder.
- **Paste a deadline list.** Paste the deadline table from a module handbook; every line with a date becomes a stage and bullet points become tasks, ready to tidy in the editor. No AI involved.
- **Share as Template.** Send your stages to coursemates with progress stripped out. They open the file and get their own copy.

## Tailoring a project with an AI assistant

1. **Create a project** from a template with your start date and final deadline.
2. **Copy the prompt.** Project menu → *Copy Prompt for AI* (also offered right after creating a project). The prompt carries the rules, a place for your situation and the project JSON; if you paste it without describing your project, the assistant is told to ask you first.
3. **Answer the assistant's questions**: your real stages or submission steps, their deadlines, any weightings.
4. **Import.** Copy the assistant's reply, then Project menu → *Import from Clipboard*. A preview lists the stages, tasks and dates and says whether it replaces the current project or adds a new one. *Import File…* and opening a `.json` from Files, Mail or Finder work the same way.

Stages and tasks are matched by UUID, so renaming or reordering never loses progress. The importer is deliberately forgiving: it strips markdown fences and commentary (even a whole pasted prompt), accepts tasks written as bare strings, invents missing ids, de-duplicates repeated ids, and drops progress for tasks that no longer exist.

```json
{
  "schemaVersion": 1,
  "id": "3F2504E0-4F89-41D3-9A0C-0305E82C3301",
  "_instructions": "HOW TO TAILOR THIS TRACKER TO YOUR PROJECT ...",
  "definition": {
    "name": "MSc Dissertation",
    "topic": "Short-term energy-demand forecasting for campus buildings",
    "stages": [
      {
        "id": "…", "title": "Methodology & Design", "weight": "10%", "deadline": "2026-09-20",
        "tasks": [ { "id": "…", "title": "Define evaluation metrics (MAE, RMSE, MAPE)" } ]
      }
    ]
  },
  "progress": { "completedTaskIDs": [ "…" ] }
}
```

## Requirements

- iOS 17 / iPadOS 17 or later, macOS 14 or later.
- Xcode 26 or later to build.

## Building it yourself

```bash
git clone https://github.com/lkavi/ProjectTracker.git
cd ProjectTracker
cp Config/Local.xcconfig.example Config/Local.xcconfig   # then put your Apple Team ID in it
open ProjectTracker.xcodeproj
```

Select the **ProjectTracker** scheme and run on *My Mac* or an iPhone simulator. `Config/Local.xcconfig` is git-ignored, so your Team ID never ends up in a commit.

**If you fork this to ship your own build**, the Apple-registered identifiers belong to the original developer account and must be replaced with yours: the bundle identifiers in the app and widget targets, the iCloud container `iCloud.lkavi.fyppipeline` and the App Group `group.lkavi.fyppipeline` in both `.entitlements` files, `CloudContainer.containerID`, and `ProgressStore.appGroupID`. Xcode's automatic signing registers new identifiers for you once they are changed. The `FYPPipeline` folder name inside the container is the app's original name and is kept on purpose so that existing users' data keeps loading.

## Running the tests

```bash
xcodebuild test -project ProjectTracker.xcodeproj -scheme ProjectTracker \
  -destination 'platform=macOS' -only-testing:ProjectTrackerTests
```

The unit tests cover the status rules, the lenient JSON decoding, the progress helpers and the import pipeline.

The UI tests drive the real app on a simulator. They launch it with `--ui-testing`, which keeps all data in a scratch folder and skips iCloud, so they never touch real projects:

```bash
xcodebuild test -project ProjectTracker.xcodeproj -scheme ProjectTracker \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -only-testing:ProjectTrackerUITests
```

## Project layout

```
ProjectTracker/                 App target (SwiftUI, iOS + macOS in one target)
  ProjectTrackerApp.swift         Entry point, iCloud container bootstrap
  ContentView.swift               Stages tab: header, attention banner, next-up card, stage list, project menu, import flow
  NewProjectView.swift            Name, template and dates for a new project
  StageEditorView.swift           Add, rename, reorder and delete stages and tasks
  ImportPreviewView.swift         What an import will change, before it is saved
  SetupGuideView.swift            The three ways to shape a new project: AI prompt, editor, file
  ProjectTemplates.swift          Built-in templates with relative deadline positions
  Components.swift                Status badge, tag capsule, section title, card surface
  PasteDeadlinesView.swift        Paste a deadline list, review the draft stages
  DeadlineListParser.swift        Dates, titles, weights and bullet tasks out of pasted text
  StageRowView.swift              Collapsible stage card with checklist
  StageNotesView.swift            Per-stage notes plus draft / final PDFs
  ResearchView.swift              Library tab: references and submissions
  BibTeX.swift, LibraryFilter.swift  BibTeX import/export, search and filters
  SubmissionsView.swift           Submission tracker
  MeetingsView.swift              Meetings tab: notes and action items
  OverviewView.swift              Overview tab: this week across projects, stage timeline
  ThisWeek.swift, StageTimeline.swift  The data and drawing behind the Overview tab
  ProjectsModel.swift             Observable model shared by the tabs: projects, records, undo
  ProjectRecords.swift            Marks, due times, word log, feedback, meetings, submissions (one file per project)
  GradeMath.swift, GradesView.swift, GradeSummaryCard.swift, StageGradeRow.swift  Weighted grades
  WritingMath.swift, WritingLogView.swift, StageWritingRow.swift  Word targets and the writing log
  FeedbackMath.swift, FeedbackRoundsView.swift, StageFeedbackRow.swift  Feedback and revision rounds
  ShareProgressView.swift, ProgressCard.swift, ProgressReport.swift  Progress picture and PDF report
  NotificationPlanner.swift       Works out which reminders and deadline alerts to schedule
  AppIntents.swift                Siri and Shortcuts actions
  AppCommands.swift               Mac menu commands and keyboard shortcuts
  NotificationSettingsView.swift  Settings: target buffer, daily reminders, iCloud status
  NotificationStore.swift         Reminder preferences and scheduling
  ProjectStore.swift              Project JSON files, export/import, widget snapshots
  ArtifactsStore.swift            Notes and PDF persistence per stage
  ResearchStore.swift             Library persistence
  CloudContainer.swift            iCloud Drive resolution, coordinated file I/O, change monitoring
  StorageErrors.swift             Collects file-system failures for the "Couldn't save" alert
  UITestSupport.swift             --ui-testing launch hooks: scratch data folder, no iCloud
  PrivacyInfo.xcprivacy           Privacy manifest
Shared/                         Model, status rules, widget snapshot store and the share inbox (compiled into app, widget and share extension)
ProjectTrackerWidget/           WidgetKit extension with a per-project configuration intent
ProjectTrackerShare/            iOS share extension: drops shared text or files into the App Group inbox
ProjectTrackerTests/            Unit tests (Swift Testing)
ProjectTrackerUITests/          XCUITest flows: first project, stage completion, relaunch, reset, settings, library
Config/                         Shared.xcconfig and Local.xcconfig.example (Team ID lives in the ignored Local.xcconfig)
Tools/generate_icon.swift       Script that renders the app icon PNGs
Tools/generate_poster.swift     Script that turns a capture into an App Store poster (headline plus framed screen)
Tools/make_sample_data.py       Sample data for screenshots, with dates relative to today
docs/                           README screenshots, App Store listing copy, publishing guide and store screenshots
```

## Where your data lives

Everything is plain files in your own iCloud Drive container (or local Documents when iCloud is unavailable): one JSON file per project, one JSON file of records per project (marks, word log, feedback, meetings, submissions), one JSON file of notes per stage, PDFs in per-stage folders, and a JSON index for the library. The app never talks to a server. See [PRIVACY.md](PRIVACY.md).

## Current limitations

- English only.
- One person per project: there is no sharing or collaboration.
