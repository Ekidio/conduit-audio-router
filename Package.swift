// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "SysAU",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "SysAU",
            path: "Sources/SysAU",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudioKit"),
            ]
        )
    ]
)
