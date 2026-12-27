// swift-tools-version: 5.9
import PackageDescription
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let package = Package(
    name: "OneImage",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "OneImage", targets: ["OneImage"])],
    targets: [
        .target(name: "CWebP", publicHeadersPath: "include", linkerSettings: [
            .unsafeFlags(["\(root)/Vendor/WebP/libwebp.a", "\(root)/Vendor/WebP/libsharpyuv.a"])
        ]),
        .target(name: "OneImageCore", dependencies: ["CWebP"], linkerSettings: [
            .linkedFramework("ImageIO"), .linkedFramework("CoreGraphics"), .linkedFramework("UniformTypeIdentifiers")
        ]),
        .executableTarget(name: "OneImage", dependencies: ["OneImageCore"], linkerSettings: [
            .linkedFramework("SwiftUI"), .linkedFramework("AppKit")
        ]),
        .testTarget(name: "OneImageCoreTests", dependencies: ["OneImageCore"]),
        .testTarget(name: "OneImageAppTests", dependencies: ["OneImage", "OneImageCore"])
    ]
)
