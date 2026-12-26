// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sigla",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SiglaCore", targets: ["SiglaCore"]),
        .executable(name: "Sigla", targets: ["Sigla"])
    ],
    targets: [
        .target(
            name: "SiglaCore",
            path: "Sources/SiglaCore"
        ),
        .executableTarget(
            name: "Sigla",
            dependencies: ["SiglaCore"],
            path: "Sources/Sigla",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("WebKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "SiglaCoreTests",
            dependencies: ["SiglaCore"],
            path: "Tests/SiglaCoreTests"
        )
    ]
)
