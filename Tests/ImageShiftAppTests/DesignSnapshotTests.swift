import XCTest
import AppKit
import SwiftUI
import ImageIO
import ImageShiftCore
@testable import ImageShift

/// Renders the real SwiftUI hierarchy at the design稿's window size so the
/// native result can be compared against docs/design/design-wireframe.html.
@MainActor
final class DesignSnapshotTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        _ = NSApplication.shared
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ImageShiftSnapshot-\(UUID())")
    }

    override func tearDown() async throws {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    private func fixture(_ name: String, width: CGFloat = 96, height: CGFloat = 64) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            NSColor.systemTeal.setFill(); rect.fill(); return true
        }
        var rect = NSRect(x: 0, y: 0, width: width, height: height)
        let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
        let url = directory.appendingPathComponent(name)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func waitUntil(_ predicate: @escaping @MainActor () -> Bool) async throws {
        let start = ContinuousClock.now
        while !predicate() {
            if ContinuousClock.now - start > .seconds(20) { XCTFail("Operation did not finish"); return }
            await Task.yield()
        }
    }

    private func render<V: View>(_ view: V, size: CGSize, named name: String) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)
        XCTAssertNotNil(bitmap)
        if let bitmap {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            // The captured rep carries the display profile; redraw into sRGB so the
            // PNG can be compared against the design稿's sRGB CSS colors.
            if let source = bitmap.cgImage,
               let space = CGColorSpace(name: CGColorSpace.sRGB),
               let context = CGContext(
                   data: nil, width: source.width, height: source.height,
                   bitsPerComponent: 8, bytesPerRow: 0, space: space,
                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ) {
                context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
                if let converted = context.makeImage(),
                   let data = NSBitmapImageRep(cgImage: converted).representation(using: .png, properties: [:]) {
                    try data.write(to: URL(fileURLWithPath: "/tmp/imageshift-design-\(name).png"))
                }
            }
        }
    }

    func testDesignSnapshots() async throws {
        let model = AppModel(store: nil, probeCapabilities: false)
        model.settingsPresented = true
        model.importImages([try fixture("IMG_2048.png"), try fixture("界面截图.png", width: 120, height: 80)])
        try await waitUntil { !model.isImporting }
        let size = CGSize(width: 1184, height: 792)
        for tab in SettingsTab.allCases {
            try render(ContentView(model: model, initialTab: tab), size: size, named: tab.rawValue)
        }
        model.settingsPresented = false
        try render(ContentView(model: model, initialTab: .output), size: size, named: "collapsed")
        model.settingsPresented = true
        model.format = .webp
        model.sizePreset = .custom
        model.maximumEdgeEnabled = true
        model.minimumEdgeEnabled = true
        try render(ContentView(model: model, initialTab: .output), size: size, named: "webp")
        try render(
            ZStack {
                Color(hex: 0x1D3045).opacity(0.3)
                AppSettingsDialog(model: model, onClose: {}, onManagePresets: {}, onReset: {})
            },
            size: size,
            named: "appsettings"
        )
        // Minimum supported window: the sidebar keeps its width, the queue reflows.
        try render(ContentView(model: model, initialTab: .output), size: CGSize(width: 1000, height: 720), named: "narrow")
    }
}
