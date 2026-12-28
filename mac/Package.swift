// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pli",
    defaultLocalization: "fr",
    // macOS 14 : la première version avec Observation et l'inspecteur natif de SwiftUI. Voir README.md.
    // iOS 18 : seul le moteur est concerné, l'app iPhone est dans `ios/`.
    platforms: [.macOS(.v14), .iOS(.v18)],
    products: [
        .executable(name: "Pli", targets: ["Pli"]),
        .library(name: "PliKit", targets: ["PliKit"]),
    ],
    targets: [
        // Le moteur ne connaît pas l'interface : il se teste seul.
        .target(
            name: "PliKit",
            resources: [.copy("Demo/files")],
            linkerSettings: [.linkedLibrary("xml2"), .linkedLibrary("sqlite3")]
        ),
        .executableTarget(name: "Pli", dependencies: ["PliKit"], resources: [.copy("Resources/Fonts")]),
        .testTarget(name: "PliKitTests", dependencies: ["PliKit"]),
    ]
)
