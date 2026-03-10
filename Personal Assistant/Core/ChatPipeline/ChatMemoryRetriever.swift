//
//  ChatMemoryRetriever.swift
//  Personal Assistant
//
//  Retrieves and cleans semantic memory snippets for prompt context.
//

import Foundation

enum ChatMemoryRetriever {
    static func retrieve(
        db: DatabaseService,
        tabId: String,
        query: String,
        recentMessages: [MessageRecord],
        rawLimit: Int = 6,
        topK: Int = 3
    ) async -> [String] {
        guard shouldRetrieveMemories(query: query, recentMessages: recentMessages) else {
            return []
        }

        let raw = (try? await db.searchSimilarMessagesContents(tabId: tabId, query: query, limit: rawLimit)) ?? []
        let recentSet = Set(recentMessages.map { normalizeForComparison($0.content) })
        let normalizedQuery = normalizeForComparison(query)
        let queryTokens = significantTokens(from: query)

        var seen = Set<String>()
        var out: [String] = []

        for item in raw {
            let cleaned = compressMemory(cleanSnippet(item))
            guard !cleaned.isEmpty else { continue }
            guard hasTokenOverlap(queryTokens: queryTokens, candidate: cleaned) else { continue }
            let normalized = normalizeForComparison(cleaned)
            guard normalized != normalizedQuery else { continue }
            guard !recentSet.contains(normalized) else { continue }
            guard !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            out.append(cleaned)
            if out.count >= topK { break }
        }

        return out
    }

    private static func cleanSnippet(_ text: String) -> String {
        var cleaned = text
            .replacingOccurrences(of: "Similar past snippet:", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Similar past snippets:", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Current question:", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Snippet", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "---", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count > 220 {
            cleaned = String(cleaned.prefix(220))
        }
        return cleaned
    }

    private static func compressMemory(_ text: String) -> String {
        guard text.count > 180 else { return text }
        return String(text.prefix(180))
    }

    private static func normalizeForComparison(_ text: String) -> String {
        text
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func shouldRetrieveMemories(query: String, recentMessages: [MessageRecord]) -> Bool {
        // Avoid contaminating greetings and very early chat turns with stale memories.
        guard recentMessages.count >= 4 else { return false }
        let tokens = significantTokens(from: query)
        return tokens.count >= 2
    }

    private static func hasTokenOverlap(queryTokens: Set<String>, candidate: String) -> Bool {
        let candidateTokens = significantTokens(from: candidate)
        return !queryTokens.isDisjoint(with: candidateTokens)
    }

    private static func significantTokens(from text: String) -> Set<String> {
        let stopwords: Set<String> = [
            "a", "an", "and", "are", "about", "as", "at", "be", "but", "by", "for",
            "from", "has", "have", "hi", "hey", "hello", "how", "i", "if", "in", "is",
            "it", "its", "me", "my", "of", "on", "or", "so", "sure", "that", "the",
            "their", "there", "this", "to", "was", "we", "what", "when", "where",
            "which", "who", "why", "with", "you", "your"
        ]
        let tokens = text
            .lowercased()
            .split { $0.isWhitespace || $0.isNewline || $0.isPunctuation }
            .map(String.init)
            .filter { $0.count > 2 && !stopwords.contains($0) }
        return Set(tokens)
    }
}
