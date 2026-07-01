// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "AppUninstaller",
  platforms: [
    .macOS(.v13)
  ],
  products: [
    .executable(name: "AppUninstaller", targets: ["AppUninstaller"]),
    .executable(name: "AppUninstallerLogicTests", targets: ["AppUninstallerLogicTests"]),
  ],
  targets: [
    .target(
      name: "AppUninstallerCore",
      path: "Sources/AppUninstallerCore"
    ),
    .executableTarget(
      name: "AppUninstaller",
      dependencies: ["AppUninstallerCore"],
      path: "Sources/AppUninstaller"
    ),
    .executableTarget(
      name: "AppUninstallerLogicTests",
      dependencies: ["AppUninstallerCore"],
      path: "Tests/AppUninstallerTests"
    ),
  ]
)

