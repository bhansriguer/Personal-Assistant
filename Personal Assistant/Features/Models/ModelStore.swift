//
//  ModelStore.swift
//  Personal Assistant
//
//  Bundled + user model list, download, Add from Files, installed list, selection.
//

import Combine
import Foundation

private let selectedModelPathKey = "PersonalAssistant.selectedModelPath"

@MainActor
final class ModelStore: ObservableObject {
    @Published var bundledEntries: [ModelEntry] = []
    @Published var userAddedEntries: [ModelEntry] = []
    @Published var installed: [InstalledModel] = []
    @Published var selectedModelPath: String? {
        didSet {
            UserDefaults.standard.set(selectedModelPath, forKey: selectedModelPathKey)
            inference.setModel(path: selectedModelPath)
        }
    }
    /// URLs currently being downloaded.
    @Published var downloading: Set<String> = []
    /// Per-URL download progress (0.0–1.0). Only present when we know the total size.
    @Published var downloadProgress: [String: Double] = [:]
    @Published var errorMessage: String?

    private let db: DatabaseService
    private let inference: InferenceService
    private let modelsDirectory: URL

    init(db: DatabaseService, inference: InferenceService) {
        self.db = db
        self.inference = inference
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.modelsDirectory = docs.appending(path: "Models", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        selectedModelPath = UserDefaults.standard.string(forKey: selectedModelPathKey)
        inference.setModel(path: selectedModelPath)
        inference.onModelFileMissing = { [weak self] in
            self?.selectedModelPath = nil
        }
    }

    func load() async {
        loadBundled()
        do {
            userAddedEntries = try await db.loadUserAddedModels()
            installed = try await db.loadInstalledModels()
            if let path = selectedModelPath, !FileManager.default.fileExists(atPath: path) {
                selectedModelPath = nil
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadBundled() {
        guard let url = Bundle.main.url(forResource: "default_models", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([BundledModelItem].self, from: data) else {
            return
        }
        bundledEntries = items.map { ModelEntry(id: $0.id, name: $0.name, url: $0.url, size: $0.size, specialty: $0.specialty, description: $0.description, isUserAdded: false) }
    }

    /// All available entries (bundled first, then user-added).
    var allAvailableEntries: [ModelEntry] { bundledEntries + userAddedEntries }

    func isInstalled(entry: ModelEntry) -> Bool {
        installed.contains { $0.sourceURL == entry.url }
    }

    func installedPath(for entry: ModelEntry) -> String? {
        installed.first { $0.sourceURL == entry.url }?.path
    }

    func download(entry: ModelEntry) async {
        downloading.insert(entry.url)
        errorMessage = nil
        defer {
            downloading.remove(entry.url)
            downloadProgress.removeValue(forKey: entry.url)
        }
        do {
            guard let url = URL(string: entry.url) else {
                throw NSError(domain: "ModelStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
            }
            let (bytes, response) = try await URLSession.shared.bytes(from: url)
            var expectedBytes: Int64? = response.expectedContentLength > 0 ? response.expectedContentLength : nil
            // If server doesn't report content length, fall back to approximate size from metadata (e.g. "~2.2 GB").
            if expectedBytes == nil {
                expectedBytes = parseApproximateSize(entry.size)
            }
            if let expected = expectedBytes, expected > 0 {
                downloadProgress[entry.url] = 0
            }
            var data = Data()
            var received: Int64 = 0

            for try await chunk in bytes {
                data.append(chunk)
                received += 1
                if let expected = expectedBytes, expected > 0 {
                    downloadProgress[entry.url] = min(1.0, Double(received) / Double(expected))
                }
            }
            let filename = (entry.url as NSString).lastPathComponent
            if filename.isEmpty || !filename.hasSuffix(".gguf") {
                throw NSError(domain: "ModelStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid filename from URL"])
            }
            let dest = modelsDirectory.appending(path: filename)
            try data.write(to: dest)
            let model = InstalledModel(id: UUID().uuidString, path: dest.path, displayName: entry.name, sourceURL: entry.url)
            try await db.insertInstalledModel(model)
            installed.append(model)
            if selectedModelPath == nil {
                selectedModelPath = dest.path
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addInstalledFromFile(url: URL, displayName: String) async {
        errorMessage = nil
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        do {
            let filename = url.lastPathComponent
            let dest = modelsDirectory.appending(path: filename)
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            let model = InstalledModel(id: UUID().uuidString, path: dest.path, displayName: displayName, sourceURL: nil)
            try await db.insertInstalledModel(model)
            installed.append(model)
            if selectedModelPath == nil {
                selectedModelPath = dest.path
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func addCustomURL(name: String, urlString: String) async {
        errorMessage = nil
        guard let url = URL(string: urlString), url.scheme == "https" || url.scheme == "http" else {
            errorMessage = "Please enter a valid https URL."
            return
        }
        let id = "user_\(UUID().uuidString.prefix(8))"
        do {
            try await db.insertUserAddedModel(id: id, name: name.isEmpty ? urlString : name, url: urlString)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeUserAdded(id: String) async {
        do {
            try await db.deleteUserAddedModel(id: id)
            userAddedEntries.removeAll { $0.id == id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeInstalled(id: String) async {
        guard let model = installed.first(where: { $0.id == id }) else { return }
        do {
            try? FileManager.default.removeItem(atPath: model.path)
            try await db.deleteInstalledModel(id: id)
            installed.removeAll { $0.id == id }
            if selectedModelPath == model.path {
                selectedModelPath = installed.first?.path
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectModel(path: String?) {
        selectedModelPath = path
    }

    /// Attempt to re-download the given installed model to its existing path.
    /// Only works for models that came from a URL (have `sourceURL` stored).
    func redownload(model: InstalledModel) async {
        guard let urlString = model.sourceURL, let url = URL(string: urlString) else {
            errorMessage = "This model was added from Files, not downloaded from the web."
            return
        }
        errorMessage = nil
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let dest = URL(fileURLWithPath: model.path)
            try data.write(to: dest, options: .atomic)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Lightweight integrity check: ensure the file exists for each installed model.
    /// If the file is missing and we don't have a download URL, drop the entry from the list.
    func validateInstalled() async {
        var toRemove: [InstalledModel] = []
        for model in installed {
            if !FileManager.default.fileExists(atPath: model.path), model.sourceURL == nil {
                toRemove.append(model)
            }
        }
        guard !toRemove.isEmpty else { return }
        for model in toRemove {
            do {
                try await db.deleteInstalledModel(id: model.id)
            } catch {
                // Non-fatal; we still drop it from the in-memory list.
            }
        }
        installed.removeAll { m in toRemove.contains(where: { $0.id == m.id }) }
        if let path = selectedModelPath, !FileManager.default.fileExists(atPath: path) {
            selectedModelPath = installed.first?.path
        }
    }

    /// Parse an approximate human-readable size string like "~2.2 GB" or "700 MB" into bytes.
    private func parseApproximateSize(_ size: String) -> Int64? {
        // Strip tildes and spaces, split number and unit.
        let cleaned = size.replacingOccurrences(of: "~", with: "").trimmingCharacters(in: .whitespaces)
        let parts = cleaned.split(separator: " ")
        guard parts.count >= 2, let value = Double(parts[0]) else { return nil }
        let unit = parts[1].uppercased()
        let multiplier: Double
        if unit.hasPrefix("KB") {
            multiplier = 1_024
        } else if unit.hasPrefix("MB") {
            multiplier = 1_024 * 1_024
        } else if unit.hasPrefix("GB") {
            multiplier = 1_024 * 1_024 * 1_024
        } else {
            multiplier = 1
        }
        return Int64(value * multiplier)
    }

    /// Display name for the currently selected model (e.g. for the chat header).
    var selectedModelDisplayName: String? {
        guard let path = selectedModelPath else { return nil }
        return installed.first { $0.path == path }?.displayName
    }
}
