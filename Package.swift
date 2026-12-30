// swift-tools-version: 6.0

import PackageDescription

// Built by build.sh, together with the generated sources of HeadphonesCore and
// HeadphonesFFI.
let library = "\(Context.packageDirectory)/target/release/libheadphones_ffi.a"

let package = Package(
    name: "Headphones",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "HeadphonesApp", dependencies: ["HeadphonesCore"]),
        .target(
            name: "HeadphonesCore",
            dependencies: ["HeadphonesFFI"],
            linkerSettings: [
                .unsafeFlags([library]),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("IOBluetooth"),
                .linkedLibrary("iconv"),
            ]
        ),
        .systemLibrary(name: "HeadphonesFFI"),
        .testTarget(name: "HeadphonesAppTests", dependencies: ["HeadphonesApp"]),
    ]
)
