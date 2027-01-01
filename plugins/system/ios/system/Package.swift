// swift-tools-version: 5.9

import PackageDescription

let package = Package(
  name: "system",
  platforms: [.iOS("15.0")],
  products: [.library(name: "system", targets: ["system"])],
  dependencies: [.package(name: "FlutterFramework", path: "../FlutterFramework")],
  targets: [
    .target(
      name: "system",
      dependencies: [.product(name: "FlutterFramework", package: "FlutterFramework")]
    )
  ]
)
