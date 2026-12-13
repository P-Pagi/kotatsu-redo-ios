// swift-tools-version: 5.10
import PackageDescription

let package = Package(
	name: "Kotatsu",
	defaultLocalization: "en",
	platforms: [
		.iOS(.v17)
	],
	products: [
		.library(name: "KotatsuCore", targets: ["KotatsuCore"]),
		.library(name: "KotatsuDatabase", targets: ["KotatsuDatabase"]),
		.library(name: "KotatsuNetwork", targets: ["KotatsuNetwork"]),
		.library(name: "KotatsuStorage", targets: ["KotatsuStorage"]),
		.library(name: "KotatsuParsers", targets: ["KotatsuParsers"]),
		.library(name: "KotatsuReader", targets: ["KotatsuReader"]),
		.library(name: "KotatsuIntegrations", targets: ["KotatsuIntegrations"]),
		.library(name: "KotatsuFeatures", targets: ["KotatsuFeatures"]),
	],
	dependencies: [
		.package(url: "https://github.com/groue/GRDB.swift.git", from: "6.29.3"),
		.package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.7.5"),
		.package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
	],
	targets: [
		.target(
			name: "KotatsuCore",
			dependencies: []
		),
		.target(
			name: "KotatsuDatabase",
			dependencies: [
				"KotatsuCore",
				.product(name: "GRDB", package: "GRDB.swift"),
			]
		),
		.target(
			name: "KotatsuNetwork",
			dependencies: [
				"KotatsuCore",
			]
		),
		.target(
			name: "KotatsuStorage",
			dependencies: [
				"KotatsuCore",
				"KotatsuDatabase",
				"KotatsuNetwork",
				"KotatsuParsers",
				.product(name: "ZIPFoundation", package: "ZIPFoundation"),
			]
		),
		.target(
			name: "KotatsuParsers",
			dependencies: [
				"KotatsuCore",
				"KotatsuDatabase",
				"KotatsuNetwork",
				.product(name: "SwiftSoup", package: "SwiftSoup"),
			]
		),
		.target(
			name: "KotatsuReader",
			dependencies: [
				"KotatsuCore",
				"KotatsuDatabase",
				"KotatsuNetwork",
				"KotatsuStorage",
				"KotatsuParsers",
				.product(name: "GRDB", package: "GRDB.swift"),
				.product(name: "ZIPFoundation", package: "ZIPFoundation"),
				.product(name: "SwiftSoup", package: "SwiftSoup"),
			]
		),
		.target(
			name: "KotatsuIntegrations",
			dependencies: [
				"KotatsuCore",
				"KotatsuDatabase",
				"KotatsuNetwork",
				"KotatsuStorage",
				.product(name: "ZIPFoundation", package: "ZIPFoundation"),
			]
		),
		.target(
			name: "KotatsuFeatures",
			dependencies: [
				"KotatsuCore",
				"KotatsuDatabase",
				"KotatsuNetwork",
				"KotatsuStorage",
				"KotatsuParsers",
				"KotatsuReader",
				"KotatsuIntegrations",
			]
		),
		.testTarget(
			name: "KotatsuCoreTests",
			dependencies: ["KotatsuCore"]
		),
		.testTarget(
			name: "KotatsuDatabaseTests",
			dependencies: [
				"KotatsuDatabase",
				"KotatsuCore",
				.product(name: "GRDB", package: "GRDB.swift"),
			]
		),
		.testTarget(
			name: "KotatsuNetworkTests",
			dependencies: ["KotatsuNetwork", "KotatsuCore"]
		),
		.testTarget(
			name: "KotatsuParsersTests",
			dependencies: ["KotatsuParsers", "KotatsuReader", "KotatsuNetwork", "KotatsuDatabase", "KotatsuCore"]
		),
		.testTarget(
			name: "KotatsuFeaturesTests",
			dependencies: [
				"KotatsuFeatures",
				"KotatsuReader",
				"KotatsuStorage",
				"KotatsuDatabase",
				"KotatsuParsers",
				"KotatsuNetwork",
				"KotatsuCore",
				"KotatsuIntegrations",
				.product(name: "ZIPFoundation", package: "ZIPFoundation"),
			]
		),
	]
)
