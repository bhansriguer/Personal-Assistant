//
//  DuckDuckGoSearchProvider.swift
//  Personal Assistant
//
//  Scrapes DuckDuckGo HTML search (no API key). Use static HTML version.
//

import Foundation

final class DuckDuckGoSearchProvider: SearchProvider {
    private let session: URLSession
    private let baseURL = "https://html.duckduckgo.com/html/"

    init(session: URLSession = .shared) {
        self.session = session
    }

    func search(query: String, maxResults: Int = 8) async throws -> [SearchResult] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: baseURL + "?q=\(encoded)") else {
            return []
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Mozilla/5.0 (compatible; PersonalAssistant/1.0)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "q=\(encoded)".data(using: .utf8)

        let (data, _) = try await session.data(for: request)
        guard let html = String(data: data, encoding: .utf8) else { return [] }
        return parseResults(html: html, maxResults: maxResults)
    }

    private func parseResults(html: String, maxResults: Int) -> [SearchResult] {
        var results: [SearchResult] = []
        var remaining = html
        while results.count < maxResults {
            // DuckDuckGo HTML: look for result block with class "result" or "results_links"
            guard let blockStart = remaining.range(of: "class=\"result\"") ?? remaining.range(of: "class=\"results_links\"") else { break }
            let from = blockStart.upperBound
            guard let blockEnd = remaining[from...].range(of: "</div>") else { break }
            let block = String(remaining[from..<blockEnd.lowerBound])
            remaining = String(remaining[blockEnd.upperBound...])

            if let result = parseBlock(block) {
                results.append(result)
            }
        }
        return results
    }

    private func parseBlock(_ block: String) -> SearchResult? {
        // Title: often in <a class="result__a" or similar, or first <a href="http
        let title = extractTitle(from: block)
        let snippet = extractSnippet(from: block)
        let url = extractURL(from: block)
        guard !snippet.isEmpty else { return nil }
        return SearchResult(
            title: title ?? "Result",
            snippet: snippet,
            url: url ?? ""
        )
    }

    private func extractTitle(from block: String) -> String? {
        if let a = block.range(of: "class=\"result__a\"") ?? block.range(of: "result__a\""),
           let after = block[a.upperBound...].range(of: ">"),
           let end = block[after.upperBound...].range(of: "</a>") {
            let raw = String(block[after.upperBound..<end.lowerBound])
            return raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let href = block.range(of: "href=\"http"),
           let after = block[href.upperBound...].range(of: "\""),
           let tagEnd = block[..<href.lowerBound].range(of: ">", options: .backwards),
           let contentEnd = block[href.upperBound...].range(of: "</a>") {
            let content = String(block[tagEnd.upperBound..<href.lowerBound])
            let t = content.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }
        return nil
    }

    private func extractSnippet(from block: String) -> String {
        if let snip = block.range(of: "class=\"result__snippet\""),
           let after = block[snip.upperBound...].range(of: ">"),
           let end = block[after.upperBound...].range(of: "</div>") {
            let raw = String(block[after.upperBound..<end.lowerBound])
            return raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let snippet = block.range(of: "snippet\""),
           let after = block[snippet.upperBound...].range(of: ">"),
           let end = block[after.upperBound...].range(of: "</") {
            let raw = String(block[after.upperBound..<end.lowerBound])
            return raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    private func extractURL(from block: String) -> String? {
        if let u = block.range(of: "class=\"result__url\""),
           let after = block[u.upperBound...].range(of: ">"),
           let end = block[after.upperBound...].range(of: "<") {
            return String(block[after.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let href = block.range(of: "href=\"https://"),
           let end = block[href.upperBound...].range(of: "\"") {
            return String(block[href.upperBound..<end.lowerBound])
        }
        return nil
    }
}
