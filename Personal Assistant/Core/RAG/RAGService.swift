//
//  RAGService.swift
//  Personal Assistant
//
//  When online and enabled: search the web, build context string, inject into prompt.
//  Optional: embed snippets and use vector similarity (later).
//

import Foundation

/// Builds "Relevant web context" from a user message by searching and returning snippet text.
final class RAGService: Sendable {
    private let searchProvider: SearchProvider
    private let maxSnippets: Int

    init(searchProvider: SearchProvider = DuckDuckGoSearchProvider(), maxSnippets: Int = 6) {
        self.searchProvider = searchProvider
        self.maxSnippets = maxSnippets
    }

    /// Derive a short search query from the user message and return context string for the prompt.
    func retrieveContext(for userMessage: String) async -> String? {
        let query = deriveQuery(from: userMessage)
        guard !query.isEmpty else { return nil }
        do {
            let results = try await searchProvider.search(query: query, maxResults: maxSnippets)
            return formatContext(results: results)
        } catch {
            return nil
        }
    }

    private func deriveQuery(from message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSearchWorthy(trimmed) else { return "" }
        if trimmed.count > 80 {
            return String(trimmed.prefix(80))
        }
        return trimmed
    }

    private func isSearchWorthy(_ text: String) -> Bool {
        let lower = text.lowercased()
        let greetings: Set<String> = [
            "hi", "hey", "hello", "yo", "sup", "good morning", "good afternoon", "good evening"
        ]
        if greetings.contains(lower) { return false }

        let tokens = lower
            .split { $0.isWhitespace || $0.isNewline || $0.isPunctuation }
            .map(String.init)
        // Very short chit-chat should not trigger web retrieval.
        if tokens.count <= 2 && !text.contains("?") { return false }
        if text.count < 8 && !text.contains("?") { return false }
        return true
    }

    private func formatContext(results: [SearchResult]) -> String {
        guard !results.isEmpty else { return "" }
        return results.enumerated().map { i, r in
            "[\(i + 1)] \(r.title): \(r.snippet)"
        }.joined(separator: "\n\n")
    }
}
