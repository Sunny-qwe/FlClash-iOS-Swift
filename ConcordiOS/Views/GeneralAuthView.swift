import SwiftUI

// MARK: - Authentication secret helper
// (FlClash: lib/common/string.dart generateRandomSecret)
//
// v0.2.249 (S-N1): this file used to hold the 鉴权与控制器
// sub-page (GeneralAuthView). The page is deleted — it duplicated
// the General page rows (upstream general.dart:119-186 has them
// inline, and Swift already inlines them in SettingsView). The
// only thing left is the random-secret generator SettingsView
// still calls when it auto-generates an auth account/password or
// an external-controller secret.
//
// Storage note (kept from the old page header): UserDefaults,
// with the rest of the settings — there is no Keychain helper in
// the app, so the password is stored in the clear. Do not reuse a
// password that protects anything else.

// v0.2.249 (S-N1): the 鉴权与控制器 page itself is deleted —
// it duplicated the General page rows (upstream general.dart
// has them inline, and Swift already inlines them in
// SettingsView). What remains is only the random-secret
// helper SettingsView still calls — hence the enum namespace,
// not a View.
enum GeneralAuthView {

    /// FlClash common/string.dart generateRandomSecret: [a-zA-Z0-9].
    static func randomSecret(length: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<length).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }
}
