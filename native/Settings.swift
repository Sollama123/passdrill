import Foundation

/// Non-sensitive preferences. Nothing about a password, an attempt or progress
/// is ever written. Keys from 1.x keep their names; unused ones are left alone.
struct AppSettings: Equatable {
    enum Mode: Int, CaseIterable { case passphrase, random, own }

    var mode = Mode.passphrase
    var words = 6
    var policy = PasswordPolicy()
    var maskTyped = true
    var clipboardTimeout = 20
    var autoHideSeconds = 60 // 0 = never

    static let clipboardOptions = [10, 20, 30, 60, 120]
    static let autoHideOptions = [30, 60, 120, 300, 0]
    private static let prefix = "passdrill.pref."

    static func load(_ d: UserDefaults) -> AppSettings {
        var s = AppSettings()
        func value<T>(_ key: String) -> T? { d.object(forKey: prefix + key) as? T }

        if let v: Int = value("mode"), let mode = Mode(rawValue: v) { s.mode = mode }
        if let v: Int = value("words") { s.words = min(max(v, Passphrase.counts.lowerBound), Passphrase.counts.upperBound) }
        if let v: Int = value("length") { s.policy.length = min(max(v, 6), 64) }
        if let v: Bool = value("lowercase") { s.policy.lowercase = v }
        if let v: Bool = value("uppercase") { s.policy.uppercase = v }
        if let v: Bool = value("digits") { s.policy.digits = v }
        if let v: Bool = value("symbols") { s.policy.symbols = v }
        if let v: Bool = value("excludeAmbiguous") { s.policy.excludeAmbiguous = v }
        if let v: Int = value("symbolPreset"), let preset = SymbolPreset(rawValue: v) { s.policy.symbolPreset = preset }
        // 1.x "PIN mode" becomes digits only.
        if let v: Bool = value("numbersOnly"), v {
            (s.policy.lowercase, s.policy.uppercase, s.policy.digits, s.policy.symbols) = (false, false, true, false)
        }
        if let v: Bool = value("maskTyped") { s.maskTyped = v }
        if let v: Int = value("clipboardTimeout"), clipboardOptions.contains(v) { s.clipboardTimeout = v }
        if let v: Int = value("autoHideSeconds"), autoHideOptions.contains(v) { s.autoHideSeconds = v }
        return s
    }

    func save(_ d: UserDefaults) {
        let values: [String: Any] = [
            "mode": mode.rawValue, "words": words, "length": policy.length,
            "lowercase": policy.lowercase, "uppercase": policy.uppercase,
            "digits": policy.digits, "symbols": policy.symbols,
            "excludeAmbiguous": policy.excludeAmbiguous, "symbolPreset": policy.symbolPreset.rawValue,
            "maskTyped": maskTyped, "clipboardTimeout": clipboardTimeout, "autoHideSeconds": autoHideSeconds
        ]
        for (key, value) in values { d.set(value, forKey: AppSettings.prefix + key) }
        d.removeObject(forKey: AppSettings.prefix + "numbersOnly") // folded into the four switches above
    }
}
