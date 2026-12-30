import Cocoa
import FlutterMacOS
import Security

class MainFlutterWindow: NSWindow {
  private var secretChannel: FlutterMethodChannel?

  private let secretQuery: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "dev.sambung.sambung",
    kSecAttrAccount: "kunci-brankas",
  ]

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "sambung/kunci",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleSecretCall(call, result: result)
    }
    self.secretChannel = channel

    super.awakeFromNib()
  }

  private func handleSecretCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "exists":
      var query = secretQuery
      query[kSecMatchLimit] = kSecMatchLimitOne
      let status = SecItemCopyMatching(query as CFDictionary, nil)
      switch status {
      case errSecSuccess:
        result(true)
      case errSecItemNotFound:
        result(false)
      default:
        result(keychainError(status))
      }

    case "read":
      var query = secretQuery
      query[kSecReturnData] = true
      query[kSecMatchLimit] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &item)
      if status == errSecItemNotFound {
        result(nil)
        return
      }
      guard status == errSecSuccess else {
        result(keychainError(status))
        return
      }
      guard let data = item as? Data,
            let text = String(data: data, encoding: .utf8) else {
        result(FlutterError(
          code: "rusak",
          message: "Data kunci di Keychain tidak valid.",
          details: nil
        ))
        return
      }
      result(text)

    case "write":
      guard let args = call.arguments as? [String: Any],
            let value = args["value"] as? String,
            let data = value.data(using: .utf8) else {
        result(FlutterError(
          code: "tidak_tersedia",
          message: "Nilai tidak valid.",
          details: nil
        ))
        return
      }
      let deleteStatus = SecItemDelete(secretQuery as CFDictionary)
      if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
        result(keychainError(deleteStatus))
        return
      }
      var item = secretQuery
      item[kSecAttrLabel] = "Sambung: vault key"
      item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      item[kSecValueData] = data
      let addStatus = SecItemAdd(item as CFDictionary, nil)
      if addStatus == errSecSuccess {
        result(nil)
      } else {
        result(keychainError(addStatus))
      }

    case "clear":
      let status = SecItemDelete(secretQuery as CFDictionary)
      if status == errSecSuccess || status == errSecItemNotFound {
        result(nil)
      } else {
        result(keychainError(status))
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func keychainError(_ status: OSStatus) -> FlutterError {
    let code = status == errSecUserCanceled ? "batal" : "tidak_tersedia"
    let message = SecCopyErrorMessageString(status, nil) as String?
      ?? "Keychain error \(status)"
    return FlutterError(code: code, message: message, details: nil)
  }
}
