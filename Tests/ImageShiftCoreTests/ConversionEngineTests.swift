import XCTest
import Foundation
import CoreGraphics
import ImageIO
@testable import ImageShiftCore

final class ConversionEngineTests: XCTestCase {
    private var directory: URL!
    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        if let directory { try FileManager.default.removeItem(at: directory) }
    }
    private func fixture(name: String = "source.png", width: Int = 320, height: Int = 240,
                         noise: Bool = false, alpha: UInt8 = 255, metadata: [CFString: Any] = [:]) throws -> URL {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var seed: UInt32 = 42
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            for channel in 0..<3 {
                seed = seed &* 1664525 &+ 1013904223
                pixels[offset + channel] = noise ? UInt8(truncatingIfNeeded: seed >> 24) : [220, 100, 40][channel]
            }
            pixels[offset + 3] = alpha
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let url = directory.appendingPathComponent(name)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
    private func settings(_ format: OutputFormat, cap: Int? = nil, resize: Bool = true) -> ConversionSettings {
        var settings = ConversionSettings()
        settings.format = format
        settings.maximumBytes = cap
        settings.allowResize = resize
        return settings
    }
    func testAvailableFormatsRoundTrip() throws {
        let input = try fixture()
        for format in OutputFormat.allCases where format.isAvailable {
            let result = try ConversionEngine.convert(input, settings: settings(format))
            XCTAssertTrue(FileManager.default.fileExists(atPath: result.output.path), format.rawValue)
            XCTAssertGreaterThan(result.byteCount, 0)
            let info = try ConversionEngine.inspect(result.output)
            XCTAssertEqual(info.width, format == .ico ? 256 : 320, format.rawValue)
            XCTAssertEqual(info.height, format == .ico ? 256 : 240, format.rawValue)
            let source = CGImageSourceCreateWithURL(result.output as CFURL, nil)!
            XCTAssertEqual(CGImageSourceGetType(source) as String?, format.typeIdentifier, format.rawValue)
            print("ROUNDTRIP \(format.rawValue): \(result.byteCount) bytes")
        }
    }
    func testPNGLimitsAndAspectRatio() throws {
        let input = try fixture(width: 1024, height: 768, noise: true)
        let unlimited = try ConversionEngine.convert(input, settings: settings(.png))
        XCTAssertGreaterThan(unlimited.byteCount, 1_000_000)
        for cap in [1_000_000, 500_000, 20_000] {
            let result = try ConversionEngine.convert(input, settings: settings(.png, cap: cap))
            XCTAssertLessThanOrEqual(result.byteCount, cap)
            XCTAssertLessThan(result.width, 1024)
            XCTAssertEqual(Double(result.width) / Double(result.height), 4.0 / 3.0, accuracy: 0.02)
            XCTAssertEqual(try Data(contentsOf: result.output).count, result.byteCount)
            print("PNG CAP \(cap): \(result.byteCount), \(result.width)x\(result.height)")
        }
    }
    func testLossyLimits() throws {
        let input = try fixture(width: 640, height: 480, noise: true)
        for format in [OutputFormat.jpeg, .webp] {
            let result = try ConversionEngine.convert(input, settings: settings(format, cap: 40_000))
            XCTAssertLessThanOrEqual(result.byteCount, 40_000)
            XCTAssertGreaterThan(result.width, 0)
        }
    }
    func testNoResizeAndImpossibleLimitFailWithoutFiles() throws {
        let input = try fixture(width: 256, height: 128, noise: true)
        XCTAssertThrowsError(try ConversionEngine.convert(input, settings: settings(.png, cap: 300, resize: false)))
        XCTAssertThrowsError(try ConversionEngine.convert(input, settings: settings(.png, cap: 1)))
        let outputs = directory.appendingPathComponent("Converted")
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputs.path))
    }
    func testOriginalAndExistingOutputProtected() throws {
        let input = try fixture()
        let original = try Data(contentsOf: input)
        var config = settings(.png)
        config.destination = .besideOriginal
        let first = try ConversionEngine.convert(input, settings: config)
        XCTAssertEqual(first.output.lastPathComponent, "source_1.png")
        let firstBytes = try Data(contentsOf: first.output)
        let second = try ConversionEngine.convert(input, settings: config)
        XCTAssertEqual(second.output.lastPathComponent, "source_2.png")
        XCTAssertEqual(try Data(contentsOf: input), original)
        XCTAssertEqual(try Data(contentsOf: first.output), firstBytes)
    }
    func testMetadataPrivacyAndOrientation() throws {
        let input = try fixture(width: 120, height: 80, metadata: [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:11:30 10:00:00"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 30.0, kCGImagePropertyGPSLatitudeRef: "N"]
        ])
        let info = try ConversionEngine.inspect(input)
        XCTAssertEqual(info.width, 80)
        XCTAssertEqual(info.height, 120)
        let stripped = try ConversionEngine.convert(input, settings: settings(.jpeg))
        let strippedSource = CGImageSourceCreateWithURL(stripped.output as CFURL, nil)!
        let strippedProps = CGImageSourceCopyPropertiesAtIndex(strippedSource, 0, nil) as! [CFString: Any]
        XCTAssertNil(strippedProps[kCGImagePropertyGPSDictionary])
        let noPrivateDate = (strippedProps[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal]
        XCTAssertNil(noPrivateDate)
        XCTAssertEqual(stripped.width, 80)
        XCTAssertEqual(stripped.height, 120)
        var config = settings(.jpeg)
        config.keepMetadata = true
        let kept = try ConversionEngine.convert(input, settings: config)
        let keptSource = CGImageSourceCreateWithURL(kept.output as CFURL, nil)!
        let keptProps = CGImageSourceCopyPropertiesAtIndex(keptSource, 0, nil) as! [CFString: Any]
        XCTAssertNotNil(keptProps[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(keptProps[kCGImagePropertyOrientation] as? Int ?? 1, 1)
    }
    func testWebPTransparencyAndRoundTripToPNG() throws {
        let input = try fixture(alpha: 100)
        let webp = try ConversionEngine.convert(input, settings: settings(.webp))
        let png = try ConversionEngine.convert(webp.output, settings: settings(.png))
        let source = CGImageSourceCreateWithURL(png.output as CFURL, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        var pixels = [UInt8](repeating: 0, count: 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress!, width: 1, height: 1, bitsPerComponent: 8,
                                    bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        XCTAssertEqual(Int(pixels[3]), 100, accuracy: 2)
    }
    func testAnimatedGIFRejected() throws {
        let input = try fixture()
        let source = CGImageSourceCreateWithURL(input as CFURL, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let url = directory.appendingPathComponent("animated.gif")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, 2, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        XCTAssertThrowsError(try ConversionEngine.inspect(url))
        XCTAssertThrowsError(try ConversionEngine.convert(url, settings: settings(.png)))
    }
    func testCorruptInputAndInvalidDestination() throws {
        let broken = directory.appendingPathComponent("broken.heic")
        try Data("not an image".utf8).write(to: broken)
        XCTAssertThrowsError(try ConversionEngine.inspect(broken))
        XCTAssertThrowsError(try ConversionEngine.convert(broken, settings: settings(.png)))
        let input = try fixture()
        var config = settings(.png)
        config.destination = .customFolder
        XCTAssertThrowsError(try ConversionEngine.convert(input, settings: config))
    }
    func testCancellationBeforeConversionCreatesNoOutput() async throws {
        let input = try fixture()
        let task = Task.detached {
            while !Task.isCancelled { await Task.yield() }
            return try ConversionEngine.convert(input, settings: self.settings(.png))
        }
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("Converted").path))
    }
    func testLongestEdgeAndMinimumProtection() throws {
        let input = try fixture(width: 640, height: 480, noise: true)
        var config = settings(.png)
        config.maximumLongestEdge = 320
        config.minimumLongestEdge = 200
        let resized = try ConversionEngine.convert(input, settings: config)
        XCTAssertEqual(resized.width, 320)
        XCTAssertEqual(resized.height, 240)
        XCTAssertEqual(resized.originalWidth, 640)
        XCTAssertEqual(resized.originalByteCount, try Data(contentsOf: input).count)
        config.maximumLongestEdge = 100
        XCTAssertThrowsError(try ConversionEngine.prepare(input, settings: config))
        config.maximumLongestEdge = nil
        config.minimumLongestEdge = 800
        XCTAssertThrowsError(try ConversionEngine.prepare(input, settings: config))
        config.minimumLongestEdge = 400
        config.maximumBytes = 2000
        XCTAssertThrowsError(try ConversionEngine.prepare(input, settings: config))
    }
    func testPreparationDoesNotWriteFilesAndMatchesOutput() throws {
        let input = try fixture(width: 640, height: 480, noise: true)
        let config = settings(.png, cap: 40_000)
        let prepared = try ConversionEngine.prepare(input, settings: config)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("Converted").path))
        let preview = try ConversionEngine.previewImage(prepared.data, longestEdge: 100)
        XCTAssertLessThanOrEqual(max(preview.width, preview.height), 100)
        let output = try ConversionEngine.convert(input, settings: config)
        XCTAssertEqual(prepared.data, try Data(contentsOf: output.output))
        XCTAssertEqual(prepared.width, output.width)
        XCTAssertEqual(prepared.height, output.height)
    }
    private func rgba(_ image: CGImage) -> Data {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                    bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return Data(pixels)
    }
    func testWebPLosslessPreservesPixelsAndHonorsLimits() throws {
        let input = try fixture(noise: true)
        var config = settings(.webp)
        config.webPMode = .lossless
        let result = try ConversionEngine.convert(input, settings: config)
        let before = try ConversionEngine.previewImage(input)
        let after = try ConversionEngine.previewImage(result.output)
        XCTAssertEqual(rgba(before), rgba(after))
        let data = try Data(contentsOf: result.output)
        XCTAssertNotNil(data.range(of: Data("VP8L".utf8)))
        config.maximumBytes = 20_000
        let reduced = try ConversionEngine.convert(input, settings: config)
        XCTAssertLessThanOrEqual(reduced.byteCount, 20_000)
        config.allowResize = false
        XCTAssertThrowsError(try ConversionEngine.prepare(input, settings: config))
    }
    func testQualityFloorValidationAndActualCapabilityProbe() throws {
        let input = try fixture(noise: true)
        var config = settings(.jpeg, cap: 5_000, resize: false)
        config.minimumQuality = 0.94
        XCTAssertThrowsError(try ConversionEngine.prepare(input, settings: config))
        config.minimumQuality = .nan
        XCTAssertThrowsError(try ConversionEngine.prepare(input, settings: config))
        let capability = ConversionEngine.probeFormats()
        XCTAssertEqual(capability.count, OutputFormat.allCases.count)
        XCTAssertTrue(capability[.png] == true)
        XCTAssertTrue(capability[.webp] == true)
    }
    func testFormatMatrixToCommonOutputs() throws {
        let input = try fixture(width: 192, height: 128, noise: true)
        for sourceFormat in OutputFormat.allCases where sourceFormat.isAvailable {
            let intermediate = try ConversionEngine.convert(input, settings: settings(sourceFormat))
            for target in [OutputFormat.png, .jpeg, .webp] {
                let result = try ConversionEngine.convert(intermediate.output, settings: settings(target, cap: 50_000))
                XCTAssertLessThanOrEqual(result.byteCount, 50_000)
                let read = try ConversionEngine.inspect(result.output)
                XCTAssertEqual(read.width, result.width)
                XCTAssertEqual(read.height, result.height)
            }
        }
    }
    func testIconWhitePaddingAndAnimatedPNGRejected() throws {
        let input = try fixture(width: 96, height: 48)
        var config = settings(.ico)
        config.flattenTransparency = true
        let icon = try ConversionEngine.convert(input, settings: config)
        let pixels = rgba(try ConversionEngine.previewImage(icon.output))
        XCTAssertEqual(pixels[3], 255)
        let image = try ConversionEngine.previewImage(input)
        let url = directory.appendingPathComponent("animated.png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 2, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationAddImage(destination, image, nil)
        if CGImageDestinationFinalize(destination) {
            let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
            if CGImageSourceGetCount(source) > 1 { XCTAssertThrowsError(try ConversionEngine.inspect(url)) }
        }
    }

    func testConcurrentOutputNamesDoNotCollide() async throws {
        let input = try fixture()
        let config = settings(.png)
        let outputs = try await withThrowingTaskGroup(of: ConversionResult.self) { group in
            for _ in 0..<3 { group.addTask { try ConversionEngine.convert(input, settings: config) } }
            var results = [URL]()
            for try await result in group { results.append(result.output) }
            return results
        }
        XCTAssertEqual(Set(outputs).count, 3)
    }
}
