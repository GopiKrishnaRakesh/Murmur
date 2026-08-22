import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// On-device summarization + titling using Apple's Foundation Models (macOS 26+).
/// Degrades gracefully (returns nil / a heuristic) when unavailable.
enum SummaryService {

    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static func summarize(_ text: String) async -> String? {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), isAvailable {
            let session = LanguageModelSession(instructions:
                "You summarize transcripts of meetings and conversations. Be concise and factual.")
            let prompt = """
            Summarize the transcript below. Respond with:
            1) A 2–3 sentence summary.
            2) A short bulleted list of key points.
            3) An "Action items" list if any are implied (otherwise omit).

            Transcript:
            \(text)
            """
            if let response = try? await session.respond(to: prompt) {
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        #endif
        return nil
    }

    /// AI title if available, otherwise a heuristic from the first words.
    static func title(for text: String) async -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), isAvailable {
            let session = LanguageModelSession(instructions:
                "You write short, specific titles of 3 to 6 words. No quotes, no trailing punctuation.")
            let prompt = "Give a short title for this transcript:\n\n\(String(text.prefix(1200)))"
            if let response = try? await session.respond(to: prompt) {
                let t = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "\"", with: "")
                if !t.isEmpty { return String(t.prefix(60)) }
            }
        }
        #endif
        return heuristicTitle(for: text)
    }

    static func heuristicTitle(for text: String) -> String {
        let words = text.split(whereSeparator: { $0 == " " || $0 == "\n" }).prefix(6)
        let t = words.joined(separator: " ")
        return t.isEmpty ? "Untitled" : String(t.prefix(60))
    }
}
