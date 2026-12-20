// swift-tools-version: 6.0
// Local (Teon) addition: a stand-in for Xcode's PreviewsMacros compiler plugin, which the
// Command Line Tools don't ship. Every #Preview / @Previewable expands to nothing, so
// SwiftPM can build sources (ours and our dependencies') that declare previews.
// Loaded by scripts/build-spm-app.sh with -load-plugin-executable.
import PackageDescription

let package = Package(
    name: "PreviewsMacrosStub",
    platforms: [.macOS(.v13)],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "603.0.2")],
    targets: [
        .executableTarget(
            name: "PreviewsMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ]
        ),
    ]
)
