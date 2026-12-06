import Foundation

/// Reading and writing BibTeX for the Library. Pure functions only (no file
/// or network access) so the parser can be unit tested on its own.
///
/// The parser is deliberately forgiving: it accepts `{…}` and `"…"` values,
/// nested braces, `#` concatenation, `@string` macros, `%` comment lines,
/// entries delimited with parentheses, missing commas between fields and
/// messy whitespace. An entry it cannot make sense of is skipped and counted,
/// never allowed to take the rest of the file with it.
enum BibTeX {

    struct Entry: Equatable {
        /// Lowercased entry type, e.g. "article".
        var type: String
        var key: String
        /// Lowercased field name to raw value: outer delimiters removed,
        /// inner braces and LaTeX kept. Use `text(_:)` for display text.
        var fields: [String: String]

        /// Cleaned display text for a field, nil when missing or blank.
        func text(_ name: String) -> String? {
            guard let raw = fields[name] else { return nil }
            let cleaned = BibTeX.cleanText(raw)
            return cleaned.isEmpty ? nil : cleaned
        }

        /// A field that holds an identifier (url, doi): braces and escapes
        /// removed, but no LaTeX decoding, so `~` and `%` survive.
        func verbatim(_ name: String) -> String? {
            guard let raw = fields[name] else { return nil }
            let cleaned = BibTeX.cleanVerbatim(raw)
            return cleaned.isEmpty ? nil : cleaned
        }
    }

    struct ParseResult: Equatable {
        var entries: [Entry]
        /// Entries that started like BibTeX but could not be read.
        var skipped: Int
    }

    struct ImportOutcome: Equatable {
        var added: [ResearchItem]
        var duplicates: Int
        var skipped: Int

        /// One or two plain sentences for the person.
        var summary: String {
            if added.isEmpty && duplicates == 0 && skipped == 0 {
                return "No BibTeX entries found."
            }
            var parts: [String] = []
            parts.append(added.count == 1 ? "Imported 1 reference." : "Imported \(added.count) references.")
            if duplicates > 0 {
                parts.append(duplicates == 1
                             ? "1 was already in your library."
                             : "\(duplicates) were already in your library.")
            }
            if skipped > 0 {
                parts.append(skipped == 1
                             ? "Skipped 1 entry that could not be read."
                             : "Skipped \(skipped) entries that could not be read.")
            }
            return parts.joined(separator: " ")
        }
    }

    // MARK: - Import

    /// Parses `text` and turns each entry into a library item, leaving out any
    /// whose title and year match an existing item (or one earlier in the
    /// same import). New items are assigned to `projectID`.
    static func importItems(from text: String, existing: [ResearchItem],
                            projectID: UUID?, now: Date = Date()) -> ImportOutcome {
        let parsed = parse(text)
        var seen = Set(existing.map { duplicateKey(title: $0.name, year: $0.year) })
        var added: [ResearchItem] = []
        var duplicates = 0
        var skipped = parsed.skipped
        for entry in parsed.entries {
            guard let item = item(from: entry, projectID: projectID, now: now) else {
                skipped += 1
                continue
            }
            if seen.insert(duplicateKey(title: item.name, year: item.year)).inserted {
                added.append(item)
            } else {
                duplicates += 1
            }
        }
        return ImportOutcome(added: added, duplicates: duplicates, skipped: skipped)
    }

    /// A library item for an entry; nil when the entry has no title.
    static func item(from entry: Entry, projectID: UUID?, now: Date = Date()) -> ResearchItem? {
        guard let title = entry.text("title") else { return nil }
        let rawAuthors = entry.fields["author"] ?? entry.fields["editor"] ?? ""
        let authors = authorNames(rawAuthors).joined(separator: ", ")
        let year = firstYear(in: entry.text("year") ?? entry.text("date") ?? "")
        var doi = entry.verbatim("doi") ?? ""
        for prefix in ["https://doi.org/", "http://doi.org/", "https://dx.doi.org/",
                       "http://dx.doi.org/", "doi:"] where doi.lowercased().hasPrefix(prefix) {
            doi = String(doi.dropFirst(prefix.count))
        }
        let url = entry.verbatim("url") ?? ""
        let link = !url.isEmpty ? url : (doi.isEmpty ? "" : "https://doi.org/\(doi)")
        var item = ResearchItem(name: title, link: link, addedAt: now, authors: authors,
                                year: year, projectID: projectID,
                                citationKey: entry.key, entryType: entry.type, doi: doi)
        if let keywords = entry.text("keywords") {
            for tag in keywords.split(whereSeparator: { $0 == "," || $0 == ";" }) {
                item.addTag(String(tag))
            }
        }
        return item
    }

