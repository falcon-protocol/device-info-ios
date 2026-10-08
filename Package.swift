// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "device-info-ios",
    // iOS 14 matches the Falcon iOS SDK's minimum. macOS only so that `swift test` runs the
    // platform-independent rules on a Mac; the iOS provider is compiled for iOS (iPhone, iPad) and Mac Catalyst.
    platforms: [.iOS(.v14), .macOS(.v12)],
    products: [
        .library(name: "DeviceInfoKit", targets: ["DeviceInfoKit"])
    ],
    targets: [
        .target(
            name: "DeviceInfoKit",
            path: "Sources/DeviceInfoKit",
            // The SDK's privacy manifest, bundled into every app that links the library.
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(name: "DeviceInfoKitTests", dependencies: ["DeviceInfoKit"], path: "Tests/DeviceInfoKitTests")
    ],
    swiftLanguageVersions: [.v5]
)
