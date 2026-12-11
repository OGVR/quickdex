// swift-tools-version: 6.2
import PackageDescription
let package = Package(name: "Quickdex", platforms: [.macOS(.v13)], dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", revision: "edc7e020c9f49437c5bf51032a474306f3635bd8")], targets: [.executableTarget(name: "Quickdex", dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")], swiftSettings: [.swiftLanguageMode(.v5)])])
