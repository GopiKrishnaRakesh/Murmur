import Foundation

// MARK: - Models

/// A "say X → type Y" rule, applied after filler removal.
struct TextReplacement: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    /// What the user says (matched case-insensitively, as whole words).
    var spoken: String
    /// What gets typed instead. May be empty to delete the phrase.
    var written: String
    var isEnabled: Bool = true

    /// `written` with the escapes users can type in a text field turned into
    /// real characters: `\n` → line break, `\t` → tab.
    var resolvedWritten: String {
        written.replacingOccurrences(of: "\\n", with: "\n")
               .replacingOccurrences(of: "\\t", with: "\t")
    }
}

/// Formatting style applied per target app.
enum WritingStyle: String, Codable, CaseIterable, Identifiable {
    case standard   // leave the cleaned text as is
    case casual     // chat apps: no trailing period, lowercase first letter
    case formal     // email: sentence-case, terminal punctuation, capital "I"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .standard: return "Standard"
        case .casual: return "Casual"
        case .formal: return "Formal"
        }
    }
    var detail: String {
        switch self {
        case .standard: return "Uses your global punctuation and capitalization settings."
        case .casual: return "No trailing period, lighter capitalization."
        case .formal: return "Full sentences, capitalized, always punctuated."
        }
    }
}

/// Maps an app (by bundle identifier) to a writing style.
struct AppStyleRule: Identifiable, Codable, Equatable, Hashable {
    var id = UUID()
    var bundleID: String
    var appName: String
    var style: WritingStyle

    /// Sensible defaults: chat apps casual, mail apps formal.
    static let defaults: [AppStyleRule] = [
        AppStyleRule(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", style: .casual),
        AppStyleRule(bundleID: "com.apple.MobileSMS", appName: "Messages", style: .casual),
        AppStyleRule(bundleID: "com.hnc.Discord", appName: "Discord", style: .casual),
        AppStyleRule(bundleID: "net.whatsapp.WhatsApp", appName: "WhatsApp", style: .casual),
        AppStyleRule(bundleID: "ru.keepcoder.Telegram", appName: "Telegram", style: .casual),
        AppStyleRule(bundleID: "com.apple.mail", appName: "Mail", style: .formal),
        AppStyleRule(bundleID: "com.microsoft.Outlook", appName: "Outlook", style: .formal)
    ]

    /// The style for `bundleID`, or `.standard` when no rule matches.
    static func style(for bundleID: String?, in rules: [AppStyleRule]) -> WritingStyle {
        guard let bundleID, !bundleID.isEmpty else { return .standard }
        return rules.first { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }?.style ?? .standard
    }
}

// MARK: - Processing

/// Pure, on-device post-processing that runs after `FillerFilter`:
/// 1. "say X → type Y" replacements
/// 2. custom-vocabulary casing ("kubernetes" → "Kubernetes")
/// 3. per-app writing style
///
/// Has no dependencies on AppKit or global state, so it is fully unit-tested.
struct TextPostProcessor {
    var replacements: [TextReplacement] = []
    var vocabulary: [String] = []
    var style: WritingStyle = .standard

    /// `final` is false for live partial passes: those never get terminal
    /// punctuation, so style rules that add or remove a trailing period only
    /// run on the final pass (keeps live typing stable).
    func process(_ text: String, final: Bool) -> String {
        guard !text.isEmpty else { return text }
        var t = Self.applyReplacements(text, replacements)
        t = Self.applyVocabularyCasing(t, vocabulary)
        t = Self.applyStyle(t, style, final: final, vocabulary: vocabulary)
        return t
    }

    // MARK: Replacements

    /// Replace each enabled spoken phrase with its written form. Matching is
    /// case-insensitive, whole-word, and tolerant of extra whitespace between
    /// words. Longer phrases are applied first so "new line please" wins over
    /// "new line". Punctuation the recognizer attached after the phrase is kept.
    static func applyReplacements(_ text: String, _ rules: [TextReplacement]) -> String {
        let active = rules
            .filter { $0.isEnabled && !$0.spoken.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.spoken.count > $1.spoken.count }
        guard !active.isEmpty else { return text }

        var result = text
        for rule in active {
            let written = rule.resolvedWritten
            // A deletion or a pure line break also swallows the comma/period
            // the recognizer put right after the spoken phrase.
            let swallow = written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard let re = phraseRegex(rule.spoken, swallowTrailingPunctuation: swallow) else { continue }
            let template = NSRegularExpression.escapedTemplate(for: written)
            let range = NSRange(result.startIndex..., in: result)
            result = re.stringByReplacingMatches(in: result, range: range, withTemplate: template)
        }
        return tidy(result)
    }

    // MARK: Vocabulary

    /// Force each custom word's casing wherever it appears as a whole word,
    /// e.g. "rakesh" → "Rakesh", "iphone" → "iPhone".
    static func applyVocabularyCasing(_ text: String, _ words: [String]) -> String {
        let cleaned = normalizedVocabulary(words)
        guard !cleaned.isEmpty else { return text }
        var result = text
        for word in cleaned.sorted(by: { $0.count > $1.count }) {
            guard let re = phraseRegex(word) else { continue }
            let template = NSRegularExpression.escapedTemplate(for: word)
            let range = NSRange(result.startIndex..., in: result)
            result = re.stringByReplacingMatches(in: result, range: range, withTemplate: template)
        }
        return result
    }

