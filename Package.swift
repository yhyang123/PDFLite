// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PDFLite",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "PDFLite", targets: ["PDFLite"])
    ],
    targets: [
        .executableTarget(
            name: "PDFLite",
            path: "PDFLite"
        )
    ]
)
