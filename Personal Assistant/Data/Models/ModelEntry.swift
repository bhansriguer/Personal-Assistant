//
//  ModelEntry.swift
//  Personal Assistant
//
//  Model list item: from bundled JSON or user-added URL; installed = has local path.
//

import Foundation

/// One entry in the curated or user model list (not yet installed).
struct ModelEntry: Identifiable, Sendable {
    let id: String
    let name: String
    let url: String
    let size: String
    let specialty: String
    let description: String
    let isUserAdded: Bool

    init(id: String, name: String, url: String, size: String, specialty: String, description: String, isUserAdded: Bool = false) {
        self.id = id
        self.name = name
        self.url = url
        self.size = size
        self.specialty = specialty
        self.description = description
        self.isUserAdded = isUserAdded
    }
}

/// Bundled JSON structure for default_models.json.
struct BundledModelItem: Codable {
    let id: String
    let name: String
    let url: String
    let size: String
    let specialty: String
    let description: String
}

/// An installed model (downloaded or added from Files): path on disk + display info.
struct InstalledModel: Identifiable, Sendable {
    let id: String
    let path: String
    let displayName: String
    let sourceURL: String?

    init(id: String, path: String, displayName: String, sourceURL: String? = nil) {
        self.id = id
        self.path = path
        self.displayName = displayName
        self.sourceURL = sourceURL
    }
}
