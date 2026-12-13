// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "QSLOrganizer",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "QSLOrganizer",
            path: "Sources/QSLOrganizer",
            linkerSettings: [.linkedLibrary("sqlite3")]
        )
    ]
)
