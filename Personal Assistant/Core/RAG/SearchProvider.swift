//
//  SearchProvider.swift
//  Personal Assistant
//
//  Protocol for web search (no API key). Implementations scrape search result pages.
//

import Foundation

/// A single search result: title, snippet, URL.
struct SearchResult: Sendable {
    let title: String
    let snippet: String
    let url: String
}

/// Provides search results by scraping a search page (e.g. DuckDuckGo HTML).
protocol SearchProvider: Sendable {
    func search(query: String, maxResults: Int) async throws -> [SearchResult]
}
