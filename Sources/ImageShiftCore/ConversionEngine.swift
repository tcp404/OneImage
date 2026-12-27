import Foundation
import CoreGraphics
import ImageIO
import CWebP
import Darwin

/// All heavy work is synchronous so callers can run it in a detached task.
/// Cancellation is checked before/after each decode, encode and write.
public enum ConversionEngine {
    private static let maximumInputBytes = 256 * 1024 * 1024
    private static let maximumPixels = 80_000_000
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    private struct Decoded {
        let image: CGImage
        let metadata: [CFString: Any]
        let frames: Int
        let byteCount: Int
    }

    public static func inspect(_ url: URL) throws -> ImageInfo {
        try Task.checkCancellation()
        let decoded = try decode(url, thumbnail: true)
        let properties = try dimensions(url)
        return ImageInfo(url: url.standardizedFileURL, byteCount: decoded.byteCount,
                         width: properties.0, height: properties.1,
                         frameCount: decoded.frames, thumbnail: decoded.image)
    }

    public static func convert(_ source: URL, settings: ConversionSettings) throws -> ConversionResult {
        let prepared = try prepare(source, settings: settings)
        let outputDirectory = try settings.outputDirectory(for: source)
        let stem = source.deletingPathExtension().lastPathComponent
        let output = try save(prepared.data, stem: stem, extension: settings.format.fileExtension, directory: outputDirectory)
        return ConversionResult(source: source, output: output, byteCount: prepared.data.count,
                                originalByteCount: prepared.originalByteCount,
                                originalWidth: prepared.originalWidth, originalHeight: prepared.originalHeight,
                                width: prepared.width, height: prepared.height)
    }

    /// Uses the exact conversion pipeline but writes no image file, for before/after preview.
    public static func prepare(_ source: URL, settings: ConversionSettings) throws -> PreparedImage {
        try Task.checkCancellation()
        guard settings.format.isAvailable else {
            throw ConversionError.invalidSettings("当前 macOS 不支持 \(settings.format.rawValue) 编码。")
        }
        if let cap = settings.maximumBytes, cap < 1 {
            throw ConversionError.invalidSettings("文件体积上限必须至少为 1 字节。")
        }
        if settings.keepMetadata && !settings.format.supportsMetadata {
            throw ConversionError.invalidSettings("\(settings.format.rawValue) 输出暂不支持保留拍摄信息，请关闭该选项。")
        }
        guard settings.minimumQuality.isFinite, (0.01...0.94).contains(settings.minimumQuality) else {
            throw ConversionError.invalidSettings("最低编码质量必须在 1% 到 94% 之间。")
        }
        for edge in [settings.maximumLongestEdge, settings.minimumLongestEdge].compactMap({ $0 }) {
            guard (1...100_000).contains(edge) else { throw ConversionError.invalidSettings("像素尺寸必须为 1–100000 的整数。") }
        }
        if let maximum = settings.maximumLongestEdge, let minimum = settings.minimumLongestEdge, minimum > maximum {
            throw ConversionError.invalidSettings("最低可接受长边不能大于最长边上限。")
        }
        let decoded = try decode(source, thumbnail: false)
        let originalWidth = decoded.image.width, originalHeight = decoded.image.height
        let flatten = settings.flattenTransparency || !settings.format.supportsTransparency
        let longest = max(originalWidth, originalHeight)
        let target = settings.format == .ico ? longest : min(longest, settings.maximumLongestEdge ?? longest)
        if settings.format != .ico, target < (settings.minimumLongestEdge ?? 1) {
            throw ConversionError.tooLarge("原图或指定上限低于最低可接受长边，不会放大图片或静默降低保护阈值。")
        }
        let scale = Double(target) / Double(longest)
        let image = try rasterize(decoded.image, width: max(1, Int((Double(originalWidth) * scale).rounded())),
                                  height: max(1, Int((Double(originalHeight) * scale).rounded())), flatten: flatten)
        let metadata = settings.keepMetadata ? decoded.metadata : [:]
        let fitted: (Data, Int, Int)
        if settings.format == .ico {
            fitted = try fitIcon(image, settings: settings)
        } else {
            fitted = try fit(image, settings: settings, metadata: metadata)
        }
        if let cap = settings.maximumBytes, fitted.0.count > cap {
            throw ConversionError.tooLarge("输出超过体积上限，已阻止保存。")
        }
        try Task.checkCancellation()
        return PreparedImage(data: fitted.0, originalByteCount: decoded.byteCount,
                             originalWidth: originalWidth, originalHeight: originalHeight,
                             width: fitted.1, height: fitted.2)
    }

