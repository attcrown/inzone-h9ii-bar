// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "InzoneBar",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "InzoneBar",
            path: "Sources/InzoneBar",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("ServiceManagement"), .linkedFramework("CoreAudio")]
        )
    ]
)
