//
//  ChatView.swift
//  Personal Assistant
//
//  Main chat UI: sidebar (chats + Models + Templates) + detail (conversation, models, or templates).
//

import SwiftUI

/// What is selected in the sidebar: a draft chat, a saved chat, or Models/Templates.
private enum SidebarItem: Hashable {
    case newChat
    case chat(String)
    case models
    case templates
}

struct ChatView: View {
    @ObservedObject var store: ChatStore
    @ObservedObject var modelStore: ModelStore
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var sidebarSelection: SidebarItem?
    @State private var showTemplatePicker = false
    @State private var tabToDelete: TabRecord?

    private var selectedTabId: String? {
        guard case .chat(let id) = sidebarSelection else { return nil }
        return id
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(
                store: store,
                sidebarSelection: $sidebarSelection,
                showTemplatePicker: $showTemplatePicker,
                tabToDelete: $tabToDelete
            )
        } detail: {
            DetailView(
                store: store,
                modelStore: modelStore,
                sidebarSelection: $sidebarSelection
            )
        }
        .onAppear {
            if horizontalSizeClass == .compact {
                // On iPhone, start with detail-only and let user drag or tap hamburger to reveal sidebar.
                columnVisibility = .detailOnly
            }
            if let id = store.selectedTabId, store.tabs.contains(where: { $0.id == id }) {
                sidebarSelection = .chat(id)
            } else if store.tabs.isEmpty {
                sidebarSelection = .newChat
            } else if let first = store.tabs.first {
                sidebarSelection = .chat(first.id)
            }
        }
        .onChange(of: store.selectedTabId) { _, new in
            if let id = new {
                sidebarSelection = .chat(id)
            }
        }
        .onChange(of: store.tabs.count) { _, _ in
            if store.tabs.isEmpty {
                sidebarSelection = .newChat
            } else if selectedTabId == nil, let first = store.tabs.first {
                sidebarSelection = .chat(first.id)
            }
        }
        .onChange(of: sidebarSelection) { _, new in
            switch new {
            case .chat(let id):
                if store.selectedTabId != id {
                    Task { await store.selectTab(id: id) }
                }
            case .newChat:
                store.selectedTabId = nil
                store.messages = []
            default:
                break
            }
        }
        .alert("Delete chat?", isPresented: .constant(tabToDelete != nil)) {
            Button("Cancel", role: .cancel) { tabToDelete = nil }
            Button("Delete", role: .destructive) {
                if let tab = tabToDelete {
                    if selectedTabId == tab.id { sidebarSelection = store.tabs.first.map { .chat($0.id) } ?? nil }
                    Task { await store.deleteTab(id: tab.id) }
                }
                tabToDelete = nil
            }
        } message: {
            Text("This chat and its messages will be removed. This cannot be undone.")
        }
        .sheet(isPresented: $showTemplatePicker) {
            TemplatePickerSheet(
                templateStore: store.templateStore,
                templates: store.allTemplates,
                onSelect: { templateId in
                    showTemplatePicker = false
                    Task {
                        await store.addTab(templateId: templateId)
                        if let id = store.selectedTabId {
                            sidebarSelection = .chat(id)
                        }
                    }
                },
                onCancel: { showTemplatePicker = false }
            )
        }
    }
}

// MARK: - Sidebar (left pane)

private struct SidebarView: View {
    @ObservedObject var store: ChatStore
    @Binding var sidebarSelection: SidebarItem?
    @Binding var showTemplatePicker: Bool
    @Binding var tabToDelete: TabRecord?

    var body: some View {
        List(selection: $sidebarSelection) {
            SidebarChatsSection(
                store: store,
                sidebarSelection: $sidebarSelection,
                showTemplatePicker: $showTemplatePicker,
                tabToDelete: $tabToDelete
            )
            SidebarSettingsSection()
        }
        .listStyle(.sidebar)
        .navigationTitle("Personal Assistant")
    }
}

private struct SidebarChatsSection: View {
    @ObservedObject var store: ChatStore
    @Binding var sidebarSelection: SidebarItem?
    @Binding var showTemplatePicker: Bool
    @Binding var tabToDelete: TabRecord?

    var body: some View {
        Section {
            // New chat row (ephemeral draft, no DB tab yet)
            HStack {
                Image(systemName: "plus.circle")
                Text("New chat")
                    .font(.headline)
            }
            .tag(SidebarItem.newChat)

            ForEach(store.tabs, id: \.id) { tab in
                SidebarChatRow(tab: tab, isSelected: isSelected(tab: tab))
                    .tag(SidebarItem.chat(tab.id))
                    .contextMenu {
                        Button(role: .destructive) {
                            tabToDelete = tab
                        } label: { Label("Delete", systemImage: "trash") }
                    }
            }
            .onDelete(perform: handleDelete)
        } header: {
            SidebarChatsSectionHeader(showTemplatePicker: $showTemplatePicker)
        }
    }

