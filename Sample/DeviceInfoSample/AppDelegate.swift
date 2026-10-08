import DeviceInfoKit
import UIKit

/// One collector per process, shared by every screen (rotation and new scenes reuse it).
enum SharedCollector {
    static let instance = DeviceInfoCollector(provider: IOSDeviceInfoProvider())
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        // Start the first collection as early as possible, as an app should before its first ad request.
        SharedCollector.instance.refresh()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }
}
