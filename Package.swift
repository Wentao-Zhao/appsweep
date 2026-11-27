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
    .binaryTarget(
      name: "Sparkle",
      url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
      checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
    ),
    .target(
      name: "AppUninstallerCore",
      path: "Sources/AppUninstallerCore"
    ),
    .executableTarget(
      name: "AppUninstaller",
      dependencies: ["AppUninstallerCore", "Sparkle"],
      path: "Sources/AppUninstaller",
      linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
    ),
    .executableTarget(
      name: "AppUninstallerLogicTests",
      dependencies: ["AppUninstallerCore"],
      path: "Tests/AppUninstallerTests"
    ),
  ]
)

