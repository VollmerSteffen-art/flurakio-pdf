// swift-tools-version:5.9
// Flurakio PDF – a free, open source PDF editor for macOS.
// Runs 100 % offline and uses only Apple frameworks (SwiftUI, PDFKit, Vision, AppKit).
// Build the finished app with: ./scripts/build_app.sh

import PackageDescription

let package = Package(
    name: "FlurakioPDF",
    platforms: [.macOS(.v14)],
    targets: [
        // Everything that touches PDF content: geometry, rendering, export, redaction, OCR.
        // No UI code here, so it can be tested on its own.
        .target(
            name: "FlurakioPDFCore",
            path: "Sources/FlurakioPDFCore"
        ),
        // The SwiftUI app (windows, sidebar, inspector, sheets).
        .executableTarget(
            name: "FlurakioPDF",
            dependencies: ["FlurakioPDFCore"],
            path: "Sources/FlurakioPDF"
        ),
        .testTarget(
            name: "FlurakioPDFCoreTests",
            dependencies: ["FlurakioPDFCore"],
            path: "Tests/FlurakioPDFCoreTests"
        )
    ]
)
