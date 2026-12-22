import Foundation

/// Raw values are stored in preferences (same numbers as 1.x).
enum SymbolPreset: Int, CaseIterable {
    case standard = 0, website, easyKeyboard, simple, allASCII

    var title: String {
        switch self {
        case .standard: return "Standard symbols"
        case .website: return "Website-friendly symbols"
        case .easyKeyboard: return "Easy-keyboard symbols"
        case .simple: return "Only ! @ # $"
        case .allASCII: return "All punctuation"
        }
    }

    var characters: String {
        switch self {
        case .standard: return "!@#$%^&*()-_=+?"
        case .website: return "!@#$%*-_=+?"
        case .easyKeyboard: return "!@#$%&*?"
        case .simple: return "!@#$"
        case .allASCII: return "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
        }
    }
}

/// Settings for random-character passwords.
struct PasswordPolicy: Equatable {
    static let lengths = 6...64

    var length = 16
    var lowercase = true
    var uppercase = true
    var digits = true
    var symbols = true
    var excludeAmbiguous = true
    var symbolPreset = SymbolPreset.standard

    /// One entry per enabled category; each contributes at least one character.
    var characterGroups: [[UInt8]] {
        var sources: [String] = []
        if lowercase { sources.append("abcdefghijklmnopqrstuvwxyz") }
        if uppercase { sources.append("ABCDEFGHIJKLMNOPQRSTUVWXYZ") }
        if digits { sources.append("0123456789") }
        if symbols { sources.append(symbolPreset.characters) }
        let ambiguous = Set("0Oo1lI|".utf8)
        return sources.map { $0.utf8.filter { !excludeAmbiguous || !ambiguous.contains($0) } }
    }

    var validationMessage: String? {
        if !PasswordPolicy.lengths.contains(length) { return "Choose a length between 6 and 64." }
        if characterGroups.isEmpty { return "Choose at least one kind of character." }
        return nil
    }

    /// Exact size of the space by inclusion–exclusion ("every category present").
    var entropyBits: Double {
        let groups = characterGroups
        if groups.isEmpty { return 0 }
        let total = groups.reduce(0) { $0 + $1.count }
        var share = 0.0 // fraction of all strings that contain every category
        for mask in 0..<(1 << groups.count) {
            var excluded = 0
            var sign = 1.0
            for i in groups.indices where mask & (1 << i) != 0 {
                excluded += groups[i].count
                sign = -sign
            }
            share += sign * pow(Double(total - excluded) / Double(total), Double(length))
        }
        return Double(length) * log2(Double(total)) + log2(share)
    }
}

/// Settings for word passphrases, e.g. "Otter-lamp-cloud-river-maple-field7".
enum Passphrase {
    static let counts = 4...8

    /// Capital first letter and one final digit satisfy usual site rules.
    static func entropyBits(words: Int) -> Double {
        Double(words) * log2(Double(passphraseWords.count)) + log2(10)
    }
}

enum Strength {
    /// Honest, coarse wording: what matters is how the site stores the password.
    static func label(bits: Double) -> String {
        switch bits {
        case ..<36: return "Weak: guessable"
        case ..<50: return "Fair: only for low-value accounts"
        case ..<65: return "Good: fine where logins are rate-limited"
        case ..<80: return "Strong"
        default: return "Very strong"
        }
    }
}

/// A password the user brings. Held in memory only.
enum CustomPassword {
    static let maxLength = 128

    static func validationMessage(for bytes: [UInt8]) -> String? {
        if bytes.allSatisfy({ $0 == 32 }) { return "Enter the password you want to practise." }
        if bytes.contains(where: { $0 < 32 || $0 > 126 }) { return "Use letters, numbers, symbols and spaces (ASCII) only." }
        if bytes.count > maxLength { return "Use 128 characters or fewer." }
        return nil
    }
}
