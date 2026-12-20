import Foundation

// MARK: - Presets (definitions live separately from the editable policy)

struct LengthPreset {
    let title: String
    let length: Int?   // nil = Custom

    static let all: [LengthPreset] = [
        LengthPreset(title: "Very weak", length: 6),
        LengthPreset(title: "Weak", length: 8),
        LengthPreset(title: "Fair", length: 10),
        LengthPreset(title: "Good", length: 12),
        LengthPreset(title: "Strong", length: 16),
        LengthPreset(title: "Very strong", length: 20),
        LengthPreset(title: "Super strong", length: 24),
        LengthPreset(title: "Maximum", length: 32),
        LengthPreset(title: "Extreme", length: 48),
        LengthPreset(title: "Ultra", length: 64),
        LengthPreset(title: "Custom", length: nil)
    ]

    static func index(forLength length: Int) -> Int {
        if let i = all.firstIndex(where: { $0.length == length }) { return i }
        return all.count - 1
    }
}

enum SymbolPreset: Int, CaseIterable {
    case standard = 0
    case website
    case easyKeyboard
    case simple
    case allASCII
    case custom

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .website: return "Common website-compatible"
        case .easyKeyboard: return "Easy keyboard"
        case .simple: return "Simple"
        case .allASCII: return "All ASCII punctuation"
        case .custom: return "Custom"
        }
    }

    /// Punctuation only. `nil` means the user-defined field is used.
    var characters: String? {
        switch self {
        case .standard: return "!@#$%^&*()-_=+?"
        case .website: return "!@#$%*-_=+?"
        case .easyKeyboard: return "!@#$%&*?"
        case .simple: return "!@#$"
        case .allASCII: return "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
        case .custom: return nil
        }
    }
}

// MARK: - Editable policy

struct PasswordPolicy: Equatable {
    var length: Int = 16

    var lowercase: Bool = true
    var uppercase: Bool = true
    var digits: Bool = true
    var symbols: Bool = true

    var excludeAmbiguous: Bool = true
    var excludeSimilarSymbols: Bool = false

    var avoidRepeatedCharacters: Bool = false
    var avoidConsecutiveRepeats: Bool = false

    var easyTyping: Bool = false
    var numbersOnly: Bool = false

    var useCustomSymbols: Bool = false
    /// Which symbol preset is active. `.custom` uses `customSymbols`.
    var symbolPreset: SymbolPreset = .standard
    var customSymbols: String = "!@#$%^&*()-_=+[]{};:,.?/~"

    /// Characters that must never be generated (applied to every category).
    var excludedCharacters: String = ""

    /// The punctuation alphabet in effect right now.
    var activeSymbolSource: String {
        if symbolPreset == .custom || useCustomSymbols { return customSymbols }
        return symbolPreset.characters ?? ""
    }

    private static let ambiguousSet = Set("0Oo1lI|".utf8)
    private static let similarSet = Set("`'\";:,.|".utf8)

