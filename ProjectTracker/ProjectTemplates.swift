import Foundation

/// A starting structure for a new project. Stage deadlines are stored as a
/// position between 0 (start date) and 1 (final deadline) so any template can
/// be stretched over the dates the user actually has.
struct ProjectTemplate: Identifiable, Hashable {
    struct Stage: Hashable {
        let title: String
        let position: Double
        let tasks: [String]
        /// Graded weighting for summative stages, e.g. "15%"; nil for formative ones.
        var weight: String? = nil
    }

    let id: String
    let name: String
    let summary: String
    let stages: [Stage]

    /// Concrete stages with deadlines spread between `start` and `end`.
    func makeStages(start: Date, end: Date) -> [ProjectStage] {
        let cal = Calendar.current
        let startDay = cal.startOfDay(for: start)
        let endDay = max(cal.startOfDay(for: end), startDay)
        let span = endDay.timeIntervalSince(startDay)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return stages.map { stage in
            let date = startDay.addingTimeInterval(span * min(max(stage.position, 0), 1))
            return ProjectStage(title: stage.title,
                                weight: stage.weight,
                                deadline: f.string(from: cal.startOfDay(for: date)),
                                tasks: stage.tasks.map { ProjectTask(title: $0) })
        }
    }

    static var `default`: ProjectTemplate { all[0] }

    static let all: [ProjectTemplate] = [
        ProjectTemplate(
            id: "final-year-project",
            name: "Final-year project",
            summary: "Proposal, literature, build, evaluation, report and demo.",
            stages: [
                Stage(title: "Proposal & Scope", position: 0.10, tasks: [
                    "Agree the topic and scope with your supervisor",
                    "Submit the proposal"]),
                Stage(title: "Literature Review", position: 0.25, tasks: [
                    "Read the key papers",
                    "Write up the research gap"]),
                Stage(title: "Requirements & Design", position: 0.40, tasks: [
                    "List the requirements",
                    "Draft the design"]),
                Stage(title: "Implementation", position: 0.62, tasks: [
                    "Build the core",
                    "Show progress to your supervisor"]),
                Stage(title: "Testing & Evaluation", position: 0.78, tasks: [
                    "Run the evaluation",
                    "Write up the results"]),
                Stage(title: "Report Draft", position: 0.90, tasks: [
                    "Put the chapters into one draft",
                    "Revise after feedback"]),
                Stage(title: "Final Submission & Demo", position: 1.0, tasks: [
                    "Proofread and check references",
                    "Rehearse the demo, then submit"]),
            ]),
        ProjectTemplate(
            id: "westminster-iit-fyp",
            name: "Westminster / IIT Sri Lanka FYP",
            summary: "Chapters, SRS, PPRS, POC, IPD, testing and the final thesis.",
            stages: [
                Stage(title: "Introduction Chapter", position: 0.00, tasks: [
                    "Get your topic signed off",
                    "Write the problem, aim and objectives"]),
                Stage(title: "Methodology Chapter", position: 0.05, tasks: [
                    "Choose your research approach",
                    "Draft and submit the chapter"]),
                Stage(title: "Literature Review Chapter", position: 0.28, tasks: [
                    "Build a literature review matrix",
                    "Write up the research gap"]),
                Stage(title: "SRS", position: 0.38, tasks: [
                    "List the requirements",
                    "Draft the architecture diagram"]),
                Stage(title: "PPRS: Document and Video", position: 0.51, tasks: [
                    "Write the PPRS document",
                    "Record the video"], weight: "15%"),
                Stage(title: "Proof of Concept", position: 0.62, tasks: [
                    "Build a small working piece",
                    "Write up what it showed"]),
                Stage(title: "Design and Prototype", position: 0.74, tasks: [
                    "Finalise the design",
                    "Build the fuller prototype"]),
                Stage(title: "IPD: Document and Demo", position: 0.82, tasks: [
                    "Write the IPD report",
                    "Record the demo"], weight: "15%"),
                Stage(title: "Testing and Evaluation", position: 0.90, tasks: [
                    "Run the evaluation",
                    "Write up results and limitations"]),
                Stage(title: "Thesis Draft", position: 0.95, tasks: [
                    "Put the chapters into one draft",
                    "Revise after supervisor review"]),
                Stage(title: "Final Submission", position: 1.0, tasks: [
                    "Proofread and check references",
                    "Package the code, then submit"], weight: "70%"),
            ]),
        ProjectTemplate(
            id: "masters-dissertation",
            name: "Dissertation or thesis",
            summary: "Proposal, literature, research, full draft and submission.",
            stages: [
                Stage(title: "Proposal", position: 0.12, tasks: [
                    "Agree the research question",
                    "Submit the proposal"]),
                Stage(title: "Literature Review", position: 0.32, tasks: [
                    "Read the core papers",
                    "Draft the review chapter"]),
                Stage(title: "Research & Analysis", position: 0.70, tasks: [
                    "Collect the data",
                    "Analyse it and write up the results"]),
                Stage(title: "Full Draft", position: 0.90, tasks: [
                    "Write the discussion and conclusion",
                    "Revise after feedback"]),
                Stage(title: "Final Submission", position: 1.0, tasks: [
                    "Proofread and check references",
                    "Submit"]),
            ]),
        ProjectTemplate(
            id: "certification",
            name: "Exam or certification",
            summary: "Plan, study, practice papers and exam day.",
            stages: [
                Stage(title: "Plan", position: 0.10, tasks: [
                    "List the topics",
                    "Book the exam"]),
                Stage(title: "Study", position: 0.65, tasks: [
                    "Work through every topic",
                    "Make summary notes"]),
                Stage(title: "Practice & Revision", position: 0.93, tasks: [
                    "Sit two timed practice papers",
                    "Revise weak topics"]),
                Stage(title: "Exam Day", position: 1.0, tasks: [
                    "Sit the exam"]),
            ]),
        ProjectTemplate(
            id: "personal-project",
            name: "Personal project",
            summary: "Plan, build, test and launch.",
            stages: [
                Stage(title: "Plan", position: 0.15, tasks: [
                    "Write down what done looks like",
                    "Break the work into pieces"]),
                Stage(title: "Build", position: 0.60, tasks: [
                    "Build the core"]),
                Stage(title: "Test & Polish", position: 0.90, tasks: [
                    "Try it end to end",
                    "Fix what you found"]),
                Stage(title: "Launch", position: 1.0, tasks: [
                    "Publish or hand over"]),
            ]),
        ProjectTemplate(
            id: "blank",
            name: "Start from scratch",
            summary: "One empty stage. Add your own.",
            stages: [
                Stage(title: "First stage", position: 1.0, tasks: ["First task"]),
            ]),
    ]
}
