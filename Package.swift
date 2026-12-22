// swift-tools-version: 6.4

import PackageDescription

let package = Package(
  name: "Vivace",
  platforms: [.macOS(.v15)],
  products: [
    .library(
      name: "Vivid",
      targets: ["Vivid"]
    ),
    .library(
      name: "Vivace",
      targets: ["Vivace"]
    ),
  ],
  targets: [
    .executableTarget(name: "VivaceBenchmarks", dependencies: ["Vivace", "Vivid"]),
    .target(
      name: "Vivid",
      swiftSettings: [
        .enableUpcomingFeature("ApproachableConcurrency")
      ]
    ),
    .target(
      name: "Vivace",
      dependencies: ["Vivid"],
      swiftSettings: [
        .enableUpcomingFeature("ApproachableConcurrency")
      ]
    ),
    .testTarget(
      name: "VividTests",
      dependencies: ["Vivid"],
      swiftSettings: [
        .enableUpcomingFeature("ApproachableConcurrency")
      ]
    ),
    .testTarget(
      name: "VivaceTests",
      dependencies: ["Vivace", "Vivid"],
      exclude: ["Snapshots"],
      swiftSettings: [
        .enableUpcomingFeature("ApproachableConcurrency")
      ]
    ),
  ]
)
