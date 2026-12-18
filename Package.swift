// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeusMacs",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MeusMacs", targets: ["MeusMacs"]),
        .executable(name: "MeusMacsAgent", targets: ["MeusMacsAgent"]),
    ],
    targets: [
        .target(
            name: "MeusMacsCore",
            path: "Sources/MeusMacsCore",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "MeusMacs",
            dependencies: ["MeusMacsCore"],
            path: "Sources/MeusMacs"
        ),
        .executableTarget(
            name: "MeusMacsAgent",
            dependencies: ["MeusMacsCore"],
            path: "Sources/MeusMacsAgent",
            linkerSettings: [
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
    ]
)
