import Foundation
import Testing
@testable import ProjectTracker

// MARK: - ResearchItem storage compatibility

@MainActor
struct ResearchItemCodingTests {
    /// Exactly what 1.2 wrote to research/index.json (plain JSONEncoder, so
    /// the date is seconds since 2001).
    private let v12JSON = """
    [
      {
        "id": "6B1F3C2A-8E1D-4B52-9C0A-1F2E3D4C5B6A",
        "name": "Attention Is All You Need",
        "filename": "0F6B6E9C-1111-2222-3333-444455556666.pdf",
        "fileDisplayName": "vaswani2017",
        "link": "https://arxiv.org/abs/1706.03762",
        "notes": "Read section 3 again",
        "addedAt": 780000000
      },
      {
        "id": "7C2E4D3B-9F2E-4C63-8D1B-2A3F4E5D6C7B",
        "name": "No file",
        "link": "",
        "notes": "",
        "addedAt": 780000100
      }
    ]
    """

    @Test func decodesA12Index() throws {
        let items = try JSONDecoder().decode([ResearchItem].self, from: Data(v12JSON.utf8))
        #expect(items.count == 2)
        let first = items[0]
        #expect(first.id == UUID(uuidString: "6B1F3C2A-8E1D-4B52-9C0A-1F2E3D4C5B6A"))
        #expect(first.name == "Attention Is All You Need")
        #expect(first.filename == "0F6B6E9C-1111-2222-3333-444455556666.pdf")
        #expect(first.fileDisplayName == "vaswani2017")
        #expect(first.link == "https://arxiv.org/abs/1706.03762")
        #expect(first.notes == "Read section 3 again")
        #expect(first.addedAt == Date(timeIntervalSinceReferenceDate: 780000000))
        // New fields fall back to their defaults.
        #expect(first.status == .toRead)
        #expect(first.tags.isEmpty)
        #expect(first.authors.isEmpty)
        #expect(first.year == nil)
        #expect(first.projectID == nil)
        #expect(items[1].filename == nil)
    }

    @Test func roundTripsNewFields() throws {
        let project = UUID()
        let item = ResearchItem(name: "Paper", status: .reading, tags: ["method", "core"],
                                authors: "Ada Lovelace", year: 1843, projectID: project,
                                citationKey: "lovelace1843", entryType: "article", doi: "10.1/x")
        let data = try JSONEncoder().encode([item])
        let back = try JSONDecoder().decode([ResearchItem].self, from: data)
        #expect(back == [item])
    }

    @Test func unknownStatusFallsBackInsteadOfFailing() throws {
        let json = #"[{"id":"6B1F3C2A-8E1D-4B52-9C0A-1F2E3D4C5B6A","name":"X","addedAt":0,"status":"skimmed"}]"#
        let items = try JSONDecoder().decode([ResearchItem].self, from: Data(json.utf8))
        #expect(items.first?.status == .toRead)
    }
}

// MARK: - Filtering

@MainActor
struct LibraryFilterTests {
    let projectA = UUID()
    let projectB = UUID()

    var items: [ResearchItem] {
        [
            ResearchItem(name: "Deep Learning", notes: "textbook", status: .read,
                         tags: ["ML"], authors: "Ian Goodfellow", year: 2016, projectID: projectA),
            ResearchItem(name: "Grounded Theory", link: "https://example.org/gt",
                         status: .reading, tags: ["methods"], projectID: projectB),
            ResearchItem(name: "Unassigned note", notes: "about interviews"),
        ]
    }

    @Test func searchCoversTitleAuthorsNotesTagsAndLink() {
        func names(_ q: String) -> [String] {
            LibraryFilter(search: q).apply(to: items, activeProjectID: nil).map(\.name)
        }
        #expect(names("deep") == ["Deep Learning"])
        #expect(names("goodfellow") == ["Deep Learning"])
        #expect(names("interviews") == ["Unassigned note"])
        #expect(names("METHODS") == ["Grounded Theory"])
        #expect(names("example.org") == ["Grounded Theory"])
        #expect(names("deep textbook") == ["Deep Learning"])
        #expect(names("deep interviews").isEmpty)
        #expect(names("  ").count == 3)
    }

    @Test func statusTagAndScope() {
        #expect(LibraryFilter(status: .reading).apply(to: items, activeProjectID: nil).map(\.name) == ["Grounded Theory"])
        #expect(LibraryFilter(tag: "ml").apply(to: items, activeProjectID: nil).map(\.name) == ["Deep Learning"])
        let scoped = LibraryFilter(scope: .thisProject).apply(to: items, activeProjectID: projectA)
        #expect(scoped.map(\.name) == ["Deep Learning"])
        #expect(LibraryFilter(scope: .allProjects).apply(to: items, activeProjectID: projectA).count == 3)
    }

