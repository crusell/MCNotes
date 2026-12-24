// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MCNotes",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "MCNotesCore", targets: ["MCNotesCore"]),
        .executable(name: "mcnotes", targets: ["mcnotes"]),
    ],
    targets: [
        .target(name: "MCNotesCore", resources: [.copy("Resources/nmp.mlmodelc")]),
        .executableTarget(name: "mcnotes", dependencies: ["MCNotesCore"]),
        .testTarget(name: "MCNotesCoreTests", dependencies: ["MCNotesCore"]),
    ]
)