    public static func previewImage(_ url: URL, longestEdge: Int = 2048) throws -> CGImage {
        let decoded = try decode(url, thumbnail: false)
        return try previewImage(decoded.image, longestEdge: longestEdge)
    }

    public static func previewImage(_ data: Data, longestEdge: Int = 2048) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, min(4096, longestEdge))
              ] as CFDictionary) else { throw ConversionError.cannotRead("无法读取对比预览图片。") }
        return image
    }

    private static func previewImage(_ image: CGImage, longestEdge: Int) throws -> CGImage {
        let scale = min(1, Double(max(1, min(4096, longestEdge))) / Double(max(image.width, image.height)))
        return try rasterize(image, width: max(1, Int(Double(image.width) * scale)),
                             height: max(1, Int(Double(image.height) * scale)), flatten: false)
    }

    /// Real encode/decode probe, without touching user images or creating files.
    public static func probeFormats() -> [OutputFormat: Bool] {
        let width = 64, height = 64
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return [:] }
        context.setFillColor(CGColor(gray: 0.6, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { return [:] }
        return Dictionary(uniqueKeysWithValues: OutputFormat.allCases.map { format in
            guard format.isAvailable else { return (format, false) }
            do {
                let data = try encode(image, format: format, quality: 0.9, metadata: [:])
                _ = try previewImage(data)
                return (format, true)
            } catch { return (format, false) }
        })
    }

    private static func inputData(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true else { throw ConversionError.cannotRead("请选择图片文件，不支持目录。") }
        guard let size = values.fileSize, size > 0, size <= maximumInputBytes else {
            throw ConversionError.cannotRead("文件为空或超过 256 MB 安全限制。")
        }
        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        guard data.count <= maximumInputBytes else { throw ConversionError.cannotRead("输入文件过大。") }
        return data
    }

    private static func validateDimensions(_ width: Int, _ height: Int) throws {
        guard width > 0, height > 0, width <= 100_000, height <= 100_000,
              width <= maximumPixels / height else {
            throw ConversionError.cannotRead("图片分辨率超过 8000 万像素安全限制，或尺寸信息无效。")
        }
    }

    private static func webPInfo(_ data: Data) throws -> (Int, Int, Bool)? {
        guard data.count >= 12,
              data.prefix(4) == Data("RIFF".utf8), data[8..<12] == Data("WEBP".utf8) else { return nil }
        var width: Int32 = 0, height: Int32 = 0, animated: Int32 = 0
        let valid = data.withUnsafeBytes { buffer in
            ISWebPInfo(buffer.bindMemory(to: UInt8.self).baseAddress!, data.count, &width, &height, &animated)
        }
        guard valid != 0 else { throw ConversionError.cannotRead("WebP 文件损坏或无法读取。") }
        try validateDimensions(Int(width), Int(height))
        return (Int(width), Int(height), animated != 0)
    }

    private static func dimensions(_ url: URL) throws -> (Int, Int) {
        let data = try inputData(url)
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let index = CGImageSourceGetPrimaryImageIndex(source)
            if let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
               let width = props[kCGImagePropertyPixelWidth] as? Int,
               let height = props[kCGImagePropertyPixelHeight] as? Int {
                try validateDimensions(width, height)
                let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
                return [5, 6, 7, 8].contains(orientation) ? (height, width) : (width, height)
            }
        }
        if let info = try webPInfo(data) { return (info.0, info.1) }
        throw ConversionError.cannotRead("无法读取图片尺寸。")
    }

    private static func decode(_ url: URL, thumbnail: Bool) throws -> Decoded {
        let data = try inputData(url)
        let webp = try webPInfo(data)
        if webp?.2 == true { throw ConversionError.animated }
        if let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) {
            let frames = CGImageSourceGetCount(source)
            let type = CGImageSourceGetType(source) as String? ?? ""
            if frames > 1 && ["public.png", "com.compuserve.gif", "org.webmproject.webp", "public.avis", "public.heics"].contains(type) {
                throw ConversionError.animated
            }
            let index = CGImageSourceGetPrimaryImageIndex(source)
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else {
                throw ConversionError.cannotRead("无法读取图片尺寸，文件可能损坏。")
            }
            try validateDimensions(width, height)
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: thumbnail ? 160 : max(width, height),
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
                throw ConversionError.cannotRead("无法解码 \(url.lastPathComponent)。")
            }
            try Task.checkCancellation()
            // Only copy photographic metadata. Source dimensions/orientation/HDR data must not leak.
            var metadata: [CFString: Any] = [:]
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary,
                        kCGImagePropertyIPTCDictionary, kCGImagePropertyTIFFDictionary] {
                if let value = properties[key] { metadata[key] = value }
            }
            if var exif = metadata[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif.removeValue(forKey: kCGImagePropertyExifPixelXDimension)
                exif.removeValue(forKey: kCGImagePropertyExifPixelYDimension)
                exif.removeValue(forKey: kCGImagePropertyExifMakerNote)
                metadata[kCGImagePropertyExifDictionary] = exif
            }
            if var tiff = metadata[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff.removeValue(forKey: kCGImagePropertyTIFFOrientation)
                metadata[kCGImagePropertyTIFFDictionary] = tiff
            }
            return Decoded(image: image, metadata: metadata, frames: frames, byteCount: data.count)
        }
        if webp != nil {
            var width: Int32 = 0, height: Int32 = 0
            let pointer = data.withUnsafeBytes { buffer in
                ISWebPDecode(buffer.bindMemory(to: UInt8.self).baseAddress!, data.count, &width, &height)
            }
            guard let pointer else { throw ConversionError.cannotRead("WebP 解码失败。") }
            defer { ISWebPFree(pointer) }
            let pixels = Data(bytes: pointer, count: Int(width) * Int(height) * 4)
            guard let provider = CGDataProvider(data: pixels as CFData),
                  let image = CGImage(width: Int(width), height: Int(height), bitsPerComponent: 8,
                                      bitsPerPixel: 32, bytesPerRow: Int(width) * 4, space: colorSpace,
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
                throw ConversionError.cannotRead("WebP 像素数据无效。")
            }
            let preview: CGImage
            if thumbnail {
                let scale = min(1, 160 / Double(max(image.width, image.height)))
                preview = try rasterize(image, width: max(1, Int(Double(image.width) * scale)),
                                        height: max(1, Int(Double(image.height) * scale)), flatten: false)
            } else { preview = image }
            return Decoded(image: preview, metadata: [:], frames: 1, byteCount: data.count)
        }
        throw ConversionError.cannotRead("不支持的图片或文件损坏：\(url.lastPathComponent)")
    }

    private static func rasterize(_ image: CGImage, width: Int, height: Int, flatten: Bool) throws -> CGImage {
        try Task.checkCancellation()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw ConversionError.cannotEncode("无法分配图片处理内存。")
        }
        context.interpolationQuality = .high
        if flatten { context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: width, height: height)) }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = context.makeImage() else { throw ConversionError.cannotEncode("无法生成图片。") }
        return result
    }

    private static func encode(_ image: CGImage, format: OutputFormat, quality: Double,
                               metadata: [CFString: Any], webPLossless: Bool = false) throws -> Data {
        try Task.checkCancellation()
        if format == .webp {
            guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                          bytesPerRow: image.width * 4, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                  let raw = context.data else { throw ConversionError.cannotEncode("WebP 内存分配失败。") }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let pixels = raw.assumingMemoryBound(to: UInt8.self)
            // libwebp expects straight alpha, CGContext provides premultiplied RGBA.
            for offset in stride(from: 0, to: image.width * image.height * 4, by: 4) {
                let alpha = Int(pixels[offset + 3])
                if alpha > 0 && alpha < 255 {
                    for channel in 0..<3 { pixels[offset + channel] = UInt8(min(255, (Int(pixels[offset + channel]) * 255 + alpha / 2) / alpha)) }
                }
            }
            var output: UnsafeMutablePointer<UInt8>?
            let size = ISWebPEncode(pixels, Int32(image.width), Int32(image.height), Int32(image.width * 4), Float(quality * 100), webPLossless ? 1 : 0, &output)
            guard let output, size > 0 else { throw ConversionError.cannotEncode("WebP 编码失败。") }
            defer { ISWebPFree(output) }
            try Task.checkCancellation()
            return Data(bytes: output, count: size)
        }
        let buffer = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(buffer, format.typeIdentifier as CFString, 1, nil) else {
            throw ConversionError.cannotEncode("无法创建 \(format.rawValue) 编码器。")
        }
        var properties = metadata
        properties[kCGImagePropertyOrientation] = 1
        properties[kCGImagePropertyPixelWidth] = image.width
        properties[kCGImagePropertyPixelHeight] = image.height
        if format.isLossy { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        if format == .tiff {
            var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            tiff[kCGImagePropertyTIFFCompression] = 5
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = image.width
            exif[kCGImagePropertyExifPixelYDimension] = image.height
            properties[kCGImagePropertyExifDictionary] = exif
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ConversionError.cannotEncode("\(format.rawValue) 编码失败，可能是系统限制或图片尺寸不适用。")
        }
        try Task.checkCancellation()
        return buffer as Data
    }

    private static func fit(_ image: CGImage, settings: ConversionSettings,
                            metadata: [CFString: Any]) throws -> (Data, Int, Int) {
        let format = settings.format
        let highQuality = 0.94, lowQuality = settings.minimumQuality
        let lossless = format == .webp && settings.webPMode == .lossless
        func encodeCandidate(_ candidate: CGImage, quality: Double) throws -> Data {
            try encode(candidate, format: format, quality: quality, metadata: metadata, webPLossless: lossless)
        }
        let initial = try encodeCandidate(image, quality: highQuality)
        guard let cap = settings.maximumBytes, initial.count > cap else { return (initial, image.width, image.height) }

        func qualityFit(_ candidate: CGImage, knownHigh: Data? = nil) throws -> Data? {
            let high = try knownHigh ?? encodeCandidate(candidate, quality: highQuality)
            if high.count <= cap { return high }
            if !format.isLossy || lossless { return nil }
            let low = try encodeCandidate(candidate, quality: lowQuality)
            guard low.count <= cap else { return nil }
            var best = low, lower = lowQuality, upper = highQuality
            // Keep the highest tested quality that actually meets the byte limit.
            for _ in 0..<6 {
                let middle = (lower + upper) / 2
                let data = try encodeCandidate(candidate, quality: middle)
                if data.count <= cap { best = data; lower = middle } else { upper = middle }
            }
            return best
        }
        if let qualityResult = try qualityFit(image, knownHigh: initial) {
            return (qualityResult, image.width, image.height)
        }
        guard settings.allowResize else {
            throw ConversionError.tooLarge("无法在保留原分辨率时满足 \(ByteSize.display(cap)) 上限。请提高上限或允许缩小分辨率；未保存超限文件。")
        }
        let longest = max(image.width, image.height)
        guard longest > 1 else { throw ConversionError.tooLarge("即使 1 × 1 图片也超过体积上限，请提高上限或移除拍摄信息。") }
        // Probe smaller resolutions using area/size as a heuristic, not repeated resampling.
        // Every candidate is sampled from the same original raster.
        let minimum = settings.minimumLongestEdge ?? 1
        guard minimum < longest else { throw ConversionError.tooLarge("无法在最低可接受长边 \(minimum) px 与最低质量限制内满足体积上限。未保存图片。") }
        var lastFailing = longest
        var edge = min(longest - 1, max(minimum, Int(Double(longest) * min(0.85, sqrt(Double(cap) / Double(initial.count)) * 0.90))))
        var best: (Data, Int, Int)?
        var bestEdge = 0
        for _ in 0..<28 {
            let scale = Double(edge) / Double(longest)
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            let candidate = try rasterize(image, width: width, height: height, flatten: false)
            if let data = try qualityFit(candidate) { best = (data, width, height); bestEdge = edge; break }
            lastFailing = edge
            if edge == minimum { break }
            edge = max(minimum, Int(Double(edge) * 0.68))
        }
        guard var result = best else {
            throw ConversionError.tooLarge("无法满足 \(ByteSize.display(cap)) 上限，最低尺寸/质量限制或元数据仍过大。请提高上限或调整保护阈值；没有生成超限输出。")
        }
        // Resolution/PNG byte size need not be perfectly monotonic. This search always
        // retains an actually verified candidate, not a predicted byte size.
        var lower = bestEdge + 1, upper = lastFailing - 1
        for _ in 0..<8 {
            guard lower <= upper else { break }
            let middle = (lower + upper) / 2
            let scale = Double(middle) / Double(longest)
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            let candidate = try rasterize(image, width: width, height: height, flatten: false)
            if let data = try qualityFit(candidate) { result = (data, width, height); lower = middle + 1 }
            else { upper = middle - 1 }
        }
        return result
    }

    private static func fitIcon(_ image: CGImage, settings: ConversionSettings) throws -> (Data, Int, Int) {
        // ICO stores a square icon. Fit without stretching or cropping, transparent padding.
        let maximum = min(256, settings.maximumLongestEdge ?? 256)
        let minimum = settings.minimumLongestEdge ?? 1
        let sizes = [256, 128, 64, 48, 32, 16].filter { $0 <= maximum && $0 >= minimum }
        let edges = settings.allowResize ? sizes : Array(sizes.prefix(1))
        guard !edges.isEmpty else { throw ConversionError.invalidSettings("ICO 支持16/32/48/64/128/256像素，请调整尺寸保护范围。") }
        for edge in edges {
            try Task.checkCancellation()
            guard let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8,
                                          bytesPerRow: edge * 4, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
                throw ConversionError.cannotEncode("无法生成图标画布。")
            }
            if settings.flattenTransparency {
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: edge, height: edge))
            }
            let scale = min(Double(edge) / Double(image.width), Double(edge) / Double(image.height))
            let width = Double(image.width) * scale, height = Double(image.height) * scale
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: (Double(edge) - width) / 2, y: (Double(edge) - height) / 2, width: width, height: height))
            guard let icon = context.makeImage() else { throw ConversionError.cannotEncode("图标画布生成失败。") }
            let data = try encode(icon, format: .ico, quality: 1, metadata: [:])
            if settings.maximumBytes == nil || data.count <= settings.maximumBytes! { return (data, edge, edge) }
        }
        throw ConversionError.tooLarge("图标无法满足文件体积上限，请提高上限。")
    }

    private static func save(_ data: Data, stem: String, extension ext: String, directory: URL) throws -> URL {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for suffix in 0..<100_000 {
            let name = suffix == 0 ? "\(stem).\(ext)" : "\(stem)_\(suffix).\(ext)"
            let url = directory.appendingPathComponent(name)
            let descriptor = url.path.withCString { Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH) }
            if descriptor < 0 {
                if errno == EEXIST { continue }
                throw ConversionError.write("无法创建输出文件：\(String(cString: strerror(errno)))")
            }
            var closed = false, completed = false
            defer {
                if !closed { Darwin.close(descriptor) }
                if !completed { url.path.withCString { _ = Darwin.unlink($0) } }
            }
            try data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    try Task.checkCancellation()
                    let length = min(1024 * 1024, bytes.count - offset)
                    let written = Darwin.write(descriptor, bytes.baseAddress!.advanced(by: offset), length)
                    if written < 0 && errno == EINTR { continue }
                    guard written > 0 else { throw ConversionError.write("图片保存失败，磁盘可能已满或目录无写入权限。") }
                    offset += written
                }
            }
            try Task.checkCancellation()
            guard Darwin.close(descriptor) == 0 else { closed = true; throw ConversionError.write("无法完成文件写入。") }
            closed = true
            completed = true
            return url
        }
        throw ConversionError.write("同名输出文件过多，请选择其他输出目录。")
    }
}
