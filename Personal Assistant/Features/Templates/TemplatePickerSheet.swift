//
//  TemplatePickerSheet.swift
//  Personal Assistant
//
//  Sheet to pick a template when starting a new chat. Use, Duplicate; for user templates: Edit, Delete.
//

import SwiftUI

struct TemplatePickerSheet: View {
    @ObservedObject var templateStore: TemplateStore
    let templates: [PromptTemplate]
    let onSelect: (String) -> Void
    let onCancel: () -> Void

    @State private var templateToEdit: EditableTemplate?
    @State private var templateToDelete: PromptTemplate?

    var body: some View {
        NavigationStack {
            List {
                ForEach(templates) { t in
                    rowContent(t)
                }
            }
            .navigationTitle("Choose template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
            .sheet(item: $templateToEdit) { wrapper in
                EditTemplateSheet(
                    template: wrapper.template,
                    onSave: { name, shortDesc, systemPrompt, useWeb in
                        templateToEdit = nil
                        Task { await templateStore.update(wrapper.template, name: name, shortDescription: shortDesc, systemPrompt: systemPrompt, useWebWhenOnline: useWeb) }
                    },
                    onCancel: { templateToEdit = nil }
                )
            }
            .alert("Delete template?", isPresented: .constant(templateToDelete != nil)) {
                Button("Cancel", role: .cancel) { templateToDelete = nil }
                Button("Delete", role: .destructive) {
                    if let t = templateToDelete {
                        Task { await templateStore.delete(t) }
                    }
                    templateToDelete = nil
                }
            } message: {
                Text("This template will be removed. Chats using it will keep their messages.")
            }
        }
    }

    private func rowContent(_ t: PromptTemplate) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(t.name).font(.headline)
                Text(t.shortDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onSelect(t.id) }
            Spacer()
            Menu {
                Button { onSelect(t.id) } label: { Label("Use", systemImage: "checkmark") }
                Button { templateStore.duplicate(t) } label: { Label("Duplicate", systemImage: "doc.on.doc") }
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

struct EditTemplateSheet: View {
    let template: PromptTemplate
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
            .navigationTitle("Edit template")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                name = template.name
                shortDescription = template.shortDescription
                systemPrompt = template.systemPrompt
                useWebWhenOnline = template.useWebWhenOnline
            }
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

/// Wrapper so we can use sheet(item:) with PromptTemplate.
struct EditableTemplate: Identifiable {
    let template: PromptTemplate
    var id: String { template.id }
}
