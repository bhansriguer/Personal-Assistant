//
//  ModelsView.swift
//  Personal Assistant
//
//  Available models (bundled + user URLs), My models (installed), download, Add from Files.
//

import SwiftUI
import UniformTypeIdentifiers

struct ModelsView: View {
    @ObservedObject var store: ModelStore
    /// When set (e.g. from sidebar), a "Back to chat" button is shown to return to the conversation.
    var onBackToChat: (() -> Void)? = nil
    @State private var showAddURL = false
    @State private var customName = ""
    @State private var customURL = ""
    @State private var showDocumentPicker = false

    var body: some View {
        mainList
            .navigationTitle("Models")
            .toolbar {
                toolbarContent
                if let onBackToChat {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back to chat", action: onBackToChat)
                    }
                }
            }
            .sheet(isPresented: $showAddURL) { addURLSheet }
            .sheet(isPresented: $showDocumentPicker) { documentPickerSheet }
            .alert("Error", isPresented: .constant(store.errorMessage != nil)) {
                Button("OK") { store.errorMessage = nil }
            } message: {
                if let msg = store.errorMessage { Text(msg) }
            }
            .task { await store.load() }
    }

    private var mainList: some View {
        List {
            Section("My models") {
                MyModelsSectionContent(store: store)
            }
            Section("Available to download") {
                AvailableSectionContent(store: store)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { showDocumentPicker = true } label: { Label("Add from Files", systemImage: "folder.badge.plus") }
                Button { showAddURL = true } label: { Label("Add URL", systemImage: "link") }
            } label: { Image(systemName: "plus.circle") }
        }
    }

    private var addURLSheet: some View {
        AddURLSheet(
            name: $customName,
            urlString: $customURL,
            onAdd: {
                showAddURL = false
                Task { await store.addCustomURL(name: customName, urlString: customURL) }
                customName = ""
                customURL = ""
            },
            onCancel: { showAddURL = false }
        )
    }

    private var documentPickerSheet: some View {
        DocumentPickerView(
            onPick: { url in
                showDocumentPicker = false
                Task { await store.addInstalledFromFile(url: url, displayName: url.deletingPathExtension().lastPathComponent) }
            },
            onCancel: { showDocumentPicker = false }
        )
    }
}

private struct MyModelsSectionContent: View {
    @ObservedObject var store: ModelStore

    var body: some View {
        Group {
            if store.installed.isEmpty {
                Text("No model installed. Download one below or add from Files.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.installed) { model in
                    InstalledModelRow(store: store, model: model)
                }
            }
        }
    }
}

private struct InstalledModelRow: View {
    @ObservedObject var store: ModelStore
    let model: InstalledModel

    var body: some View {
        let exists = FileManager.default.fileExists(atPath: model.path)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayName).font(.headline)
                Text(model.path).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                if !exists {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("File missing on disk")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
            if store.selectedModelPath == model.path {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard exists else { return }
            store.selectModel(path: model.path)
        }
        .contextMenu {
            if !exists, let _ = model.sourceURL {
                Button {
                    Task { await store.redownload(model: model) }
                } label: { Label("Re-download", systemImage: "arrow.clockwise") }
            }
            Button(role: .destructive) {
                Task { await store.removeInstalled(id: model.id) }
            } label: { Label("Remove", systemImage: "trash") }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !exists, let _ = model.sourceURL {
                Button {
                    Task { await store.redownload(model: model) }
                } label: {
                    Label("Re-download", systemImage: "arrow.clockwise")
                }
                .tint(.blue)
            }
            Button(role: .destructive) {
                Task { await store.removeInstalled(id: model.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

private struct AvailableSectionContent: View {
    @ObservedObject var store: ModelStore

    var body: some View {
        Group {
            ForEach(store.allAvailableEntries) { entry in
                ModelEntryRow(
                    entry: entry,
                    isDownloading: store.downloading.contains(entry.url),
                    progress: store.downloadProgress[entry.url],
                    isInstalled: store.isInstalled(entry: entry),
                    onDownload: { Task { await store.download(entry: entry) } },
                    onRemove: entry.isUserAdded ? { Task { await store.removeUserAdded(id: entry.id) } } : nil
                )
            }
            if store.userAddedEntries.isEmpty && store.bundledEntries.isEmpty {
                Text("No entries. Add a custom URL below.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct ModelEntryRow: View {
    let entry: ModelEntry
    let isDownloading: Bool
    let progress: Double?
    let isInstalled: Bool
    let onDownload: () -> Void
    let onRemove: (() -> Void)?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.name).font(.headline)
                    if entry.isUserAdded {
                        Text("Custom").font(.caption2).padding(.horizontal, 4).padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(entry.specialty).font(.caption).foregroundStyle(.secondary)
                Text(entry.description).font(.caption).foregroundStyle(.secondary)
                Text(entry.size).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            if isInstalled {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            } else if isDownloading {
                if let progress {
                    VStack(alignment: .trailing, spacing: 4) {
                        ProgressView(value: progress)
                            .frame(width: 80)
                        Text(String(format: "%.1f%%", progress * 100))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView()
                }
            } else {
                Button("Download", action: onDownload)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if let onRemove = onRemove {
                Button(role: .destructive, action: onRemove) {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }
}

private struct AddURLSheet: View {
    @Binding var name: String
    @Binding var urlString: String
    let onAdd: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name (optional)", text: $name)
                TextField("https://…", text: $urlString)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
            }
            .navigationTitle("Add model URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { onAdd() }.disabled(urlString.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
    }
}

private struct DocumentPickerView: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }
    }
}
