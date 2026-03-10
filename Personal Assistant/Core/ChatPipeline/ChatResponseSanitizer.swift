//
//  ChatResponseSanitizer.swift
//  Personal Assistant
//
//  Removes prompt scaffolding echoes from model output.
//

import Foundation

enum ChatResponseSanitizer {
    static func sanitize(_ text: String) -> String {
        var output = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if output.lowercased().hasPrefix("assistant:") {
            output = String(output.dropFirst("assistant:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let turnMarkers = ["\nUser:", "\nUSER:", "\nHuman:", "\nHUMAN:", "\nSystem:", "\nSYSTEM:"]
        if let cut = turnMarkers.compactMap({ output.range(of: $0) }).map(\.lowerBound).min() {
            output = String(output[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let lines = output.components(separatedBy: .newlines)
        let filtered = lines.filter { line in
            let lower = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.hasPrefix("snippet ") { return false }
            if lower.hasPrefix("memory ") { return false }
            if lower.hasPrefix("chat history:") { return false }
            if lower.hasPrefix("retrieved memories:") { return false }
            if lower.hasPrefix("current question:") { return false }
            if lower.hasPrefix("assistant:") { return false }
            if lower == "---" { return false }
            return true
        }
        return filtered.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
