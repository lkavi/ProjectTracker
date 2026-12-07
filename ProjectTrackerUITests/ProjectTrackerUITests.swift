import XCTest

/// End-to-end flows against a fresh, isolated data set. The app is launched
/// with `--ui-testing` (all data in a scratch folder, iCloud skipped) and
/// `--ui-testing-reset` (scratch folder and preferences wiped at launch), so
/// every test starts from the first-run empty state.
final class ProjectTrackerUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset"]
        app.launch()
    }

    // MARK: - Both platforms

    func testLaunchShowsEmptyState() {
        XCTAssertTrue(app.staticTexts["No projects yet"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["new-project-button"].exists)
    }

    #if os(iOS)
    // MARK: - iPhone / iPad flows

    private var progressSummary: XCUIElement { app.staticTexts["progress-summary"] }
    private var nextUpTitle: XCUIElement { app.staticTexts["next-up-title"] }

    private let firstStageTasks = [
        "Define your topic, problem statement, and objectives",
        "Agree scope and success criteria with your supervisor",
        "Write and submit the proposal",
    ]

    /// The first on-screen element with exactly this accessibility label.
    private func element(labeled label: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", label))
            .firstMatch
    }

    /// Creates a project from the empty state (default template, default
    /// dates) and dismisses the setup guide.
    private func createProject(named name: String, dismissGuide: Bool = true) {
        XCTAssertTrue(app.staticTexts["No projects yet"].waitForExistence(timeout: 10))
        app.buttons["new-project-button"].tap()

        let field = app.textFields["project-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["create-project-button"].tap()

        let notNow = app.buttons["guide-not-now-button"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 8), "the setup guide appears after creating a project")
        if dismissGuide {
            notNow.tap()
            XCTAssertTrue(progressSummary.waitForExistence(timeout: 5))
        }
    }

    /// Ticks every task of the template's first stage in the Next Up card.
    private func completeFirstStage() {
        for title in firstStageTasks {
            let toggle = element(labeled: title)
            XCTAssertTrue(toggle.waitForExistence(timeout: 5), "task \"\(title)\" should be visible")
            toggle.tap()
        }
    }

    func testNewProjectStartsFromTemplateAndTracksStageCompletion() {
        createProject(named: "Thesis")
        XCTAssertEqual(progressSummary.label, "0 of 7 stages done")
        XCTAssertTrue(nextUpTitle.label.contains("Stage 1 of 7"))

        completeFirstStage()

        XCTAssertEqual(progressSummary.label, "1 of 7 stages done")
        XCTAssertTrue(nextUpTitle.label.contains("Stage 2 of 7"))
    }

    func testProgressSurvivesRelaunch() {
        createProject(named: "Thesis")
        completeFirstStage()
        XCTAssertEqual(progressSummary.label, "1 of 7 stages done")

        app.terminate()
        app.launchArguments = ["--ui-testing"]   // same scratch data, no reset
        app.launch()

        XCTAssertTrue(progressSummary.waitForExistence(timeout: 10))
        XCTAssertEqual(progressSummary.label, "1 of 7 stages done")
        XCTAssertTrue(app.navigationBars["Thesis"].exists)
    }

    func testResetProgressRequiresTypedConfirmation() {
        createProject(named: "Thesis")
        completeFirstStage()
        XCTAssertEqual(progressSummary.label, "1 of 7 stages done")

        app.buttons["more-menu"].tap()
        let reset = element(labeled: "Reset Progress")
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.tap()

        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertFalse(alert.buttons["Reset"].isEnabled, "Reset stays disabled until CONFIRM is typed")
        let field = alert.textFields.firstMatch
        field.tap()
        field.typeText("CONFIRM")
        XCTAssertTrue(alert.buttons["Reset"].isEnabled)
        alert.buttons["Reset"].tap()

        XCTAssertEqual(progressSummary.label, "0 of 7 stages done")
    }

    func testSettingsSheetShowsTargetAndReminders() {
        createProject(named: "Thesis")
        app.buttons["settings-button"].tap()

        XCTAssertTrue(app.staticTexts["Personal target deadline"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Proposal & Scope"].exists, "every stage gets a reminder row")

        app.buttons["Done"].tap()
        XCTAssertTrue(progressSummary.waitForExistence(timeout: 5))
    }

    func testCopyPromptThenImportFromClipboardShowsPreview() {
        createProject(named: "Thesis", dismissGuide: false)
        app.buttons["copy-prompt-button"].tap()
        XCTAssertTrue(app.buttons["Prompt Copied"].waitForExistence(timeout: 5))

        // The clipboard now holds the whole prompt; the importer digs the JSON
        // out of it, so a preview for the same project must appear.
        app.buttons["Import from Clipboard"].tap()
        let confirm = app.buttons["confirm-import-button"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        XCTAssertEqual(confirm.label, "Replace", "same project id means the import replaces it")
        XCTAssertTrue(app.staticTexts["Thesis"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(progressSummary.waitForExistence(timeout: 5))
    }

    func testPasteDeadlineListBuildsStages() {
        createProject(named: "Thesis", dismissGuide: false)
        app.buttons["guide-paste-deadlines-button"].tap()

        let field = app.textViews["deadline-list-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Proposal - 1 December 2026\nFinal report - 1 April 2027")
        XCTAssertTrue(app.staticTexts["deadline-list-summary"].label.hasPrefix("Found 2 stages"))

        app.buttons["review-stages-button"].tap()
        let done = app.buttons["save-stages-button"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()

        XCTAssertTrue(progressSummary.waitForExistence(timeout: 5))
        XCTAssertEqual(progressSummary.label, "0 of 2 stages done")
    }

    /// Pasting an updated list into an existing project moves the matching
    /// stage's date, adds the new one, and keeps ticked progress.
    func testPastingAnUpdateKeepsProgressAndAddsStages() {
        createProject(named: "Thesis")
        completeFirstStage()
        XCTAssertEqual(progressSummary.label, "1 of 7 stages done")

        app.buttons["project-menu"].tap()
        let update = element(labeled: "Update Deadlines…")
        XCTAssertTrue(update.waitForExistence(timeout: 5), "menu item")
        update.tap()

        let field = app.textViews["deadline-list-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "paste field")
        field.tap()
        field.typeText("Proposal & Scope - 1 December 2026\nEthics form - 5 December 2026")
        let summary = app.staticTexts["deadline-list-summary"].label
        XCTAssertTrue(summary.contains("1 new stage"), summary)
        XCTAssertTrue(summary.contains("6 stages aren't in the pasted text"), summary)

        app.buttons["review-stages-button"].tap()
        let save = app.buttons["save-stages-button"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "review screen")
        XCTAssertEqual(save.label, "Update")
        save.tap()

        XCTAssertTrue(progressSummary.waitForExistence(timeout: 5), "back on the project")
        XCTAssertEqual(progressSummary.label, "1 of 8 stages done")
    }

    /// A stage card's Edit button opens that one stage; renaming it sticks.
    func testEditingAStageFromItsCard() {
        createProject(named: "Thesis")

        // The current stage's card starts expanded; Edit is in its More menu.
        let more = app.buttons["stage-more-menu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "more menu")
        more.tap()
        let edit = app.buttons["edit-stage-button"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "edit button")
        edit.tap()

        let title = app.textFields["Title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "stage editor")
        let original = title.value as? String ?? ""
        title.tap()
        title.typeText(" v2")
        app.buttons["save-stage-button"].tap()

        XCTAssertTrue(app.staticTexts["\(original) v2"].firstMatch.waitForExistence(timeout: 5), "renamed card")
        XCTAssertEqual(progressSummary.label, "0 of 7 stages done")
    }

    /// From the empty state: paste a course email (greeting, a dated list,
    /// sign-off) and get a new project with just the dated stages.
    func testPastingADeadlinesEmailCreatesAProject() {
        app.buttons["paste-deadlines-card"].tap()

        let name = app.textFields["paste-project-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Final Year Project\n")

        let field = app.textViews["deadline-list-field"]
        field.tap()
        field.typeText("Hi all, please note the deadlines below.\nProposal - 17 October 2026\nFinal report - 1 April 2027 - 70%\nRegards, Module Leader")
        XCTAssertTrue(app.staticTexts["deadline-list-summary"].label.hasPrefix("Found 2 stages"))

        app.buttons["review-stages-button"].tap()
        let create = app.buttons["save-stages-button"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()

        XCTAssertTrue(progressSummary.waitForExistence(timeout: 5))
        XCTAssertEqual(progressSummary.label, "0 of 2 stages done")
        XCTAssertTrue(app.navigationBars["Final Year Project"].exists)
    }

    func testLibraryAddsReference() {
        let tab = app.tabBars.buttons["Library"]
        (tab.exists ? tab : element(labeled: "Library")).tap()
        XCTAssertTrue(app.staticTexts["No references yet"].waitForExistence(timeout: 5))
        app.buttons["Add First Reference"].tap()

        let field = app.textFields["reference-title-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Attention Is All You Need\n")   // Return dismisses the keyboard
        app.buttons["add-reference-button"].tap()

        XCTAssertTrue(app.staticTexts["1 reference"].waitForExistence(timeout: 5))
        let saved = app.textFields
            .matching(NSPredicate(format: "value == %@", "Attention Is All You Need"))
            .firstMatch
        XCTAssertTrue(saved.exists)
    }
    #endif
}