    /// Title and year in a form where case, punctuation and spacing don't matter.
    static func duplicateKey(title: String, year: Int?) -> String {
        let words = title.lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return words.joined(separator: " ") + "|" + (year.map(String.init) ?? "")
    }

    static func firstYear(in text: String) -> Int? {
        let chars = Array(text)
        var i = 0
        while i + 4 <= chars.count {
            let run = chars[i..<i + 4]
            let before = i > 0 ? chars[i - 1] : " "
            let after = i + 4 < chars.count ? chars[i + 4] : " "
            if run.allSatisfy(\.isASCIIDigit), !before.isASCIIDigit, !after.isASCIIDigit {
                return Int(String(run))
            }
            i += 1
        }
        return nil
    }

    /// "Lovelace, Ada and Charles Babbage" -> ["Ada Lovelace", "Charles Babbage"].
    /// Splits only on "and" outside braces, so "{Barnes and Noble}" stays whole.
    static func authorNames(_ raw: String) -> [String] {
        var names: [[String]] = [[]]
        for token in topLevelWords(raw) {
            if token.lowercased() == "and" {
                names.append([])
            } else {
                names[names.count - 1].append(token)
            }
        }
        return names.compactMap { words -> String? in
            let name = words.joined(separator: " ")
            let parts = splitTopLevel(name, on: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let ordered: String
            switch parts.count {
            case 2:  ordered = "\(parts[1]) \(parts[0])"                 // Last, First
            case 3:  ordered = "\(parts[2]) \(parts[0]) \(parts[1])"     // Last, Jr, First
            default: ordered = name
            }
            let cleaned = cleanText(ordered)
            if cleaned.isEmpty { return nil }
            return cleaned.lowercased() == "others" ? "et al." : cleaned
        }
    }

    /// Words separated by whitespace outside braces; braced groups stay inside one word.
    private static func topLevelWords(_ raw: String) -> [String] {
        var words: [String] = []
        var current = ""
        var depth = 0
        for ch in raw {
            if ch == "{" { depth += 1 } else if ch == "}" { depth = max(0, depth - 1) }
            if ch.isWhitespace && depth == 0 {
                if !current.isEmpty { words.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// Splits on `separator` outside braces.
    private static func splitTopLevel(_ raw: String, on separator: Character) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        for ch in raw {
            if ch == "{" { depth += 1 } else if ch == "}" { depth = max(0, depth - 1) }
            if ch == separator && depth == 0 {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        return parts
    }

    // MARK: - Export

    /// BibTeX for the given items, one entry each, with unique citation keys.
    static func export(_ items: [ResearchItem]) -> String {
        var usedKeys: Set<String> = []
        var entries: [String] = []
        for item in items {
            let base = sanitizedKey(item.citationKey).isEmpty ? generatedKey(for: item)
                                                              : sanitizedKey(item.citationKey)
            var key = base
            var suffix = 0
            while !usedKeys.insert(key.lowercased()).inserted {
                key = base + suffixLetters(suffix)
                suffix += 1
            }
            let type = sanitizedKey(item.entryType).lowercased()
            var fields: [(String, String)] = []
            let authorList = exportAuthors(item.authors)
            if !authorList.isEmpty { fields.append(("author", escape(authorList))) }
            fields.append(("title", escape(item.name)))
            if let year = item.year { fields.append(("year", String(year))) }
            let doi = item.doi.trimmingCharacters(in: .whitespaces)
            if !doi.isEmpty { fields.append(("doi", balanced(doi))) }
            let link = item.link.trimmingCharacters(in: .whitespaces)
            if !link.isEmpty && link != "https://doi.org/\(doi)" {
                fields.append(("url", balanced(link)))
            }
            if !item.tags.isEmpty {
                fields.append(("keywords", escape(item.tags.joined(separator: ", "))))
            }
            let body = fields.map { "  \($0.0) = {\($0.1)}" }.joined(separator: ",\n")
            entries.append("@\(type.isEmpty ? "misc" : type){\(key),\n\(body)\n}")
        }
        return entries.joined(separator: "\n\n") + (entries.isEmpty ? "" : "\n")
    }

    private static func exportAuthors(_ authors: String) -> String {
        let separators: Set<Character> = authors.contains(";") ? [";"] : [","]
        if authors.range(of: " and ", options: .caseInsensitive) != nil {
            return authors.trimmingCharacters(in: .whitespaces)
        }
        return authors.split(whereSeparator: { separators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { $0 == "et al." ? "others" : $0 }
            .joined(separator: " and ")
    }

    private static func generatedKey(for item: ResearchItem) -> String {
        let firstAuthor = item.authors
            .split(whereSeparator: { $0 == "," || $0 == ";" })
            .first.map(String.init) ?? ""
        let lastName = firstAuthor.split(separator: " ").last.map(String.init) ?? ""
        let skip: Set<String> = ["a", "an", "the", "on", "of", "in", "for", "and", "to"]
        let titleWord = item.name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .first { !skip.contains($0.lowercased()) } ?? ""
        let key = sanitizedKey(lastName.lowercased()
                               + (item.year.map(String.init) ?? "")
                               + titleWord.lowercased())
        return key.isEmpty ? "ref" : key
    }

    /// ASCII letters, digits and a few safe punctuation marks only.
    private static func sanitizedKey(_ raw: String) -> String {
        let folded = raw.folding(options: .diacriticInsensitive, locale: nil)
        return String(folded.filter { $0.isASCII && ($0.isLetter || $0.isNumber || "-_:.".contains($0)) })
    }

    private static func suffixLetters(_ n: Int) -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        return n < 26 ? String(letters[n]) : "\(letters[n % 26])\(n / 26)"
    }

    private static func escape(_ text: String) -> String {
        var out = ""
        for ch in text {
            if "&%#$_".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return balanced(out)
    }

    /// Braces would end the field early unless they pair up; drop them if not.
    private static func balanced(_ text: String) -> String {
        var depth = 0
        for ch in text {
            if ch == "{" { depth += 1 }
            if ch == "}" { depth -= 1; if depth < 0 { break } }
        }
        return depth == 0 ? text : text.filter { $0 != "{" && $0 != "}" }
    }

    // MARK: - Parsing

    static func parse(_ text: String) -> ParseResult {
        var s = Scanner(chars: Array(text))
        var macros = defaultMacros
        var entries: [Entry] = []
        var skipped = 0

        while let c = s.peek {
            if c == "%" { s.skipLine(); continue }
            guard c == "@" else { s.i += 1; continue }
            let at = s.i
            s.i += 1
            let type = s.readIdentifier().lowercased()
            s.skipWhitespace()
            guard !type.isEmpty, let open = s.peek, open == "{" || open == "(" else {
                // An "@" in loose text, such as an email address. Not an entry.
                s.i = at + 1
                continue
            }
            let close: Character = open == "{" ? "}" : ")"
            s.i += 1

            switch type {
            case "comment", "preamble":
                s.skipBalanced(close: close)
            case "string":
                s.skipWhitespaceAndComments()
                let name = s.readIdentifier().lowercased()
                s.skipWhitespaceAndComments()
                if !name.isEmpty, s.peek == "=" {
                    s.i += 1
                    if let value = s.readValue(close: close, macros: macros) {
                        macros[name] = value
                    }
                }
                s.skipBalanced(close: close)
            default:
                if let entry = s.readEntryBody(type: type, close: close, macros: macros) {
                    entries.append(entry)
                } else {
                    skipped += 1
                    s.i = s.nextEntryStart(after: at + 1)
                }
            }
        }
        return ParseResult(entries: entries, skipped: skipped)
    }

    private static let defaultMacros: [String: String] = [
        "jan": "January", "feb": "February", "mar": "March", "apr": "April",
        "may": "May", "jun": "June", "jul": "July", "aug": "August",
        "sep": "September", "oct": "October", "nov": "November", "dec": "December",
    ]

    private struct Scanner {
        let chars: [Character]
        var i = 0

        var peek: Character? { i < chars.count ? chars[i] : nil }

        mutating func skipLine() {
            while let c = peek, !c.isNewline { i += 1 }
        }

        mutating func skipWhitespace() {
            while let c = peek, c.isWhitespace { i += 1 }
        }

        /// Whitespace plus `%` comments, used between fields.
        mutating func skipWhitespaceAndComments() {
            while let c = peek {
                if c.isWhitespace { i += 1 }
                else if c == "%" { skipLine() }
                else { break }
            }
        }

        mutating func readIdentifier() -> String {
            var out = ""
            while let c = peek, c.isLetter || c.isNumber || "_-:.+/'!?*&".contains(c) {
                out.append(c)
                i += 1
            }
            return out
        }

        /// Moves past the closing delimiter of the current entry.
        mutating func skipBalanced(close: Character) {
            var depth = 0
            while let c = peek {
                i += 1
                if c == "{" { depth += 1 }
                else if c == "}" {
                    if depth == 0 { if close == "}" { return } } else { depth -= 1 }
                } else if c == close && depth == 0 { return }
            }
        }

        /// Next "@" at the start of a line, where a following entry would begin.
        func nextEntryStart(after index: Int) -> Int {
            var j = index
            while j < chars.count {
                if chars[j] == "@" {
                    var k = j - 1
                    while k >= 0, chars[k].isWhitespace, !chars[k].isNewline { k -= 1 }
                    if k < 0 || chars[k].isNewline { return j }
                }
                j += 1
            }
            return chars.count
        }

        mutating func readEntryBody(type: String, close: Character, macros: [String: String]) -> Entry? {
            skipWhitespaceAndComments()
            // Citation key: up to the first comma. No key at all is tolerated
            // ("@misc{title = ...}"), detected by reaching "=" first.
            let keyStart = i
            var key = ""
            while let c = peek, c != ",", c != close, c != "=" {
                key.append(c)
                i += 1
            }
            guard let stop = peek else { return nil }
            if stop == "=" {
                key = ""
                i = keyStart
            } else if stop == close {
                i += 1
                return Entry(type: type, key: key.trimmingCharacters(in: .whitespacesAndNewlines), fields: [:])
            } else {
                i += 1  // the comma
            }
            key = key.trimmingCharacters(in: .whitespacesAndNewlines)

            var fields: [String: String] = [:]
            while true {
                skipWhitespaceAndComments()
                while peek == "," { i += 1; skipWhitespaceAndComments() }
                guard let c = peek else { return nil }  // ran off the end
                if c == close {
                    i += 1
                    return Entry(type: type, key: key, fields: fields)
                }
                let name = readIdentifier().lowercased()
                guard !name.isEmpty else { return nil }
                skipWhitespaceAndComments()
                guard peek == "=" else { return nil }
                i += 1
                guard let value = readValue(close: close, macros: macros) else { return nil }
                if fields[name] == nil { fields[name] = value }
            }
        }

        /// One field value: braced, quoted or bare parts joined by "#".
        mutating func readValue(close: Character, macros: [String: String]) -> String? {
            var parts: [String] = []
            while true {
                skipWhitespaceAndComments()
                guard let c = peek else { return nil }
                if c == "{" {
                    guard let part = readBraced() else { return nil }
                    parts.append(part)
                } else if c == "\"" {
                    guard let part = readQuoted() else { return nil }
                    parts.append(part)
                } else {
                    var word = ""
                    while let d = peek, !d.isWhitespace, d != ",", d != "#", d != close, d != "}", d != "{", d != "\"" {
                        word.append(d)
                        i += 1
                    }
                    guard !word.isEmpty else { return nil }
                    parts.append(macros[word.lowercased()] ?? word)
                }
                skipWhitespaceAndComments()
                if peek == "#" { i += 1 } else { break }
            }
            return parts.joined()
        }

        private mutating func readBraced() -> String? {
            i += 1
            var depth = 1
            var out = ""
            while let c = peek {
                i += 1
                if c == "{" { depth += 1 }
                else if c == "}" {
                    depth -= 1
                    if depth == 0 { return out }
                }
                out.append(c)
            }
            return nil
        }

        private mutating func readQuoted() -> String? {
            i += 1
            var depth = 0
            var out = ""
            while let c = peek {
                i += 1
                if c == "{" { depth += 1 }
                else if c == "}" { depth = max(0, depth - 1) }
                else if c == "\"" && depth == 0 { return out }
                out.append(c)
            }
            return nil
        }
    }

    // MARK: - Text cleanup

    /// Display text from a raw BibTeX value: common LaTeX accents and escapes
    /// decoded, formatting commands and braces dropped, whitespace collapsed.
    static func cleanText(_ raw: String) -> String {
        var text = decodeLaTeX(raw)
        text = text.replacingOccurrences(of: "---", with: "\u{2013}")
                   .replacingOccurrences(of: "--", with: "\u{2013}")
        text.removeAll { $0 == "{" || $0 == "}" }
        return collapseWhitespace(text)
    }

    static func cleanVerbatim(_ raw: String) -> String {
        var out = ""
        var chars = Array(raw)[...]
        while let c = chars.popFirst() {
            if c == "\\", let next = chars.first, !next.isLetter {
                out.append(next)
                chars = chars.dropFirst()
            } else if c != "{" && c != "}" && !c.isWhitespace {
                out.append(c)
            }
        }
        return out
    }

    private static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static let symbolAccents: [Character: UInt32] = [
        "'": 0x301, "`": 0x300, "^": 0x302, "\"": 0x308, "~": 0x303, "=": 0x304, ".": 0x307,
    ]
    private static let letterAccents: [String: UInt32] = [
        "c": 0x327, "v": 0x30C, "u": 0x306, "H": 0x30B, "k": 0x328, "r": 0x30A, "d": 0x323, "b": 0x331,
    ]
    private static let letterSymbols: [String: String] = [
        "ss": "ß", "o": "ø", "O": "Ø", "aa": "å", "AA": "Å", "ae": "æ", "AE": "Æ",
        "oe": "œ", "OE": "Œ", "l": "ł", "L": "Ł", "i": "i", "j": "j",
    ]

    private static func decodeLaTeX(_ raw: String) -> String {
        let c = Array(raw)
        var out = ""
        var i = 0

        /// Reads an accent's argument at `j`: "{x}", "x" or "\i".
        func argument(at start: Int) -> (String, Int) {
            var j = start
            while j < c.count, c[j] == " " { j += 1 }
            guard j < c.count else { return ("", j) }
            if c[j] == "{" {
                var k = j + 1
                var inner = ""
                while k < c.count, c[k] != "}" { inner.append(c[k]); k += 1 }
                return (decodeLaTeX(inner), min(k + 1, c.count))
            }
            if c[j] == "\\", j + 1 < c.count, c[j + 1] == "i" || c[j + 1] == "j" {
                return (String(c[j + 1]), j + 2)
            }
            return (String(c[j]), j + 1)
        }

        func accented(_ base: String, _ mark: UInt32) -> String {
            guard let first = base.first, let scalar = Unicode.Scalar(mark) else { return base }
            return (String(first) + String(Character(scalar)) + base.dropFirst())
                .precomposedStringWithCanonicalMapping
        }

        while i < c.count {
            let ch = c[i]
            if ch == "\\", i + 1 < c.count {
                let next = c[i + 1]
                if let mark = symbolAccents[next] {
                    let (base, end) = argument(at: i + 2)
                    out += accented(base, mark)
                    i = end
                    continue
                }
                if next.isLetter {
                    var j = i + 1
                    var name = ""
                    while j < c.count, c[j].isLetter { name.append(c[j]); j += 1 }
                    if let mark = letterAccents[name] {
                        let (base, end) = argument(at: j)
                        out += accented(base, mark)
                        i = end
                    } else if let symbol = letterSymbols[name] {
                        out += symbol
                        // TeX swallows the space after a control word.
                        i = (j < c.count && c[j] == " ") ? j + 1 : j
                    } else {
                        // \emph, \textit and friends: drop the command, keep its argument.
                        i = (j < c.count && c[j] == " ") ? j + 1 : j
                    }
                    continue
                }
                if next == "\\" {
                    out.append(" ")  // a forced line break
                } else {
                    out.append(next)  // \& \% \_ \$ \#
                }
                i += 2
                continue
            }
            if ch == "~" { out.append(" ") } else { out.append(ch) }
            i += 1
        }
        return out
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