    @Test func tagsAreCaseInsensitivelyUnique() {
        var item = ResearchItem(name: "X")
        let added = item.addTag(" Methods ")
        let addedAgain = item.addTag("methods")
        let addedBlank = item.addTag("   ")
        #expect(added)
        #expect(!addedAgain)
        #expect(!addedBlank)
        #expect(item.tags == ["Methods"])
        item.removeTag("METHODS")
        #expect(item.tags.isEmpty)
        let all = LibraryFilter.allTags(in: [ResearchItem(name: "a", tags: ["b", "A"]),
                                             ResearchItem(name: "b", tags: ["a"])])
        #expect(all == ["A", "b"])
    }
}

// MARK: - BibTeX

@MainActor
struct BibTeXTests {
    @Test func parsesBracesQuotesNestingAndComments() {
        let source = """
        % A comment line with an @ sign that is not an entry: me@example.com
        @Article{ smith2020,
          title     = {The {GPU} Book: {Nested {deeply}} braces},
          author = "Smith, John and Jane {van der} Berg",
          year=2020,
          doi = {10.1000/xyz123},
          url = "https://example.org/a_b?x=1%20y"
        }

        @comment{ this whole thing is ignored @misc{fake, title={no}} }

        @inproceedings(doe21,
           title = "Quoted {"}inner{"} title"   ,
           author = {Doe, J.},
           % a comment between fields
           year = {2021}
        )
        """
        let result = BibTeX.parse(source)
        #expect(result.skipped == 0)
        #expect(result.entries.count == 2)

        let a = result.entries[0]
        #expect(a.type == "article")
        #expect(a.key == "smith2020")
        #expect(a.text("title") == "The GPU Book: Nested deeply braces")
        #expect(a.text("year") == "2020")
        #expect(a.verbatim("url") == "https://example.org/a_b?x=1%20y")
        #expect(BibTeX.authorNames(a.fields["author"]!) == ["John Smith", "Jane van der Berg"])

        let b = result.entries[1]
        #expect(b.type == "inproceedings")
        #expect(b.key == "doe21")
        #expect(b.text("title") == "Quoted \"inner\" title")
        #expect(b.text("year") == "2021")
    }

    @Test func messyWhitespaceConcatenationAndMacros() {
        let source = "@string{ jnl = \"Journal of Tests\" }\n" +
            "@misc{k1,title={Multi\n\t   line\n   title},journal = jnl # \" Vol 1\", month = jan , year = \"2019\"}"
        let result = BibTeX.parse(source)
        #expect(result.entries.count == 1)
        let e = result.entries[0]
        #expect(e.text("title") == "Multi line title")
        #expect(e.text("journal") == "Journal of Tests Vol 1")
        #expect(e.text("month") == "January")
    }

    @Test func skipsBrokenEntriesAndKeepsGoing() {
        let source = """
        @article{good1, title = {First}, year = 2001}
        @article{broken, title = {Never closed, year = 2002
        @article{good2, title = {Second}, year = 2003}
        @book{notitle, year = 2004}
        """
        let outcome = BibTeX.importItems(from: source, existing: [], projectID: nil)
        #expect(outcome.added.map(\.name) == ["First", "Second"])
        #expect(outcome.skipped == 2)
        #expect(outcome.summary == "Imported 2 references. Skipped 2 entries that could not be read.")
    }

