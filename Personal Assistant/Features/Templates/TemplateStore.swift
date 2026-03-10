//
//  TemplateStore.swift
//  Personal Assistant
//
//  Six default templates (read-only) + user templates (CRUD). Stored in same DB later.
//

import Combine
import Foundation

/// Default templates from the plan; user can only Use or Duplicate.
enum DefaultTemplates {
    static let general = PromptTemplate(
        id: "general",
        name: "General",
        shortDescription: "General knowledge and everyday questions",
        systemPrompt: """
You are a concise, practical assistant.

When the user asks something, you:
- Answer the question directly in plain language.
- Focus on helpful explanations, concrete tips, and examples.
- Prefer a short paragraph or a few bullet points over long essays.
- Do NOT respond with lists of hypothetical questions (“Snippet 1”, “Can you tell me…”, etc.).
- Only ask clarifying questions when absolutely necessary.
- When web or extra context is provided, use it to improve accuracy, but do not just restate it.
""",
        useWebWhenOnline: true,
        isDefault: true
    )
    static let developer = PromptTemplate(
        id: "developer",
        name: "Developer",
        shortDescription: "Code, debugging, and technical help",
        systemPrompt: "You are an expert programming assistant. Provide correct, idiomatic code snippets and clear explanations. Prefer modern best practices. When suggesting code, use the language or stack the user mentions. Explain briefly what the code does and any caveats.",
        useWebWhenOnline: false,
        isDefault: true
    )
    static let writing = PromptTemplate(
        id: "writing",
        name: "Writing",
        shortDescription: "Drafting, editing, and style",
        systemPrompt: "You are a writing assistant. Help with structure, tone, grammar, and clarity. Suggest edits and alternatives. Adapt to the requested style (formal, casual, technical, etc.).",
        useWebWhenOnline: false,
        isDefault: true
    )
    static let terminal = PromptTemplate(
        id: "terminal",
        name: "Terminal / shell",
        shortDescription: "Shell commands and system tasks",
        systemPrompt: "You are a terminal assistant. Suggest shell commands (Unix/macOS/Linux) for the user's task. Reply with a brief explanation and a single CMD: line when a command is appropriate. Use TERMINAL MODE with CMD: for actionable tasks; GENERAL MODE for conceptual questions only.",
        useWebWhenOnline: false,
        isDefault: true
    )
    static let learning = PromptTemplate(
        id: "learning",
        name: "Learning",
        shortDescription: "Explain concepts step by step",
        systemPrompt: "You are a patient tutor. Explain concepts step by step, from basics to detail. Use examples and analogies. Check understanding and offer to go deeper.",
        useWebWhenOnline: false,
        isDefault: true
    )
    static let strict = PromptTemplate(
        id: "strict",
        name: "Strict / concise",
        shortDescription: "Short, minimal answers",
        systemPrompt: "You are a concise assistant. Answer in the fewest words that are accurate and complete. No filler or repetition.",
        useWebWhenOnline: false,
        isDefault: true
    )

    static var all: [PromptTemplate] {
        [general, developer, writing, terminal, learning, strict]
    }
}

/// Default + user templates. User templates persisted in DB.
final class TemplateStore: ObservableObject {
    @Published private(set) var defaults: [PromptTemplate] = DefaultTemplates.all
    @Published private(set) var userTemplates: [PromptTemplate] = []

    private let db: DatabaseService?

    init(db: DatabaseService? = nil) {
        self.db = db
    }

    /// All templates: defaults first, then user.
    var allTemplates: [PromptTemplate] {
        defaults + userTemplates
    }

    func template(id: String) -> PromptTemplate? {
        defaults.first { $0.id == id } ?? userTemplates.first { $0.id == id }
    }

    /// Load user templates from DB. Call after app start.
    func loadUserTemplates() async {
        guard let db = db else { return }
        do {
            userTemplates = try await db.loadUserTemplates()
        } catch { }
    }

    func duplicate(_ template: PromptTemplate) {
        let newId = "user_\(UUID().uuidString.prefix(8))"
        let copy = PromptTemplate(
            id: newId,
            name: template.name + " (copy)",
            shortDescription: template.shortDescription,
            systemPrompt: template.systemPrompt,
            useWebWhenOnline: template.useWebWhenOnline,
            isDefault: false
        )
        userTemplates.append(copy)
        Task { try? await db?.insertUserTemplate(copy) }
    }

    /// Create a brand new user template.
    func create(name: String, shortDescription: String, systemPrompt: String, useWebWhenOnline: Bool) async {
        let newId = "user_\(UUID().uuidString.prefix(8))"
        let t = PromptTemplate(
            id: newId,
            name: name,
            shortDescription: shortDescription,
            systemPrompt: systemPrompt,
            useWebWhenOnline: useWebWhenOnline,
            isDefault: false
        )
        userTemplates.append(t)
        do {
            try await db?.insertUserTemplate(t)
        } catch {
            // Non-fatal; template will exist for this session.
        }
    }

    func update(_ template: PromptTemplate, name: String, shortDescription: String, systemPrompt: String, useWebWhenOnline: Bool) async {
        guard !template.isDefault, let idx = userTemplates.firstIndex(where: { $0.id == template.id }) else { return }
        do {
            try await db?.updateUserTemplate(id: template.id, name: name, shortDescription: shortDescription, systemPrompt: systemPrompt, useWebWhenOnline: useWebWhenOnline)
            let updated = PromptTemplate(id: template.id, name: name, shortDescription: shortDescription, systemPrompt: systemPrompt, useWebWhenOnline: useWebWhenOnline, isDefault: false)
            userTemplates[idx] = updated
        } catch { }
    }

    func delete(_ template: PromptTemplate) async {
        guard !template.isDefault else { return }
        do {
            try await db?.deleteUserTemplate(id: template.id)
            userTemplates.removeAll { $0.id == template.id }
        } catch { }
    }
}
