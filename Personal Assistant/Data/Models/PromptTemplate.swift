//
//  PromptTemplate.swift
//  Personal Assistant
//
//  Template: name, description, system prompt, useWebWhenOnline.
//

import Foundation

/// A prompt template (default or user-created).
struct PromptTemplate: Sendable, Identifiable {
    let id: String
    let name: String
    let shortDescription: String
    let systemPrompt: String
    var useWebWhenOnline: Bool
    let isDefault: Bool  // true = built-in, cannot delete

    init(id: String, name: String, shortDescription: String, systemPrompt: String, useWebWhenOnline: Bool = false, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.shortDescription = shortDescription
        self.systemPrompt = systemPrompt
        self.useWebWhenOnline = useWebWhenOnline
        self.isDefault = isDefault
    }
}