    /// Trimmed, de-duplicated (case-insensitively), non-empty words in order.
    static func normalizedVocabulary(_ words: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for w in words {
            let t = w.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, seen.insert(t.lowercased()).inserted else { continue }
            out.append(t)
        }
        return out
    }

    /// The text given to Whisper as its conditioning prompt. Whisper copies
    /// the spelling of words it sees in the prompt, so a plain comma-separated
    /// list of names and jargon works well. Capped so it never crowds the
    /// decoder's context window.
    static func whisperPrompt(for words: [String], maxCharacters: Int = 600) -> String? {
        let list = normalizedVocabulary(words)
        guard !list.isEmpty else { return nil }
        var out = ""
        for w in list {
            let next = out.isEmpty ? w : out + ", " + w
            if next.count > maxCharacters { break }
            out = next
        }
        return out.isEmpty ? nil : " " + out + "."
    }

    // MARK: Style

    static func applyStyle(_ text: String, _ style: WritingStyle, final: Bool, vocabulary: [String] = []) -> String {
        switch style {
        case .standard:
            return text
        case .casual:
            var t = lowercaseFirstWord(text, vocabulary: vocabulary)
            if final { t = stripTrailingPeriod(t) }
            return t
        case .formal:
            var t = capitalizeSentences(text)
            t = t.replacingOccurrences(of: "\\bi\\b", with: "I", options: .regularExpression)
            if final, !endsWithShortClosingLine(t) { t = ensureTerminalPunctuation(t) }
            return t
        }
    }

    /// True for multi-line text whose last line is a short sign-off such as
    /// "Best regards," or a name. Those keep their own punctuation.
    static func endsWithShortClosingLine(_ text: String) -> Bool {
        guard let nl = text.lastIndex(of: "\n") else { return false }
        let lastLine = text[text.index(after: nl)...]
        let words = lastLine.split(whereSeparator: { $0.isWhitespace })
        return !words.isEmpty && words.count <= 3
    }

    /// Lowercase the first word unless it should keep its capitals: "I",
    /// "I'm", acronyms ("API"), mixed-case words ("iPhone"), or a custom
    /// vocabulary word (names).
    static func lowercaseFirstWord(_ text: String, vocabulary: [String]) -> String {
        guard let firstLetterIdx = text.firstIndex(where: { $0.isLetter }) else { return text }
        let wordEnd = text[firstLetterIdx...].firstIndex(where: { !($0.isLetter || $0 == "'" || $0 == "’") }) ?? text.endIndex
        let word = String(text[firstLetterIdx..<wordEnd])
        let bare = word.split(whereSeparator: { $0 == "'" || $0 == "’" }).first.map(String.init) ?? word

        if bare == "I" { return text }
        let vocab = Set(normalizedVocabulary(vocabulary).map { $0.lowercased() })
        if vocab.contains(word.lowercased()) || vocab.contains(bare.lowercased()) { return text }
        // Acronym or mixed case after the first letter → keep.
        if word.dropFirst().contains(where: { $0.isUppercase }) { return text }

        return text.replacingCharacters(in: firstLetterIdx...firstLetterIdx,
                                        with: String(text[firstLetterIdx]).lowercased())
    }

    /// Remove a single trailing period (keeps "?" and "!", and ellipses).
    static func stripTrailingPeriod(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix("."), !trimmed.hasSuffix("..") else { return trimmed }
        return String(trimmed.dropLast())
    }

    static func capitalizeSentences(_ text: String) -> String {
        var chars = Array(text)
        var capNext = true
        for i in chars.indices {
            let c = chars[i]
            if capNext, c.isLetter {
                chars[i] = Character(String(c).uppercased())
                capNext = false
            } else if ".!?".contains(c) {
                capNext = true
            }
        }
        return String(chars)
    }

    static func ensureTerminalPunctuation(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last else { return trimmed }
        if ".!?".contains(last) { return trimmed }
        if ",;:".contains(last) { return String(trimmed.dropLast()) + "." }
        return trimmed + "."
    }

    // MARK: Helpers

    /// Whole-word, case-insensitive, whitespace-tolerant regex for a phrase.
    private static func phraseRegex(_ phrase: String, swallowTrailingPunctuation: Bool = false) -> NSRegularExpression? {
        let words = phrase.split(whereSeparator: { $0.isWhitespace }).map { NSRegularExpression.escapedPattern(for: String($0)) }
        guard !words.isEmpty else { return nil }
        let body = words.joined(separator: "\\s+")
        let tail = swallowTrailingPunctuation ? "[,.;:]?" : ""
        let pattern = "(?<![\\p{L}\\p{N}_])\(body)(?![\\p{L}\\p{N}_])\(tail)"
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    private static func tidy(_ text: String) -> String {
        var t = text.replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: " +([,.!?;:])", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "([,.!?;:])[,;:]+", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "^[,;:] *", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " "))
    }
}
