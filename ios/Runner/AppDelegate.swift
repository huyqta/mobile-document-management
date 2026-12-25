import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "pocket_toolkit/clipboard",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler(ClipboardBridge.handle)
  }
}

enum ClipboardBridge {
  /// Màn hình hiện tại có dữ liệu nhạy cảm; SceneDelegate dùng để che lại.
  static var secureScreen = false

  /// Quy ước chung của các trình quản lý mật khẩu để đánh dấu nội dung kín.
  private static let concealed = "org.nspasteboard.ConcealedType"

  static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let board = UIPasteboard.general
    switch call.method {
    case "read":
      // hasStrings không kích hoạt hộp thoại xin quyền dán; .string thì có.
      guard board.hasStrings, let text = board.string else { return result(nil) }
      result(["text": text, "sensitive": board.contains(pasteboardTypes: [concealed])])

    case "changeToken":
      result(String(board.changeCount))

    case "write":
      guard let args = call.arguments as? [String: Any], let text = args["text"] as? String else {
        return result(FlutterError(code: "clipboard", message: "Thiếu nội dung", details: nil))
      }
      if args["sensitive"] as? Bool == true {
        let seconds = args["expireSeconds"] as? Int ?? 60
        // localOnly: không đồng bộ sang máy khác qua Universal Clipboard.
        board.setItems(
          [[UTType.utf8PlainText.identifier: text, concealed: Data()]],
          options: [
            .localOnly: true,
            .expirationDate: Date().addingTimeInterval(TimeInterval(seconds)),
          ])
      } else {
        board.string = text
      }
      result(nil)

    case "clear":
      board.items = []
      result(nil)

    case "setSecure":
      secureScreen = call.arguments as? Bool ?? false
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
