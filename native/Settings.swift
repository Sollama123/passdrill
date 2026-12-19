import Foundation

/// Non-sensitive preferences that are allowed to persist in UserDefaults.
/// Passwords, attempts, clipboard contents, hints and active progress are
/// never part of this type and are never written to disk.
struct AppSettings {
    // Generator (persisted subset only)
    var length: Int = 16
    var lowercase = true
    var uppercase = true
    var digits = true
    var symbols = true
    var excludeAmbiguous = true
    var excludeSimilarSymbols = false
    var avoidRepeatedCharacters = false
    var avoidConsecutiveRepeats = false
    var easyTyping = false
    var numbersOnly = false
    var symbolPreset: SymbolPreset = .standard

    // Training
    var difficulty: TrainingDifficulty = .focused
    var customVisible = TrainingDifficulty.defaultVisible
    var customMemory = TrainingDifficulty.defaultMemory
    var training = TrainingOptions()

    // Appearance / behaviour
    var grouping = 0              // 0 = continuous (default, no spaces), 3 / 4 / 6 = optional groups
    var colorCode = false
    var largePasswordText = false
    var clipboardTimeout = 20     // 10, 20, 30, 60, 120
    var autoHideSeconds = 60      // 0 = never, 30, 60, 120, 300
    var alwaysOnTop = false
    var compactMode = false
    var keyboardOnly = false

    static let clipboardOptions = [10, 20, 30, 60, 120]
    static let autoHideOptions: [Int] = [30, 60, 120, 300, 0]

    // MARK: Load / save

    private static let prefix = "passdrill.pref."

    static func load() -> AppSettings {
        let d = UserDefaults.standard
        var s = AppSettings()

        func has(_ key: String) -> Bool { d.object(forKey: prefix + key) != nil }
        func int(_ key: String) -> Int? { has(key) ? d.integer(forKey: prefix + key) : nil }
        func bool(_ key: String) -> Bool? { has(key) ? d.bool(forKey: prefix + key) : nil }

        if let v = int("length") { s.length = min(max(v, 6), 64) }
        if let v = bool("lowercase") { s.lowercase = v }
        if let v = bool("uppercase") { s.uppercase = v }
        if let v = bool("digits") { s.digits = v }
        if let v = bool("symbols") { s.symbols = v }
        if let v = bool("excludeAmbiguous") { s.excludeAmbiguous = v }
        if let v = bool("excludeSimilarSymbols") { s.excludeSimilarSymbols = v }
        if let v = bool("avoidRepeatedCharacters") { s.avoidRepeatedCharacters = v }
        if let v = bool("avoidConsecutiveRepeats") { s.avoidConsecutiveRepeats = v }
        if let v = bool("easyTyping") { s.easyTyping = v }
        if let v = bool("numbersOnly") { s.numbersOnly = v }
        if let v = int("symbolPreset"), let preset = SymbolPreset(rawValue: v), preset != .custom {
            s.symbolPreset = preset
        }

        if let v = d.string(forKey: prefix + "difficulty"), let diff = TrainingDifficulty(rawValue: v) {
            s.difficulty = diff
        }
        if let v = int("customVisible") { s.customVisible = TrainingDifficulty.clampedVisible(v) }
        if let v = int("customMemory") { s.customMemory = TrainingDifficulty.clampedMemory(v) }

        if let v = bool("resetOnMistake") { s.training.resetOnMistake = v }
        if let v = bool("allowBackspace") { s.training.allowBackspace = v }
        if let v = bool("autoSubmit") { s.training.autoSubmit = v }
        if let v = bool("hideAfterVisible") { s.training.hideAfterVisible = v }
        if let v = bool("maskTyped") { s.training.maskTyped = v }
        if let v = bool("showMistakes") { s.training.showMistakes = v }
        if let v = bool("sound") { s.training.sound = v }
        if let v = bool("haptics") { s.training.haptics = v }
        if let v = bool("autoForgetOnCompletion") { s.training.autoForgetOnCompletion = v }
        if let v = bool("strictMode") { s.training.strictMode = v }
        if let v = bool("unlimitedPractice") { s.training.unlimitedPractice = v }
        if let v = bool("askBeforeForgetting") { s.training.askBeforeForgetting = v }
        if let v = bool("confirmBeforeReplacing") { s.training.confirmBeforeReplacing = v }
        if let v = d.string(forKey: prefix + "hintStyle"), let hint = HintStyle(rawValue: v) {
            s.training.hintStyle = hint
        }

        if let v = int("grouping") { s.grouping = [0, 3, 4, 6].contains(v) ? v : 0 }
        if let v = bool("colorCode") { s.colorCode = v }
        if let v = bool("largePasswordText") { s.largePasswordText = v }
        if let v = int("clipboardTimeout") { s.clipboardTimeout = AppSettings.clipboardOptions.contains(v) ? v : 20 }
        if let v = int("autoHideSeconds") { s.autoHideSeconds = AppSettings.autoHideOptions.contains(v) ? v : 60 }
        if let v = bool("alwaysOnTop") { s.alwaysOnTop = v }
        if let v = bool("compactMode") { s.compactMode = v }
        if let v = bool("keyboardOnly") { s.keyboardOnly = v }

        return s
    }

