//
//  ChatStore.swift
//  Personal Assistant
//
//  In-memory state of tabs and messages; persistence via DatabaseService.
//

import Combine
import Foundation

/// Tiny, fast text embedder for semantic search over messages.
/// This is not a real LLM embedding model, but a deterministic bag-of-words
/// hash into a fixed-size float vector, good enough for lightweight similarity.
enum SimpleEmbedder {
    static let dimension = 128

    static func embed(_ text: String) -> [Float] {
        var vec = [Float](repeating: 0, count: dimension)
        let tokens = text.lowercased().split { $0.isWhitespace || $0.isNewline || $0.isPunctuation }
        guard !tokens.isEmpty else { return vec }
        for token in tokens {
            let h = abs(token.hashValue)
            let idx = h % dimension
            vec[idx] += 1
        }
        // L2-normalize
        var norm: Float = 0
        for v in vec { norm += v * v }
        norm = sqrt(norm)
        if norm > 0 {
            for i in 0..<vec.count {
                vec[i] /= norm
            }
        }
        return vec
    }
}

@MainActor
final class ChatStore: ObservableObject {
    @Published var tabs: [TabRecord] = []
    @Published var selectedTabId: String?
    @Published var messages: [MessageRecord] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isCompleting = false

    private let db: DatabaseService
    private let inference: InferenceService
    let templateStore: TemplateStore
    private let ragService: RAGService

    var selectedTab: TabRecord? {
        guard let id = selectedTabId else { return nil }
        return tabs.first { $0.id == id }
    }

    /// All templates (defaults + user) for the template picker.
    var allTemplates: [PromptTemplate] { templateStore.allTemplates }

    init(db: DatabaseService, inference: InferenceService, templateStore: TemplateStore, ragService: RAGService = RAGService()) {
        self.db = db
        self.inference = inference
        self.templateStore = templateStore
        self.ragService = ragService
    }

