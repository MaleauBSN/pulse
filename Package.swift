// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "pulse",
    platforms: [.macOS(.v14)],
    targets: [
        // Les règles et le protocole, sans réseau ni terminal : faciles à tester.
        .target(name: "PulseNoyau"),
        // Le programme : le service et la commande.
        .executableTarget(name: "pulse", dependencies: ["PulseNoyau"]),
        .testTarget(name: "PulseNoyauTests", dependencies: ["PulseNoyau"]),
    ]
)
