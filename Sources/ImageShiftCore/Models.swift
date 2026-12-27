import Foundation
import CoreGraphics
import ImageIO

public enum OutputFormat: String, CaseIterable, Identifiable, Sendable, Codable {
    case png = "PNG", jpeg = "JPG", webp = "WebP", tiff = "TIFF", bmp = "BMP", heic = "HEIC", avif = "AVIF", gif = "GIF", ico = "ICO"
    public var id: String { rawValue }
    public var fileExtension: String {
        switch self { case .jpeg: return "jpg"; case .tiff: return "tiff"; default: return rawValue.lowercased() }
    }
    public var typeIdentifier: String {
        switch self {
        case .png: return "public.png"
        case .jpeg: return "public.jpeg"
        case .webp: return "org.webmproject.webp"
        case .tiff: return "public.tiff"
        case .bmp: return "com.microsoft.bmp"
        case .heic: return "public.heic"
        case .avif: return "public.avif"
        case .gif: return "com.compuserve.gif"
        case .ico: return "com.microsoft.ico"
        }
    }
    public var isAvailable: Bool {
        self == .webp || (CGImageDestinationCopyTypeIdentifiers() as! [String]).contains(typeIdentifier)
    }
    public var isLossy: Bool { [.jpeg, .webp, .heic, .avif].contains(self) }
    public var supportsTransparency: Bool { ![.jpeg, .bmp, .heic].contains(self) }
    public var supportsMetadata: Bool { [.png, .jpeg, .tiff, .heic, .avif].contains(self) }
    public var subtitle: String {
        switch self {
        case .png: return "无损 · 透明"
        case .jpeg: return "JPEG · 照片"
        case .webp: return "轻量 · 透明"
        case .tiff: return "高质量保存"
        case .bmp: return "传统位图"
        case .heic: return "手机照片"
        case .avif: return "高效照片编码"
        case .gif: return "静态图 · 256 色"
        case .ico: return "单尺寸图标"
        }
    }
    public var note: String {
        switch self {
        case .png: return "适合截图与透明图片。若无损压缩不足，达到上限需要缩小分辨率。"
        case .jpeg: return "JPG 与 JPEG 是同一格式。适合照片，透明区域将填充白色。"
        case .webp: return "内置 WebP 编解码。保留透明度，输出采用有损照片编码。"
        case .tiff: return "采用 LZW 无损压缩；文件可能较大。"
        case .bmp: return "传统位图，文件通常较大；透明区域将填充白色。"
        case .heic: return "使用系统 HEIC 编码；透明区域将填充白色。输出为 SDR。"
        case .avif: return "使用系统 AVIF 编码，仅在当前系统支持时可选。"
        case .gif: return "仅支持静态 GIF，可能发生减色。不处理动画转换。"
        case .ico: return "生成单尺寸 ICO，完整图片等比例放入 256 × 256 透明画布。"
        }
    }
}

public enum ExportDestination: String, CaseIterable, Identifiable, Sendable, Codable {
    case convertedFolder = "原图目录 / Converted"
    case besideOriginal = "与原图放在一起"
    case customFolder = "自选文件夹"
    public var id: String { rawValue }
}

public enum WebPMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case lossy = "有损", lossless = "无损"
    public var id: String { rawValue }
}

public struct ConversionSettings: Sendable {
    public var format: OutputFormat = .png
    public var maximumBytes: Int? = 500_000
    public var allowResize = true
    /// Maximum longest edge; downsample only, never enlarge ordinary images.
    public var maximumLongestEdge: Int?
    /// Refuse output whose longest edge would be below this threshold.
    public var minimumLongestEdge: Int?
    public var minimumQuality: Double = 0.12
    public var webPMode: WebPMode = .lossy
    public var keepMetadata = false
    public var flattenTransparency = false
    public var destination: ExportDestination = .convertedFolder
    public var customDirectory: URL?
    public init() {}
    public func outputDirectory(for source: URL) throws -> URL {
        switch destination {
        case .convertedFolder: return source.deletingLastPathComponent().appendingPathComponent("Converted", isDirectory: true)
        case .besideOriginal: return source.deletingLastPathComponent()
        case .customFolder:
            guard let customDirectory else { throw ConversionError.invalidSettings("请选择导出文件夹。") }
            return customDirectory
        }
    }
}

public struct ImageInfo: @unchecked Sendable {
    public let url: URL
    public let byteCount: Int
    public let width: Int
    public let height: Int
    public let frameCount: Int
    public let thumbnail: CGImage
    public var formatLabel: String { url.pathExtension.uppercased() }
}

public struct ConversionResult: Sendable {
    public let source: URL
    public let output: URL
    public let byteCount: Int
    public let originalByteCount: Int
    public let originalWidth: Int
    public let originalHeight: Int
    public let width: Int
    public let height: Int
}

public struct PreparedImage: Sendable {
    public let data: Data
    public let originalByteCount: Int
    public let originalWidth: Int
    public let originalHeight: Int
    public let width: Int
    public let height: Int
}

public enum ConversionError: LocalizedError {
    case invalidSettings(String), cannotRead(String), cannotEncode(String), tooLarge(String), animated, write(String)
    public var errorDescription: String? {
        switch self {
        case .invalidSettings(let value), .cannotRead(let value), .cannotEncode(let value), .tooLarge(let value), .write(let value): return value
        case .animated: return "暂不支持动画图片。请先导出静态图片，避免丢失动画帧。"
        }
    }
}

public enum ByteSize {
    public static func display(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.2f MB", Double(count) / 1_000_000) }
        return String(format: count < 10_000 ? "%.1f KB" : "%.0f KB", Double(count) / 1_000)
    }
}
