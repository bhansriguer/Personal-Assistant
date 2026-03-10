//
//  TabRecord.swift
//  Personal Assistant
//
//  Persisted tab/conversation: id, title, description, templateId, createdAt.
//

import Foundation

/// One chat tab (conversation) as stored in the database.
struct TabRecord: Sendable {
    let id: String
    var title: String
    var description: String?
    var templateId: String
    let createdAt: Date

    init(id: String, title: String, description: String? = nil, templateId: String, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.description = description
        self.templateId = templateId
        self.createdAt = createdAt
    }
}