    func save() {
        let d = UserDefaults.standard
        func put(_ key: String, _ value: Int) { d.set(value, forKey: AppSettings.prefix + key) }
        func put(_ key: String, _ value: Bool) { d.set(value, forKey: AppSettings.prefix + key) }

        put("length", length)
        put("lowercase", lowercase)
        put("uppercase", uppercase)
        put("digits", digits)
        put("symbols", symbols)
        put("excludeAmbiguous", excludeAmbiguous)
        put("excludeSimilarSymbols", excludeSimilarSymbols)
        put("avoidRepeatedCharacters", avoidRepeatedCharacters)
        put("avoidConsecutiveRepeats", avoidConsecutiveRepeats)
        put("easyTyping", easyTyping)
        put("numbersOnly", numbersOnly)
        put("symbolPreset", symbolPreset == .custom ? SymbolPreset.standard.rawValue : symbolPreset.rawValue)

        d.set(difficulty.rawValue, forKey: AppSettings.prefix + "difficulty")
        put("customVisible", customVisible)
        put("customMemory", customMemory)

        let t = training
        put("resetOnMistake", t.resetOnMistake)
        put("allowBackspace", t.allowBackspace)
        put("autoSubmit", t.autoSubmit)
        put("hideAfterVisible", t.hideAfterVisible)
        put("maskTyped", t.maskTyped)
        put("showMistakes", t.showMistakes)
        put("sound", t.sound)
        put("haptics", t.haptics)
        put("autoForgetOnCompletion", t.autoForgetOnCompletion)
        put("strictMode", t.strictMode)
        put("unlimitedPractice", t.unlimitedPractice)
        put("askBeforeForgetting", t.askBeforeForgetting)
        put("confirmBeforeReplacing", t.confirmBeforeReplacing)
        d.set(t.hintStyle.rawValue, forKey: AppSettings.prefix + "hintStyle")

        put("grouping", grouping)
        put("colorCode", colorCode)
        put("largePasswordText", largePasswordText)
        put("clipboardTimeout", clipboardTimeout)
        put("autoHideSeconds", autoHideSeconds)
        put("alwaysOnTop", alwaysOnTop)
        put("compactMode", compactMode)
        put("keyboardOnly", keyboardOnly)
    }

    // MARK: Derived

    func apply(to policy: inout PasswordPolicy) {
        policy.length = min(max(length, 6), 64)
        policy.lowercase = lowercase
        policy.uppercase = uppercase
        policy.digits = digits
        policy.symbols = symbols
        policy.excludeAmbiguous = excludeAmbiguous
        policy.excludeSimilarSymbols = excludeSimilarSymbols
        policy.avoidRepeatedCharacters = avoidRepeatedCharacters
        policy.avoidConsecutiveRepeats = avoidConsecutiveRepeats
        policy.easyTyping = easyTyping
        policy.numbersOnly = numbersOnly
        policy.symbolPreset = symbolPreset
    }

    mutating func captureGenerator(from policy: PasswordPolicy) {
        length = min(max(policy.length, 6), 64)
        lowercase = policy.lowercase
        uppercase = policy.uppercase
        digits = policy.digits
        symbols = policy.symbols
        excludeAmbiguous = policy.excludeAmbiguous
        excludeSimilarSymbols = policy.excludeSimilarSymbols
        avoidRepeatedCharacters = policy.avoidRepeatedCharacters
        avoidConsecutiveRepeats = policy.avoidConsecutiveRepeats
        easyTyping = policy.easyTyping
        numbersOnly = policy.numbersOnly
        symbolPreset = policy.symbolPreset == .custom ? .standard : policy.symbolPreset
    }

    var trainingGoals: TrainingGoals {
        if let preset = difficulty.preset { return preset }
        return TrainingGoals(
            visible: TrainingDifficulty.clampedVisible(customVisible),
            memory: TrainingDifficulty.clampedMemory(customMemory)
        )
    }
}
