//
//  RootView.swift
//  Personal Assistant
//
//  Loads DB and ChatStore, then shows ChatView or loading/error.
//

import SwiftUI

struct RootView: View {
    @State private var chatStore: ChatStore?
    @State private var modelStore: ModelStore?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let store = chatStore, let models = modelStore {
                ChatView(store: store, modelStore: models)
            } else if let error = loadError {
                ContentUnavailableView(
                    "Could not load",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else {
                ProgressView("Loading…")
            }
        }
        .task {
            guard chatStore == nil else { return }
            do {
                let container = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
                let db = try await DatabaseService.create(in: container)
                let inference = InferenceService()
                let templateStore = TemplateStore(db: db)
                await templateStore.loadUserTemplates()
                chatStore = ChatStore(db: db, inference: inference, templateStore: templateStore)
                modelStore = ModelStore(db: db, inference: inference)
                await modelStore?.load()
                await chatStore?.loadTabs()
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}
