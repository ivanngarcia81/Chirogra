// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ChirograKit",
    defaultLocalization: "es",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "ChirograCore", targets: ["ChirograCore"]),
        .library(name: "ChirograData", targets: ["ChirograData"]),
        .library(name: "ChirograUI", targets: ["ChirograUI"]),
    ],
    dependencies: [
        // 1.5: la ventana de Plaid en el iPhone y el iPad (docs/PLAN-1.5.md). LinkKit es solo de iOS: el Mac abre Plaid
        // en el navegador.
        .package(url: "https://github.com/plaid/plaid-link-ios-spm", from: "7.5.0"),
    ],
    targets: [
        // Dominio puro: dinero, doble partida, impuestos y reportes. Sin SwiftUI ni SwiftData.
        .target(name: "ChirograCore"),
        // Persistencia con SwiftData y servicio de contabilización. Trae la tabla de sales tax por ZIP
        // (`scripts/tasas/generar.py`, docs/DATOS-V5.md).
        .target(name: "ChirograData", dependencies: ["ChirograCore"], resources: [.copy("Resources/sales-tax-zip.json")]),
        // Vistas SwiftUI y sistema de diseño (tokens del canvas de Claude Design).
        .target(
            name: "ChirograUI",
            dependencies: [
                "ChirograCore", "ChirograData",
                .product(name: "LinkKit", package: "plaid-link-ios-spm", condition: .when(platforms: [.iOS])),
            ],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "ChirograCoreTests", dependencies: ["ChirograCore"]),
        .testTarget(name: "ChirograDataTests", dependencies: ["ChirograData"]),
        .testTarget(name: "ChirograUITests", dependencies: ["ChirograUI", "ChirograData"]),
    ]
)
