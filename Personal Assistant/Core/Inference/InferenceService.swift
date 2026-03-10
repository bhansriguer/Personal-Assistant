//
//  InferenceService.swift
//  Personal Assistant
//
//  Single API for chat: build prompt and run on-device completion.
//

import Foundation

/// Service that builds the final prompt and runs on-device LLM inference.
/// Used by the chat layer for completions and for tab title/description summarization.
protocol InferenceServiceProtocol: Sendable {
    /// Run completion with the given system prompt, user message, and optional RAG context.
    /// - Returns: Assistant reply text.
    func complete(systemPrompt: String, userMessage: String, context: String?) async throws -> String

    /// Generate a short title (and optionally description) from conversation content.
    /// Used for tab title/description after first exchange or on demand.
    func summarizeForTitle(messages: [(role: String, content: String)]) async throws -> (title: String, description: String?)
}

/// On-device inference using llama.swift (GGUF). Load a model before calling complete.
final class InferenceService: InferenceServiceProtocol, @unchecked Sendable {
    private var modelPath: String?
    private let queue = DispatchQueue(label: "com.personalassistant.inference", qos: .userInitiated)
    /// Called when the model file is missing (e.g. moved/deleted). Caller can clear selection.
    var onModelFileMissing: (() -> Void)?

    init() {}

    /// Set the path to the current GGUF model (e.g. from Documents or app container).
    func setModel(path: String?) {
        modelPath = path
    }

    /// Current model file path if loaded.
    var currentModelPath: String? { modelPath }

    func complete(systemPrompt: String, userMessage: String, context: String?) async throws -> String {
        guard let path = modelPath else {
            throw InferenceError.noModelLoaded
        }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let result = try self.runCompletion(path: path, systemPrompt: systemPrompt, userMessage: userMessage, context: context)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func summarizeForTitle(messages: [(role: String, content: String)]) async throws -> (title: String, description: String?) {
        // Use only the first few and last few messages to capture both start and recent context.
        let head = messages.prefix(3)
        let tail = messages.suffix(3)
        let sample = Array((head + tail).prefix(6))
        let content = sample.map { "\($0.role.uppercased()): \($0.content)" }.joined(separator: "\n")
        let prompt = """
You are summarizing this conversation for a chat sidebar.

1. Pick a short, meaningful title (3–6 words) that describes the main topic.
   - No quotes.
   - No prefixes like "Title:".
2. Write one clear, concise description (<= 80 characters) that explains what the chat is about.

Respond in exactly this format:
TITLE: <title>
DESC: <summary sentence or empty>
"""
        let reply = try await complete(
            systemPrompt: "You only output TITLE and DESC in the exact format requested.",
            userMessage: prompt + "\n\nConversation:\n" + content,
            context: nil
        )
        let title = parseTitle(from: reply) ?? "New chat"
        let desc = parseDescription(from: reply)
        return (title, desc.isEmpty ? nil : desc)
    }

    // MARK: - Private

    private func runCompletion(path: String, systemPrompt: String, userMessage: String, context: String?) throws -> String {
        guard FileManager.default.fileExists(atPath: path) else {
            DispatchQueue.main.async { [weak self] in
                self?.onModelFileMissing?()
            }
            throw InferenceError.modelLoadFailed("Model file not found. It may have been moved or deleted.")
        }
        // Build full prompt with explicit role boundaries to reduce role drift.
        var fullPrompt = """
        System:
        \(systemPrompt)

        """
        if let ctx = context, !ctx.isEmpty {
            fullPrompt += "Relevant context:\n\(ctx)\n\n"
        }
        fullPrompt += """
        User:
        \(userMessage)

        Assistant:
        """

        // Delegate to llama backend (implemented in LlamaBackend.swift to keep C API isolated).
        let raw = try LlamaBackend.runCompletion(modelPath: path, prompt: fullPrompt)
        return cleanAssistantOutput(raw)
    }

    private func cleanAssistantOutput(_ text: String) -> String {
        var output = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // If the model echoes the role header, strip it.
        if output.lowercased().hasPrefix("assistant:") {
            output = String(output.dropFirst("assistant:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Stop when model starts a new fake turn.
        let stopMarkers = ["\nUser:", "\nUSER:", "\nHuman:", "\nHUMAN:", "\nSystem:", "\nSYSTEM:"]
        if let cut = stopMarkers.compactMap({ output.range(of: $0) }).map(\.lowerBound).min() {
            output = String(output[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return output
    }

    private func parseTitle(from reply: String) -> String? {
        if let range = reply.range(of: "TITLE:", options: .caseInsensitive) {
            let after = reply[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            let firstLine = after.components(separatedBy: .newlines).first ?? after
            return String(firstLine.prefix(50)).trimmingCharacters(in: .whitespaces)
        }
        let firstLine = reply.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? reply
        return String(firstLine.prefix(50)).isEmpty ? nil : String(firstLine.prefix(50))
    }

    private func parseDescription(from reply: String) -> String {
        if let range = reply.range(of: "DESC:", options: .caseInsensitive) {
            let after = reply[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return String(after.prefix(120))
        }
        return ""
    }
}

enum InferenceError: Error, LocalizedError {
    case noModelLoaded
    case modelLoadFailed(String)
    case completionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noModelLoaded:
            return "No model loaded. Add a model in Settings → Models."
        case .modelLoadFailed(let msg):
            return "Failed to load model: \(msg)"
        case .completionFailed(let msg):
            return "Completion failed: \(msg)"
        }
    }
}
