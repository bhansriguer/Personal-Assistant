//
//  MessageRecord.swift
//  Personal Assistant
//
//  One message in a conversation: role (user/assistant), content, createdAt.
//

import Foundation

/// A single message in a conversation.
struct MessageRecord: Sendable {
    let id: String
    let tabId: String
    let role: String  // "user" | "assistant"
    let content: String
    let createdAt: Date

    init(id: String, tabId: String, role: String, content: String, createdAt: Date = Date()) {
        self.id = id
        self.tabId = tabId
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }
}
