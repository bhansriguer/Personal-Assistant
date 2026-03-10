//
//  DatabaseService.swift
//  Personal Assistant
//
//  SQLite persistence for tabs/messages/models/templates.
//  Uses plain SQLite3 only (no vector extension loading).
//

import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Opens the app database, runs migrations, and provides access to tabs and messages.
final class DatabaseService: @unchecked Sendable {
    private let db: OpaquePointer
    private let path: String
    private let queue = DispatchQueue(label: "com.personalassistant.db")

    static func create(in containerURL: URL) async throws -> DatabaseService {
        let url = containerURL.appending(path: "personal_assistant.sqlite")
        let path = url.path

        func openDatabase() throws -> DatabaseService {
            var handle: OpaquePointer?
            let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
            guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK, let db = handle else {
                let msg = handle.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) } ?? "Unknown SQLite open error"
                if let h = handle { sqlite3_close(h) }
                throw NSError(domain: "DatabaseService", code: Int(SQLITE_CANTOPEN), userInfo: [NSLocalizedDescriptionKey: "Failed to open SQLite DB: \(msg)"])
            }
            let service = DatabaseService(db: db, path: path)
            return service
        }

        do {
            let service = try openDatabase()
            try await service.runMigrations()
            return service
        } catch {
            // Corruption/compatibility fallback: delete and recreate once.
            try? FileManager.default.removeItem(at: url)
            let service = try openDatabase()
            try await service.runMigrations()
            return service
        }
    }

    private init(db: OpaquePointer, path: String) {
        self.db = db
        self.path = path
    }

    deinit {
        sqlite3_close(db)
    }

    private func execute(_ sql: String, params: [Any] = []) throws {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw NSError(domain: "DatabaseService", code: Int(sqlite3_errcode(db)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
            }
            defer { sqlite3_finalize(stmt) }
            try bind(params, to: stmt)
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw NSError(domain: "DatabaseService", code: Int(sqlite3_errcode(db)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
            }
        }
    }

    private func query(_ sql: String, params: [Any] = []) throws -> [[String: Any]] {
        try queue.sync {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                throw NSError(domain: "DatabaseService", code: Int(sqlite3_errcode(db)), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(db))])
            }
            defer { sqlite3_finalize(stmt) }
            try bind(params, to: stmt)

            var rows: [[String: Any]] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                var row: [String: Any] = [:]
                let count = sqlite3_column_count(stmt)
                for i in 0..<count {
                    let key = String(cString: sqlite3_column_name(stmt, i))
                    let type = sqlite3_column_type(stmt, i)
                    switch type {
                    case SQLITE_INTEGER:
                        row[key] = Int(sqlite3_column_int64(stmt, i))
                    case SQLITE_FLOAT:
                        row[key] = sqlite3_column_double(stmt, i)
                    case SQLITE_TEXT:
                        row[key] = String(cString: sqlite3_column_text(stmt, i))
                    case SQLITE_BLOB:
                        let bytes = sqlite3_column_blob(stmt, i)
                        let len = Int(sqlite3_column_bytes(stmt, i))
                        row[key] = Data(bytes: bytes!, count: len)
                    case SQLITE_NULL:
                        row[key] = NSNull()
                    default:
                        row[key] = NSNull()
                    }
                }
                rows.append(row)
            }
            return rows
        }
    }

    private func bind(_ params: [Any], to stmt: OpaquePointer?) throws {
        for (idx, value) in params.enumerated() {
            let i = Int32(idx + 1)
            switch value {
            case let v as Int:
                sqlite3_bind_int64(stmt, i, sqlite3_int64(v))
            case let v as Int64:
                sqlite3_bind_int64(stmt, i, sqlite3_int64(v))
            case let v as Double:
                sqlite3_bind_double(stmt, i, v)
            case let v as Bool:
                sqlite3_bind_int(stmt, i, v ? 1 : 0)
            case let v as String:
                sqlite3_bind_text(stmt, i, v, -1, SQLITE_TRANSIENT)
            case let v as Data:
                _ = v.withUnsafeBytes { raw in
                    sqlite3_bind_blob(stmt, i, raw.baseAddress, Int32(v.count), SQLITE_TRANSIENT)
                }
            case _ as NSNull:
                sqlite3_bind_null(stmt, i)
            default:
                throw NSError(domain: "DatabaseService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unsupported SQLite bind type: \(type(of: value))"])
            }
        }
    }

    private func runMigrations() async throws {
        try execute("""
            CREATE TABLE IF NOT EXISTS tabs (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                description TEXT,
                template_id TEXT NOT NULL,
                created_at REAL NOT NULL
            )
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS messages (
                id TEXT PRIMARY KEY,
                tab_id TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at REAL NOT NULL,
                FOREIGN KEY (tab_id) REFERENCES tabs(id)
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS idx_messages_tab_id ON messages(tab_id)")
        // Optional: vector table for semantic search over messages (stores embeddings for each message).
        try execute("""
            CREATE TABLE IF NOT EXISTS message_vectors (
                message_id TEXT PRIMARY KEY,
                tab_id TEXT NOT NULL,
                embedding BLOB NOT NULL,
                FOREIGN KEY (message_id) REFERENCES messages(id)
            )
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS user_added_models (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                url TEXT NOT NULL,
                added_at REAL NOT NULL
            )
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS installed_models (
                id TEXT PRIMARY KEY,
                path TEXT NOT NULL UNIQUE,
                display_name TEXT NOT NULL,
                source_url TEXT
            )
            """)
        try execute("""
            CREATE TABLE IF NOT EXISTS user_templates (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                short_description TEXT NOT NULL,
                system_prompt TEXT NOT NULL,
                use_web INTEGER NOT NULL
            )
            """)
    }

    // MARK: - Tabs

    func loadTabs() async throws -> [TabRecord] {
        // Show newest conversations at the top.
        let rows = try query(
            "SELECT id, title, description, template_id, created_at FROM tabs ORDER BY created_at DESC",
            params: []
        )
        return rows.compactMap { row in
            guard let id = row["id"] as? String,
                  let title = row["title"] as? String,
                  let templateId = row["template_id"] as? String,
                  let createdAtVal = row["created_at"] else { return nil }
            let createdAt = date(from: createdAtVal)
            let description = (row["description"] is NSNull) ? nil : row["description"] as? String
            return TabRecord(id: id, title: title, description: description, templateId: templateId, createdAt: createdAt)
        }
    }

    func insertTab(_ tab: TabRecord) async throws {
        try execute(
            "INSERT INTO tabs (id, title, description, template_id, created_at) VALUES (?, ?, ?, ?, ?)",
            params: [tab.id, tab.title, tab.description ?? NSNull(), tab.templateId, timestamp(tab.createdAt)]
        )
    }

    func updateTab(id: String, title: String, description: String?) async throws {
        try execute(
            "UPDATE tabs SET title = ?, description = ? WHERE id = ?",
            params: [title, description ?? NSNull(), id]
        )
    }

    func deleteTab(id: String) async throws {
        try execute("DELETE FROM messages WHERE tab_id = ?", params: [id])
        try execute("DELETE FROM tabs WHERE id = ?", params: [id])
    }

    // MARK: - Messages

    func loadMessages(tabId: String) async throws -> [MessageRecord] {
        let rows = try query(
            "SELECT id, tab_id, role, content, created_at FROM messages WHERE tab_id = ? ORDER BY created_at ASC",
            params: [tabId]
        )
        return rows.compactMap { row in
            guard let id = row["id"] as? String,
                  let tid = row["tab_id"] as? String,
                  let role = row["role"] as? String,
                  let content = row["content"] as? String,
                  let createdAtVal = row["created_at"] else { return nil }
            let createdAt = date(from: createdAtVal)
            return MessageRecord(id: id, tabId: tid, role: role, content: content, createdAt: createdAt)
        }
    }

    func insertMessage(_ message: MessageRecord) async throws {
        try execute(
            "INSERT INTO messages (id, tab_id, role, content, created_at) VALUES (?, ?, ?, ?, ?)",
            params: [message.id, message.tabId, message.role, message.content, timestamp(message.createdAt)]
        )
    }

    // MARK: - Message vectors (semantic search)

    func insertMessageVector(messageId: String, tabId: String, embedding: [Float]) async throws {
        var emb = embedding
        let data = Data(bytes: &emb, count: emb.count * MemoryLayout<Float>.size)
        try execute(
            "INSERT OR REPLACE INTO message_vectors (message_id, tab_id, embedding) VALUES (?, ?, ?)",
            params: [messageId, tabId, data]
        )
    }

    private func loadMessageVectors(tabId: String) async throws -> [(content: String, embedding: [Float])] {
        let rows = try query(
            """
            SELECT m.content, v.embedding
            FROM message_vectors v
            JOIN messages m ON m.id = v.message_id
            WHERE v.tab_id = ?
            """,
            params: [tabId]
        )
        var result: [(String, [Float])] = []
        for row in rows {
            guard let content = row["content"] as? String,
                  let data = row["embedding"] as? Data else { continue }
            let count = data.count / MemoryLayout<Float>.size
            let embedding: [Float] = data.withUnsafeBytes { ptr in
                let buf = ptr.bindMemory(to: Float.self)
                return Array(buf[0..<count])
            }
            result.append((content, embedding))
        }
        return result
    }

    /// Return the most semantically similar past messages (by content) for a given tab and query text.
    func searchSimilarMessagesContents(tabId: String, query: String, limit: Int) async throws -> [String] {
        let all = try await loadMessageVectors(tabId: tabId)
        guard !all.isEmpty else { return [] }
        let queryEmbedding = SimpleEmbedder.embed(query)

        func cosine(_ a: [Float], _ b: [Float]) -> Float {
            let n = min(a.count, b.count)
            if n == 0 { return 0 }
            var dot: Float = 0
            var na: Float = 0
            var nb: Float = 0
            for i in 0..<n {
                let va = a[i], vb = b[i]
                dot += va * vb
                na += va * va
                nb += vb * vb
            }
            let denom = (sqrt(na) * sqrt(nb)) + 1e-6
            return denom > 0 ? dot / denom : 0
        }

        let scored = all.map { (content, emb) in
            (content, cosine(queryEmbedding, emb))
        }
        return scored
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map { $0.0 }
    }

    // MARK: - User-added model URLs

    func loadUserAddedModels() async throws -> [ModelEntry] {
        let rows = try query(
            "SELECT id, name, url, added_at FROM user_added_models ORDER BY added_at DESC",
            params: []
        )
        return rows.compactMap { row in
            guard let id = row["id"] as? String,
                  let name = row["name"] as? String,
                  let url = row["url"] as? String else { return nil }
            return ModelEntry(id: id, name: name, url: url, size: "—", specialty: "Custom", description: "User-added URL", isUserAdded: true)
        }
    }

    func insertUserAddedModel(id: String, name: String, url: String) async throws {
        try execute(
            "INSERT INTO user_added_models (id, name, url, added_at) VALUES (?, ?, ?, ?)",
            params: [id, name, url, timestamp(Date())]
        )
    }

    func deleteUserAddedModel(id: String) async throws {
        try execute("DELETE FROM user_added_models WHERE id = ?", params: [id])
    }

    // MARK: - Installed models

    func loadInstalledModels() async throws -> [InstalledModel] {
        let rows = try query(
            "SELECT id, path, display_name, source_url FROM installed_models ORDER BY display_name",
            params: []
        )
        return rows.compactMap { row in
            guard let id = row["id"] as? String,
                  let path = row["path"] as? String,
                  let displayName = row["display_name"] as? String else { return nil }
            let sourceURL = (row["source_url"] is NSNull) ? nil : row["source_url"] as? String
            return InstalledModel(id: id, path: path, displayName: displayName, sourceURL: sourceURL)
        }
    }

    func insertInstalledModel(_ model: InstalledModel) async throws {
        try execute(
            "INSERT INTO installed_models (id, path, display_name, source_url) VALUES (?, ?, ?, ?)",
            params: [model.id, model.path, model.displayName, model.sourceURL ?? NSNull()]
        )
    }

    func deleteInstalledModel(id: String) async throws {
        try execute("DELETE FROM installed_models WHERE id = ?", params: [id])
    }

    // MARK: - User templates

    func loadUserTemplates() async throws -> [PromptTemplate] {
        let rows = try query(
            "SELECT id, name, short_description, system_prompt, use_web FROM user_templates ORDER BY name",
            params: []
        )
        return rows.compactMap { row in
            guard let id = row["id"] as? String,
                  let name = row["name"] as? String,
                  let shortDescription = row["short_description"] as? String,
                  let systemPrompt = row["system_prompt"] as? String else { return nil }
            let useWeb = (row["use_web"] as? Int).map { $0 != 0 } ?? false
            return PromptTemplate(id: id, name: name, shortDescription: shortDescription, systemPrompt: systemPrompt, useWebWhenOnline: useWeb, isDefault: false)
        }
    }

    func insertUserTemplate(_ template: PromptTemplate) async throws {
        try execute(
            "INSERT INTO user_templates (id, name, short_description, system_prompt, use_web) VALUES (?, ?, ?, ?, ?)",
            params: [template.id, template.name, template.shortDescription, template.systemPrompt, template.useWebWhenOnline ? 1 : 0]
        )
    }

    func updateUserTemplate(id: String, name: String, shortDescription: String, systemPrompt: String, useWebWhenOnline: Bool) async throws {
        try execute(
            "UPDATE user_templates SET name = ?, short_description = ?, system_prompt = ?, use_web = ? WHERE id = ?",
            params: [name, shortDescription, systemPrompt, useWebWhenOnline ? 1 : 0, id]
        )
    }

    func deleteUserTemplate(id: String) async throws {
        try execute("DELETE FROM user_templates WHERE id = ?", params: [id])
    }

    // MARK: - Helpers

    private func timestamp(_ d: Date) -> Double { d.timeIntervalSince1970 }
    private func date(from value: Any) -> Date {
        if let n = value as? Double { return Date(timeIntervalSince1970: n) }
        if let n = value as? Int { return Date(timeIntervalSince1970: Double(n)) }
        return Date()
    }
}
