import Foundation

/// Cleans a raw speech transcript: removes filler words, hesitations, stutters,
/// repeated words, and tidies spacing/capitalization/punctuation.
///
/// The recognizer already drops silent pauses, but people *say* their pauses
/// ("um", "uh", "like", "you know") — those are what we strip here.
struct FillerFilter {

    let level: CleanupLevel
    let autoCapitalize: Bool
    let autoPunctuate: Bool

    // Pure hesitation sounds — safe to remove at every non-off level.
    private static let hesitations: Set<String> = [
        "um", "umm", "ummm", "uh", "uhh", "uhm", "er", "err", "erm",
        "ah", "ahh", "eh", "hmm", "mm", "mmm", "uhh-huh"
    ]

    // Discourse fillers — only removed at .aggressive, and only when they act
    // as filler (leading/trailing or doubled), never mid-sentence content.
    private static let discourseFillers: Set<String> = [
        "basically", "literally", "actually", "honestly", "seriously",
        "kinda", "sorta", "essentially", "obviously"
    ]

    // Multi-word filler phrases handled by regex at .aggressive.
    private static let fillerPhrases: [String] = [
        "you know", "i mean", "sort of", "kind of", "you see",
        "or something", "and stuff", "or whatever"
    ]

    func clean(_ raw: String) -> String {
        guard level != .off else { return raw }

        var text = raw

        if level == .aggressive {
            text = removeFillerPhrases(from: text)
        }

        // Tokenize, keeping trailing punctuation attached to words.
        var tokens = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)

        tokens = removeHesitations(tokens)

        if level.rawValue >= CleanupLevel.standard.rawValue {
            tokens = collapseStutters(tokens)
            tokens = collapseImmediateRepeats(tokens)
        }

        if level == .aggressive {
            tokens = removeDiscourseFillers(tokens)
        }

        var result = tokens.joined(separator: " ")
        result = tidyWhitespaceAndPunctuation(result)

        if autoCapitalize {
            result = capitalizeSentences(result)
        }
        if autoPunctuate {
            result = ensureTerminalPunctuation(result)
        }
        return result
    }

    // MARK: - Word-level passes

    private func normalized(_ token: String) -> String {
        token.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:—–-\"'`()"))
    }

    private func removeHesitations(_ tokens: [String]) -> [String] {
        tokens.filter { !Self.hesitations.contains(normalized($0)) }
    }

    /// "th-th-that", "I-I-I" → keep the final full word.
    private func collapseStutters(_ tokens: [String]) -> [String] {
        tokens.map { token -> String in
            guard token.contains("-") else { return token }
            let parts = token.split(separator: "-").map(String.init)
            guard parts.count >= 2 else { return token }
            // Stutter pattern: short fragments repeating the start of the last part.
            let last = parts.last!
            let leading = parts.dropLast()
            let looksLikeStutter = leading.allSatisfy { frag in
                frag.count <= 3 && last.lowercased().hasPrefix(frag.lowercased())
            }
            return looksLikeStutter ? last : token
        }
    }

    /// "the the cat" → "the cat"; "I I think" → "I think".
    private func collapseImmediateRepeats(_ tokens: [String]) -> [String] {
        var out: [String] = []
        for token in tokens {
            if let prev = out.last, normalized(prev) == normalized(token), !normalized(token).isEmpty {
                continue
            }
            out.append(token)
        }
        return out
    }

    private func removeDiscourseFillers(_ tokens: [String]) -> [String] {
        var out: [String] = []
        for (i, token) in tokens.enumerated() {
            let n = normalized(token)
            if Self.discourseFillers.contains(n) {
                // Drop only when it isn't the sole/first meaningful content.
                let isEdge = i == 0 || i == tokens.count - 1
                if isEdge || out.isEmpty { continue }
                continue
            }
            out.append(token)
        }
        return out
    }

    // MARK: - Phrase-level pass

    private func removeFillerPhrases(from text: String) -> String {
        var result = text
        for phrase in Self.fillerPhrases {
            let pattern = "(?i)(^|[\\s,])\(NSRegularExpression.escapedPattern(for: phrase))([\\s,]|$)"
            if let re = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(result.startIndex..., in: result)
                result = re.stringByReplacingMatches(in: result, range: range, withTemplate: " ")
            }
        }
        return result
    }

    // MARK: - Cosmetic passes

    private func tidyWhitespaceAndPunctuation(_ text: String) -> String {
        var t = text
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+([,.!?;:])", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "([,.!?;:]){2,}", with: "$1", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func capitalizeSentences(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var chars = Array(text)
        var capitalizeNext = true
        for i in chars.indices {
            let c = chars[i]
            if capitalizeNext, c.isLetter {
                chars[i] = Character(String(c).uppercased())
                capitalizeNext = false
            } else if ".!?".contains(c) {
                capitalizeNext = true
            }
        }
        var result = String(chars)
        // Always capitalize a standalone "i".
        result = result.replacingOccurrences(of: "\\bi\\b", with: "I", options: .regularExpression)
        return result
    }

    private func ensureTerminalPunctuation(_ text: String) -> String {
        guard let last = text.last else { return text }
        if ".!?".contains(last) { return text }
        return text + "."
    }
}
