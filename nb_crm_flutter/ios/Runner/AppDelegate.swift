import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var apnsResult: FlutterResult?
  private var pendingToken: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    UNUserNotificationCenter.current().delegate = self

    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    setupApnsChannel()
    return launched
  }

  private func setupApnsChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else {
      // Retry once after first frame when root VC is attached.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        self?.setupApnsChannel()
      }
      return
    }
    let channel = FlutterMethodChannel(name: "nb_crm/apns", binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      if call.method == "requestToken" {
        self.requestApnsToken(result: result)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func requestApnsToken(result: @escaping FlutterResult) {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
      DispatchQueue.main.async {
        if !granted {
          result(nil)
          return
        }
        if let token = self.pendingToken {
          result(token)
          return
        }
        self.apnsResult = result
        UIApplication.shared.registerForRemoteNotifications()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
          if let pending = self.apnsResult {
            self.apnsResult = nil
            pending(self.pendingToken)
          }
        }
      }
    }
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
    pendingToken = token
    if let result = apnsResult {
      apnsResult = nil
      result(token)
    }
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  override func application(
    _ application: UIApplication,
    didFailToRegisterForRemoteNotificationsWithError error: Error
  ) {
    if let result = apnsResult {
      apnsResult = nil
      result(FlutterError(code: "apns_failed", message: error.localizedDescription, details: nil))
    }
    super.application(application, didFailToRegisterForRemoteNotificationsWithError: error)
  }
}