    /// Load all tabs from DB. If none, start in draft mode (no tab yet).
    func loadTabs() async {
        isLoading = true
        errorMessage = nil
        do {
            tabs = try await db.loadTabs()
            if tabs.isEmpty {
                selectedTabId = nil
                messages = []
            } else if let id = selectedTabId ?? tabs.first?.id {
                selectedTabId = id
                await loadMessages(for: id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Load messages for the given tab.
    func loadMessages(for tabId: String) async {
        do {
            messages = try await db.loadMessages(tabId: tabId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Add a new tab and select it.
    func addTab(templateId: String = DefaultTemplates.general.id) async {
        let id = UUID().uuidString
        let tab = TabRecord(id: id, title: "New chat", description: nil, templateId: templateId)
        do {
            try await db.insertTab(tab)
            // Newest chat should appear at the top of the list.
            tabs.insert(tab, at: 0)
            selectedTabId = id
            messages = []
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Delete a tab and its messages; clear selection if needed.
    func deleteTab(id: String) async {
        do {
            try await db.deleteTab(id: id)
            tabs.removeAll { $0.id == id }
            if selectedTabId == id {
                selectedTabId = tabs.first?.id
                if let sid = selectedTabId {
                    await loadMessages(for: sid)
                } else {
                    messages = []
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Switch selected tab and load its messages.
    func selectTab(id: String) async {
        selectedTabId = id
        await loadMessages(for: id)
    }

    /// Send user message, run completion, append both and persist. Optionally update tab title after first exchange.
    /// - Parameter useWebForMessage: If set, overrides template's useWebWhenOnline for this message only.
    func sendMessage(_ text: String, useWebForMessage: Bool? = nil) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // If there is no selected tab yet, create one lazily on first send (ChatGPT-style).
        var tabId: String
        if let existingId = selectedTabId {
            tabId = existingId
        } else {
            let id = UUID().uuidString
            let tab = TabRecord(id: id, title: "New chat", description: nil, templateId: DefaultTemplates.general.id)
            do {
                try await db.insertTab(tab)
                // Insert new tab at the top so it matches loadTabs() ordering (newest first).
                tabs.insert(tab, at: 0)
                selectedTabId = id
                messages = []
                tabId = id
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }

        let userMsg = MessageRecord(id: UUID().uuidString, tabId: tabId, role: "user", content: trimmed)
        do {
            try await db.insertMessage(userMsg)
            messages.append(userMsg)
            // Also persist a lightweight embedding for semantic search.
            let embedding = SimpleEmbedder.embed(trimmed)
            try await db.insertMessageVector(messageId: userMsg.id, tabId: tabId, embedding: embedding)
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isCompleting = true
        errorMessage = nil
        var assistantContent = ""
        do {
            let templateIdForPrompt = tabs.first(where: { $0.id == tabId })?.templateId ?? DefaultTemplates.general.id
            let template = templateStore.template(id: templateIdForPrompt)
            let systemPrompt = template?.systemPrompt ?? DefaultTemplates.general.systemPrompt

            // Build short conversational context (last few turns) so the model has history,
            // but without explicit USER:/ASSISTANT: markers that can leak into the reply.
            let recentHistory = messages
                .filter { $0.tabId == tabId }
                .suffix(6)
                .map { $0.content }
                .joined(separator: "\n\n")

            // Retrieve a few semantically similar past snippets for extra context.
            let similarSnippets = (try? await db.searchSimilarMessagesContents(tabId: tabId, query: trimmed, limit: 4)) ?? []
            let semanticContext = similarSnippets.isEmpty
                ? ""
                : "\n\nSimilar past snippets:\n" + similarSnippets.joined(separator: "\n---\n")

            var context: String? = nil
            let useWeb = useWebForMessage ?? template?.useWebWhenOnline ?? false
            if useWeb {
                context = await ragService.retrieveContext(for: trimmed)
            }

            let conversationUserMessage: String
            if recentHistory.isEmpty && semanticContext.isEmpty {
                conversationUserMessage = trimmed
            } else {
                conversationUserMessage = """
                Previous conversation:
                \(recentHistory)

                \(semanticContext.isEmpty ? "" : semanticContext + "\n\n")Current question:
                \(trimmed)
                """
            }

            assistantContent = try await inference.complete(
                systemPrompt: systemPrompt,
                userMessage: conversationUserMessage,
                context: context
            )
        } catch {
            assistantContent = "Error: \(error.localizedDescription)"
        }
        // Streaming-style UI update: add an empty assistant message and progressively fill it.
        let assistantId = UUID().uuidString
        var assistantMsg = MessageRecord(id: assistantId, tabId: tabId, role: "assistant", content: "")
        messages.append(assistantMsg)

        let chars = Array(assistantContent)
        let chunkSize = max(1, chars.count / 80) // aim for ~80 chunks max
        var currentText = ""
        for idx in stride(from: 0, to: chars.count, by: chunkSize) {
            let end = min(chars.count, idx + chunkSize)
            currentText += String(chars[idx..<end])
            assistantMsg = MessageRecord(id: assistantId, tabId: tabId, role: "assistant", content: currentText)
            if let i = messages.firstIndex(where: { $0.id == assistantId }) {
                messages[i] = assistantMsg
            }
            try? await Task.sleep(nanoseconds: 20_000_000) // ~20ms between chunks
        }
        isCompleting = false

        // Persist final assistant message once.
        do {
            try await db.insertMessage(assistantMsg)
        } catch {
            errorMessage = error.localizedDescription
        }

        // Update tab title/description after first exchange (user + assistant).
        if messages.filter({ $0.role == "user" }).count == 1 {
            await updateTabTitleFromSummary(tabId: tabId)
        }
    }

    /// Use the model to generate a short title (and optional description) and persist.
    private func updateTabTitleFromSummary(tabId: String) async {
        let pairs = messages.map { (role: $0.role, content: $0.content) }
        do {
            let (title, description) = try await inference.summarizeForTitle(messages: pairs)
            try await db.updateTab(id: tabId, title: title, description: description)
            if let idx = tabs.firstIndex(where: { $0.id == tabId }) {
                tabs[idx] = TabRecord(
                    id: tabs[idx].id,
                    title: title,
                    description: description,
                    templateId: tabs[idx].templateId,
                    createdAt: tabs[idx].createdAt
                )
            }
        } catch {
            // Non-fatal; tab keeps "New chat"
        }
    }
}
