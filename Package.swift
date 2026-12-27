// swift-tools-version: 5.9
import PackageDescription
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let package = Package(
    name: "ImageShift",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "ImageShift", targets: ["ImageShift"])],
    targets: [
        .target(name: "CWebP", publicHeadersPath: "include", linkerSettings: [
            .unsafeFlags(["\(root)/Vendor/WebP/libwebp.a", "\(root)/Vendor/WebP/libsharpyuv.a"])
        ]),
        .target(name: "ImageShiftCore", dependencies: ["CWebP"], linkerSettings: [
            .linkedFramework("ImageIO"), .linkedFramework("CoreGraphics"), .linkedFramework("UniformTypeIdentifiers")
        ]),
        .executableTarget(name: "ImageShift", dependencies: ["ImageShiftCore"], linkerSettings: [
            .linkedFramework("SwiftUI"), .linkedFramework("AppKit")
        ]),
        .testTarget(name: "ImageShiftCoreTests", dependencies: ["ImageShiftCore"]),
        .testTarget(name: "ImageShiftAppTests", dependencies: ["ImageShift", "ImageShiftCore"])
    ]
)
