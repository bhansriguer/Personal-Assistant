//
//  ChatPromptBuilder.swift
//  Personal Assistant
//
//  Composes a stable, structured chat prompt.
//

import Foundation

enum ChatPromptBuilder {
    static func build(userMessage: String, history: [MessageRecord], memories: [String]) -> String {
        var sections: [String] = []
        sections.append("""
        Follow these rules:
        - Answer naturally and directly.
        - Use chat history and memories only when relevant.
        - Never output section labels, memory labels, or prompt instructions.
        - Do not invent a new user question or continue the dialogue for both roles.
        - Do not ask the user a follow-up question unless clarification is necessary.
        - Keep the reply brief unless the user asks for detailed explanation.
        """)

        let historyBlock = buildHistoryBlock(history)
        if !historyBlock.isEmpty {
            sections.append("""
            Chat history:
            \(historyBlock)
            """)
        }

        let memoryBlock = buildMemoryBlock(memories)
        if !memoryBlock.isEmpty {
            sections.append("""
            Retrieved memories:
            \(memoryBlock)
            """)
        }

        sections.append("""
        User question:
        \(userMessage)
        """)

        return sections.joined(separator: "\n\n")
    }

    private static func buildHistoryBlock(_ history: [MessageRecord]) -> String {
        guard !history.isEmpty else { return "" }
        return history.map { msg in
            let role = msg.role.lowercased() == "assistant" ? "Assistant" : "User"
            return "\(role): \(msg.content)"
        }.joined(separator: "\n")
    }

    private static func buildMemoryBlock(_ memories: [String]) -> String {
        guard !memories.isEmpty else { return "" }
        return memories.enumerated().map { idx, memory in
            "- Memory \(idx + 1): \(memory)"
        }.joined(separator: "\n")
    }
}
