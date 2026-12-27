import Foundation
import ImageShiftCore

/// Read-only discovery. Never follows symlinks, and excludes app-created Converted folders.
enum FolderImport {
    static let extensions: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "webp", "tif", "tiff", "bmp", "gif", "avif", "ico", "icns", "jp2"]
    static func images(in roots: [URL], recursive: Bool, excluding outputDirectory: URL? = nil) throws -> [URL] {
        var results: [URL] = []
        var visited: Set<URL> = []
        let excluded = outputDirectory?.standardizedFileURL
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        func scan(_ directory: URL) throws {
            try Task.checkCancellation()
            let values = try directory.resourceValues(forKeys: Set(keys))
            guard values.isDirectory == true, values.isSymbolicLink != true else {
                throw ConversionError.cannotRead("文件夹无效或是符号链接：\(directory.lastPathComponent)")
            }
            guard visited.insert(directory.standardizedFileURL).inserted else { return }
            for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]).sorted(by: { $0.path < $1.path }) {
                try Task.checkCancellation()
                let props = try url.resourceValues(forKeys: Set(keys))
                guard props.isSymbolicLink != true else { continue }
                if props.isDirectory == true {
                    if recursive && url.lastPathComponent != "Converted" && url.standardizedFileURL != excluded {
                        let package = try url.resourceValues(forKeys: [.isPackageKey]).isPackage == true
                        if !package { try scan(url) }
                    }
                } else if props.isRegularFile == true && extensions.contains(url.pathExtension.lowercased()) {
                    guard results.count < 10_000 else { throw ConversionError.cannotRead("一次最多导入10000张，请缩小所选文件夹范围。") }
                    results.append(url.standardizedFileURL)
                }
            }
        }
        for root in roots { try scan(root.standardizedFileURL) }
        return Array(Set(results)).sorted { $0.path < $1.path }
    }
}