    private func isSelected(tab: TabRecord) -> Bool {
        if case .chat(let id) = sidebarSelection {
            return id == tab.id
        }
        return false
    }

    private func handleDelete(at offsets: IndexSet) {
        guard let index = offsets.first, index < store.tabs.count else { return }
        let tab = store.tabs[index]
        tabToDelete = tab
    }
}

private struct SidebarChatsSectionHeader: View {
    @Binding var showTemplatePicker: Bool

    var body: some View {
        HStack {
            Text("Chats")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                showTemplatePicker = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct SidebarSettingsSection: View {
    var body: some View {
        Section {
            Label("Models", systemImage: "cpu")
                .tag(SidebarItem.models)
            Label("Templates", systemImage: "doc.text")
                .tag(SidebarItem.templates)
        } header: {
            Text("Settings")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SidebarChatRow: View {
    let tab: TabRecord
    let isSelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tab.title)
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let desc = tab.description, !desc.isEmpty {
                Text(desc)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

// MARK: - Detail (right pane)

private struct DetailView: View {
    @ObservedObject var store: ChatStore
    @ObservedObject var modelStore: ModelStore
    @Binding var sidebarSelection: SidebarItem?

    var body: some View {
        Group {
            switch sidebarSelection {
            case .newChat:
                ConversationView(
                    store: store,
                    modelStore: modelStore,
                    onOpenModels: { sidebarSelection = .models }
                )
            case .chat(let id):
                if store.selectedTab?.id == id {
                    ConversationView(
                        store: store,
                        modelStore: modelStore,
                        onOpenModels: { sidebarSelection = .models }
                    )
                } else {
                    ContentUnavailableView(
                        "Select a chat",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Choose a chat from the list or tap + to start a new one.")
                    )
                }
            case .models:
                ModelsView(
                    store: modelStore,
                    onBackToChat: store.selectedTabId == nil ? nil : {
                        if let id = store.selectedTabId {
                            sidebarSelection = .chat(id)
                        } else if let first = store.tabs.first {
                            sidebarSelection = .chat(first.id)
                        }
                    }
                )
            case .templates:
                TemplatesPageView(store: store, sidebarSelection: $sidebarSelection)
            case nil:
                ContentUnavailableView(
                    "Welcome",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("Select a chat or start a new one from the sidebar.")
                )
            }
        }
    }
}

// MARK: - Templates page (full-page template list)

private struct TemplatesPageView: View {
    @ObservedObject var store: ChatStore
    @Binding var sidebarSelection: SidebarItem?
    @State private var templateToEdit: EditableTemplate?
    @State private var templateToDelete: PromptTemplate?
    @State private var showNewTemplate = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.allTemplates) { t in
                    templateRow(t)
                }
            }
            .navigationTitle("Templates")
            .listStyle(.insetGrouped)
            .sheet(item: $templateToEdit) { wrapper in
                EditTemplateSheet(
                    template: wrapper.template,
                    onSave: { name, shortDesc, systemPrompt, useWeb in
                        templateToEdit = nil
                        Task { await store.templateStore.update(wrapper.template, name: name, shortDescription: shortDesc, systemPrompt: systemPrompt, useWebWhenOnline: useWeb) }
                    },
                    onCancel: { templateToEdit = nil }
                )
            }
            .alert("Delete template?", isPresented: .constant(templateToDelete != nil)) {
                Button("Cancel", role: .cancel) { templateToDelete = nil }
                Button("Delete", role: .destructive) {
                    if let t = templateToDelete {
                        Task { await store.templateStore.delete(t) }
                    }
                    templateToDelete = nil
                }
            } message: {
                Text("This template will be removed. Chats using it will keep their messages.")
            }
            .sheet(isPresented: $showNewTemplate) {
                NewTemplateSheet(
                    onSave: { name, shortDesc, systemPrompt, useWeb in
                        showNewTemplate = false
                        Task {
                            await store.templateStore.create(name: name, shortDescription: shortDesc, systemPrompt: systemPrompt, useWebWhenOnline: useWeb)
                        }
                    },
                    onCancel: { showNewTemplate = false }
                )
            }
            .toolbar {
                if !store.tabs.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back to chat") {
                            if let id = store.selectedTabId {
                                sidebarSelection = .chat(id)
                            } else if let first = store.tabs.first {
                                sidebarSelection = .chat(first.id)
                            }
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showNewTemplate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    private func templateRow(_ t: PromptTemplate) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(t.name).font(.headline)
                Text(t.shortDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
            Menu {
                Button {
                    Task {
                        await store.addTab(templateId: t.id)
                        if let id = store.selectedTabId {
                            sidebarSelection = .chat(id)
                        }
                    }
                } label: { Label("Use for new chat", systemImage: "plus.bubble") }
                Button { store.templateStore.duplicate(t) } label: { Label("Duplicate", systemImage: "doc.on.doc") }
                if !t.isDefault {
                    Button { templateToEdit = EditableTemplate(template: t) } label: { Label("Edit", systemImage: "pencil") }
                    Button(role: .destructive) { templateToDelete = t } label: { Label("Delete", systemImage: "trash") }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !t.isDefault {
                Button(role: .destructive) {
                    templateToDelete = t
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }
}

private struct NewTemplateSheet: View {
    let onSave: (String, String, String, Bool) -> Void
    let onCancel: () -> Void

    @State private var name: String = ""
    @State private var shortDescription: String = ""
    @State private var systemPrompt: String = ""
    @State private var useWebWhenOnline: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Short description", text: $shortDescription)
                TextField("System prompt", text: $systemPrompt, axis: .vertical)
                    .lineLimit(3...8)
                Toggle("Use web when online", isOn: $useWebWhenOnline)
            }
            .navigationTitle("New template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onCancel() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(name, shortDescription, systemPrompt, useWebWhenOnline)
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct ConversationView: View {
    @ObservedObject var store: ChatStore
    @ObservedObject var modelStore: ModelStore
    var onOpenModels: () -> Void

    private var hasModel: Bool { modelStore.selectedModelPath != nil }
    private var currentTemplateName: String {
        let templateId = store.selectedTab?.templateId ?? DefaultTemplates.general.id
        return store.templateStore.template(id: templateId)?.name ?? "General"
    }

    var body: some View {
        Group {
            if let tab = store.selectedTab {
                conversationBody(title: tab.title)
            } else {
                // Draft mode: new chat with no DB tab yet (ChatGPT-style)
                conversationBody(title: "New chat")
            }
        }
        .alert("Error", isPresented: .constant(store.errorMessage != nil)) {
            Button("OK") { store.errorMessage = nil }
        } message: {
            if let msg = store.errorMessage { Text(msg) }
        }
    }

    @State private var useWebForMessage = false

    private func conversationBody(title: String) -> some View {
        VStack(spacing: 0) {
            if !hasModel {
                noModelBanner
            }
            MessageListView(messages: store.messages, isCompleting: store.isCompleting)
            InputBarView(store: store, modelStore: modelStore, useWebForMessage: $useWebForMessage)
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                currentInfoBar
            }
        }
    }

    private var currentInfoBar: some View {
        Button(action: onOpenModels) {
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.caption)
                if let name = modelStore.selectedModelDisplayName {
                    Text(name)
                        .lineLimit(1)
                        .font(.caption)
                } else {
                    Text("No model")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Divider()
                    .frame(height: 12)
                Image(systemName: "doc.text")
                    .font(.caption)
                Text(currentTemplateName)
                    .lineLimit(1)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(hasModel ? Color.accentColor.opacity(0.15) : Color.orange.opacity(0.2))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var noModelBanner: some View {
        Button {
            dismissKeyboard()
            onOpenModels()
        } label: {
            HStack {
                Image(systemName: "cpu")
                Text("No model loaded. Tap to add one so you can chat.")
                    .font(.subheadline)
                Spacer()
                Image(systemName: "chevron.right")
            }
            .padding()
            .background(.orange.opacity(0.2))
        }
        .buttonStyle(.plain)
    }
}

private struct MessageListView: View {
    let messages: [MessageRecord]
    let isCompleting: Bool

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(messages, id: \.id) { msg in
                    MessageRow(message: msg)
                }
                if isCompleting {
                    HStack {
                        ProgressView()
                        Text("Thinking…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
            .onTapGesture {
                dismissKeyboard()
            }
            // Scroll when a new message is appended…
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            // …and also while the last assistant message is streaming (its content length changes).
            .onChange(of: messages.last?.content.count ?? 0) { _, _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }
}

private func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

private struct MessageRow: View {
    let message: MessageRecord

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            let isUser = message.role == "user"
            Image(systemName: isUser ? "person.circle.fill" : "brain.head.profile")
                .foregroundStyle(isUser ? .blue : .green)
            Group {
                if isUser {
                    Text(message.content)
                } else {
                    // Render assistant responses as Markdown so code blocks and snippets are formatted.
                    Text(.init(message.content))
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.content
            } label: {
                Label("Copy message", systemImage: "doc.on.doc")
            }
        }
    }
}

private struct InputBarView: View {
    @ObservedObject var store: ChatStore
    @ObservedObject var modelStore: ModelStore
    @Binding var useWebForMessage: Bool
    @State private var inputText = ""

    var body: some View {
        VStack(spacing: 8) {
            Toggle(isOn: $useWebForMessage) {
                Label("Search web for this message", systemImage: "globe")
                    .font(.caption)
            }
            .toggleStyle(.button)
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Message", text: $inputText, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...6)
                Button {
                    let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    inputText = ""
                    Task { await store.sendMessage(text, useWebForMessage: useWebForMessage) }
                } label: { Image(systemName: "arrow.up.circle.fill") }
                .font(.title2)
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isCompleting)
            }
        }
        .padding()
    }
}

// Preview requires async DB creation; run on device/simulator to test.