    static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
    }

    /// Problems with the custom punctuation field itself (not the generated result).
    var customSymbolsMessage: String? {
        guard symbolPreset == .custom || useCustomSymbols, symbols, !easyTyping, !numbersOnly else { return nil }
        for byte in customSymbols.utf8 {
            if byte == 32 || byte == 9 || byte == 10 || byte == 13 {
                return "Custom special characters cannot contain spaces or line breaks."
            }
            if PasswordPolicy.isAlphanumeric(byte) {
                return "Custom special characters cannot include letters or numbers."
            }
            if byte < 33 || byte > 126 {
                return "Custom special characters can only contain ASCII punctuation."
            }
        }
        return nil
    }

    private func filtered(_ value: String) -> [UInt8] {
        var seen = Set<UInt8>()
        let excluded = Set(excludedCharacters.utf8)

        return value.utf8.filter { byte in
            guard byte >= 33 && byte <= 126 else { return false }
            if excludeAmbiguous && PasswordPolicy.ambiguousSet.contains(byte) { return false }
            if excludeSimilarSymbols && PasswordPolicy.similarSet.contains(byte) { return false }
            if excluded.contains(byte) { return false }
            return seen.insert(byte).inserted
        }
    }

    /// One entry per enabled, non-empty character category. Every category here
    /// is guaranteed at least one character in the generated password.
    var characterGroups: [[UInt8]] {
        var groups: [[UInt8]] = []

        if numbersOnly {
            return [filtered("0123456789")]
        }

        if lowercase {
            groups.append(filtered("abcdefghijklmnopqrstuvwxyz"))
        }
        if uppercase {
            groups.append(filtered("ABCDEFGHIJKLMNOPQRSTUVWXYZ"))
        }
        if digits {
            groups.append(filtered("0123456789"))
        }
        if symbols && !easyTyping {
            let special = filtered(activeSymbolSource).filter { !PasswordPolicy.isAlphanumeric($0) }
            groups.append(special)
        }

        return groups
    }

    var alphabet: [UInt8] {
        Array(Set(characterGroups.flatMap { $0 })).sorted()
    }

    var validationMessage: String? {
        guard (6...64).contains(length) else {
            return "Choose a length between 6 and 64."
        }

        if let message = customSymbolsMessage { return message }

        let groups = characterGroups

        guard !groups.isEmpty else {
            if easyTyping && symbols && !numbersOnly && !lowercase && !uppercase && !digits {
                return "Easy to type excludes special characters. Enable letters or numbers."
            }
            return "Choose at least one character type."
        }

        guard groups.allSatisfy({ !$0.isEmpty }) else {
            if numbersOnly {
                return "Numbers are unavailable after exclusions. Review the excluded characters."
            }
            if symbols && !easyTyping && (symbolPreset == .custom || useCustomSymbols) {
                let customGroup = filtered(activeSymbolSource).filter { !PasswordPolicy.isAlphanumeric($0) }
                if customGroup.isEmpty {
                    return "Custom special characters are empty or entirely excluded."
                }
            }
            return "An enabled character type has no characters left after exclusions."
        }

        guard groups.count <= length else {
            return "Length must be at least \(groups.count) to include every selected character type."
        }

        let unique = Set(groups.flatMap { $0 })

        if avoidRepeatedCharacters && length > unique.count {
            return "Not enough unique characters for this length. Disable repeated-character avoidance or add character types."
        }

        if avoidConsecutiveRepeats && unique.count < 2 && length > 1 {
            return "Enable more characters to avoid repetition."
        }

        return nil
    }

    var isValid: Bool { validationMessage == nil }

    /// True when avoidance rules make the exact inclusion-exclusion result
    /// inapplicable; the caller then shows a labelled upper bound.
    var entropyIsUpperBound: Bool {
        avoidRepeatedCharacters || avoidConsecutiveRepeats
    }

    /// Bits of entropy. Exact inclusion-exclusion for unrestricted policies;
    /// an upper bound for constrained ones.
    var entropyBits: Double {
        let groups = characterGroups
        if groups.isEmpty { return 0 }

        let alphabetCount = Set(groups.flatMap { $0 }).count

        if entropyIsUpperBound {
            return Double(length) * log2(Double(max(alphabetCount, 1)))
        }

        let total = groups.reduce(0) { $0 + $1.count }
        var possibilities = 0.0

        for mask in 0..<(1 << groups.count) {
            if mask == 0 {
                possibilities += pow(Double(total), Double(length))
                continue
            }

            var excluded = 0
            var count = 0
            for i in 0..<groups.count where (mask & (1 << i)) != 0 {
                excluded += groups[i].count
                count += 1
            }
            let term = pow(Double(total - excluded), Double(length))
            possibilities += (count % 2 == 0 ? term : -term)
        }

        return possibilities > 0 ? log2(possibilities) : 0
    }
}

// MARK: - Strength labels

enum StrengthLevel: Int, CaseIterable {
    case veryWeak, weak, fair, good, strong, veryStrong, excellent, exceptional

    var title: String {
        switch self {
        case .veryWeak: return "Very weak"
        case .weak: return "Weak"
        case .fair: return "Fair"
        case .good: return "Good"
        case .strong: return "Strong"
        case .veryStrong: return "Very strong"
        case .excellent: return "Excellent"
        case .exceptional: return "Exceptional"
        }
    }

    static func forBits(_ bits: Double) -> StrengthLevel {
        switch bits {
        case ..<28: return .veryWeak
        case ..<36: return .weak
        case ..<50: return .fair
        case ..<60: return .good
        case ..<80: return .strong
        case ..<100: return .veryStrong
        case ..<130: return .excellent
        default: return .exceptional
        }
    }

    /// 0...1 position on the 8-step bar.
    var fraction: Double { Double(rawValue + 1) / Double(StrengthLevel.allCases.count) }
}

// MARK: - User-supplied passwords

/// Validation for a password the user types in to practice. The text is only
/// ever held in memory by the view; it is never persisted by this type.
enum CustomPassword {
    static let maxLength = 128

    static func validationMessage(for text: String) -> String? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            return "Enter the password you want to practice."
        }
        if text.unicodeScalars.contains(where: { $0.value < 32 || $0.value > 126 }) {
            return "Use printable ASCII characters only (letters, numbers, symbols and spaces)."
        }
        if text.utf8.count > maxLength {
            return "Use 128 characters or fewer."
        }
        return nil
    }

    static func bytes(for text: String) -> [UInt8] {
        Array(text.utf8)
    }
}