    @Test func decodesCommonLaTeX() {
        #expect(BibTeX.cleanText(#"Schr{\"o}dinger \& G\'{e}rard's 50\% {\c{c}}a"#)
                == "Schrödinger & Gérard's 50% ça")
        #expect(BibTeX.cleanText(#"Pages 1--10 in \emph{Nature}"#) == "Pages 1\u{2013}10 in Nature")
        #expect(BibTeX.authorNames("{World Health Organization} and others")
                == ["World Health Organization", "et al."])
    }

    @Test func importMapsFieldsAndAssignsProject() throws {
        let project = UUID()
        let source = """
        @article{lovelace1843,
          title = {Notes on the Analytical Engine},
          author = {Lovelace, Ada and Babbage, Charles},
          year = {1843},
          doi = {https://doi.org/10.5555/ae},
          keywords = {history, computing}
        }
        """
        let outcome = BibTeX.importItems(from: source, existing: [], projectID: project)
        let item = try #require(outcome.added.first)
        #expect(item.name == "Notes on the Analytical Engine")
        #expect(item.authors == "Ada Lovelace, Charles Babbage")
        #expect(item.year == 1843)
        #expect(item.doi == "10.5555/ae")
        #expect(item.link == "https://doi.org/10.5555/ae")
        #expect(item.citationKey == "lovelace1843")
        #expect(item.entryType == "article")
        #expect(item.tags == ["history", "computing"])
        #expect(item.projectID == project)
        #expect(item.status == .toRead)
    }

    @Test func doesNotDuplicateSameTitleAndYear() {
        let existing = [ResearchItem(name: "Deep learning.", year: 2016)]
        let source = """
        @book{a, title = {Deep Learning}, year = 2016}
        @book{b, title = {{DEEP} learning}, year = 2016}
        @book{c, title = {Deep Learning}, year = 2017}
        @book{d, title = {Something else}}
        @book{e, title = {Something Else}}
        """
        let outcome = BibTeX.importItems(from: source, existing: existing, projectID: nil)
        #expect(outcome.added.map(\.name) == ["Deep Learning", "Something else"])
        #expect(outcome.added.first?.year == 2017)
        #expect(outcome.duplicates == 3)
        #expect(outcome.summary == "Imported 2 references. 3 were already in your library.")
    }

    @Test func emptyInputSaysSo() {
        let outcome = BibTeX.importItems(from: "just some text", existing: [], projectID: nil)
        #expect(outcome.added.isEmpty)
        #expect(outcome.summary == "No BibTeX entries found.")
    }

    @Test func exportRoundTrips() throws {
        let items = [
            ResearchItem(name: "R&D at 50% & more", link: "https://example.org/x_y",
                         tags: ["a", "b"], authors: "Ada Lovelace, Charles Babbage", year: 1843,
                         citationKey: "same", entryType: "article", doi: "10.1/z"),
            ResearchItem(name: "Second {unbalanced", authors: "José Núñez", year: 2020,
                         citationKey: "same"),
            ResearchItem(name: "The Third One"),
        ]
        let text = BibTeX.export(items)
        #expect(text.contains("@article{same,"))
        #expect(text.contains("@misc{samea,"))
        #expect(text.contains("@misc{third,"))
        #expect(text.contains("author = {Ada Lovelace and Charles Babbage}"))
        #expect(text.contains(#"title = {R\&D at 50\% \& more}"#))

        let back = BibTeX.importItems(from: text, existing: [], projectID: nil)
        #expect(back.skipped == 0)
        #expect(back.added.count == 3)
        let first = back.added[0]
        #expect(first.name == "R&D at 50% & more")
        #expect(first.authors == "Ada Lovelace, Charles Babbage")
        #expect(first.year == 1843)
        #expect(first.doi == "10.1/z")
        #expect(first.link == "https://example.org/x_y")
        #expect(first.tags == ["a", "b"])
        #expect(back.added[1].name == "Second unbalanced")
        #expect(back.added[1].authors == "José Núñez")
    }

    @Test func firstYear() {
        #expect(BibTeX.firstYear(in: "2019-05-01") == 2019)
        #expect(BibTeX.firstYear(in: "in press") == nil)
        #expect(BibTeX.firstYear(in: "12345") == nil)
    }
}

// MARK: - Submissions and meetings

@MainActor
struct SubmissionAndMeetingTests {
    @Test func statusFillsEmptyDatesOnly() {
        let today = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var s = Submission(title: "Paper")
        s.setStatus(.underReview, today: today)
        #expect(s.submittedAt == nil && s.decisionAt == nil)
        s.setStatus(.submitted, today: today)
        #expect(s.submittedAt == today)

        let earlier = Date(timeIntervalSinceReferenceDate: 700_000_000)
        s.submittedAt = earlier
        s.setStatus(.submitted, today: today)
        #expect(s.submittedAt == earlier)

        s.setStatus(.accepted, today: today)
        #expect(s.decisionAt == today)
        #expect(s.keyDate?.label == "Decision")
    }

    @Test func meetingsNewestFirst() {
        let old = Meeting(date: Date(timeIntervalSince1970: 0), title: "Old")
        let new = Meeting(date: Date(timeIntervalSince1970: 100), title: "New")
        #expect(Meeting.newestFirst([old, new]).map(\.title) == ["New", "Old"])
        #expect(Meeting(title: "  ").displayTitle == "Supervisor meeting")
    }

    @Test func addAsTaskLinksAndFollowsTask() {
        let stage = ProjectStage(title: "Write up", tasks: [])
        var project = Project(definition: ProjectDefinition(name: "P", stages: [stage]))
        var action = MeetingAction(title: "Send chapter 2")
        #expect(!action.isDone(in: project))

        let task = ProjectTask(title: action.title)
        let appended = project.appendMeetingTask(task, toStage: stage.id, done: false)
        let appendedToMissing = project.appendMeetingTask(ProjectTask(title: "x"), toStage: UUID(), done: false)
        #expect(appended)
        #expect(!appendedToMissing)
        action.taskID = task.id
        #expect(project.definition.stages[0].tasks.map(\.title) == ["Send chapter 2"])
        #expect(action.linkedStage(in: project)?.id == stage.id)

        project.setTask(task.id, done: true)
        #expect(action.isDone(in: project))

        // If the task is later deleted, the action's own tick applies again.
        project.definition.stages[0].tasks.removeAll()
        #expect(action.linkedStage(in: project) == nil)
        #expect(!action.isDone(in: project))
    }
}
