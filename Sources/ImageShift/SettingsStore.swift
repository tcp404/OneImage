import Foundation
import ImageShiftCore

/// Only preferences and named presets are stored. Never stores queue/image contents.
struct SavedSettings: Codable, Equatable {
    var format: OutputFormat = .png
    var limitEnabled = true
    var sizePreset: SizePreset = .small
    var customSize = "800"
    var sizeUnit: SizeUnit = .kb
    var allowResize = true
    var keepMetadata = false
    var flattenTransparency = false
    var destination: ExportDestination = .convertedFolder
    var customDirectory: URL?
    var maximumEdgeEnabled = false
    var maximumEdge = "2048"
    var minimumEdgeEnabled = false
    var minimumEdge = "800"
    var minimumQuality = 0.12
    var webPMode: WebPMode = .lossy
    var includeSubdirectories = false
}

struct UserPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var settings: SavedSettings
}

struct SettingsDocument: Codable {
    var schemaVersion = 1
    var settings = SavedSettings()
    var presets: [UserPreset] = []
}

struct SettingsStore {
    let url: URL
    static var local: SettingsStore {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ImageShift", isDirectory: true)
        return SettingsStore(url: directory.appendingPathComponent("settings.json"))
    }
    func load() throws -> SettingsDocument? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, (values.fileSize ?? 0) <= 2_000_000 else {
            throw ConversionError.invalidSettings("设置文件过大或是符号链接，未读取或覆盖。")
        }
        let document = try JSONDecoder().decode(SettingsDocument.self, from: Data(contentsOf: url))
        guard document.schemaVersion == 1 else {
            throw ConversionError.invalidSettings("设置文件来自不兼容的版本，已保留原文件。")
        }
        return document
    }
    func save(_ document: SettingsDocument) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                throw ConversionError.invalidSettings("设置路径是符号链接，拒绝覆盖。")
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(document).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
