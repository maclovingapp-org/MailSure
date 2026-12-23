// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MailSureCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "MailSureCore", targets: ["MailSureCore"]),
    ],
    targets: [
        // The verification engine: syntax, typo suggestions, domain lists, DNS (MX), the SMTP probe, the
        // Reacher-compatible server client, bulk runs, CSV and history. No third-party code.
        .target(name: "MailSureCore"),
        .testTarget(name: "MailSureCoreTests", dependencies: ["MailSureCore"]),
    ]
)
