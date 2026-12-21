import Foundation
import Security

struct PasswordError: LocalizedError {
    let errorDescription: String?
}

/// Unbiased rejection sampling on top of `SecRandomCopyBytes`.
enum SecureRandom {
    static func index(_ upper: Int) throws -> Int {
        precondition(upper > 0 && upper <= 1 << 16)
        let limit = (1 << 16) / upper * upper
        while true {
            var value: UInt16 = 0
            guard SecRandomCopyBytes(kSecRandomDefault, 2, &value) == errSecSuccess else {
                throw PasswordError(errorDescription: "The secure random source is unavailable.")
            }
            if Int(value) < limit { return Int(value) % upper }
        }
    }
}

/// Overwrite a secret before dropping it. Best effort: Swift may have copied it.
func wipe(_ bytes: inout [UInt8]) {
    bytes.withUnsafeMutableBytes { buffer in
        if let base = buffer.baseAddress { _ = memset_s(base, buffer.count, 0, buffer.count) }
    }
    bytes = []
}

enum PasswordGenerator {
    /// Uniform over all passwords that contain every enabled category: draw from
    /// the whole alphabet and redraw until each category appears.
    static func generate(_ policy: PasswordPolicy) throws -> [UInt8] {
        if let message = policy.validationMessage { throw PasswordError(errorDescription: message) }
        let groups = policy.characterGroups
        let alphabet = groups.flatMap { $0 }
        var result = [UInt8](repeating: 0, count: policy.length)
        // At 6 characters and four categories roughly 1 draw in 10 passes.
        for _ in 0..<10_000 {
            for i in result.indices { result[i] = alphabet[try SecureRandom.index(alphabet.count)] }
            if groups.allSatisfy({ group in result.contains { group.contains($0) } }) { return result }
        }
        wipe(&result)
        throw PasswordError(errorDescription: "Could not generate a password with these settings.")
    }

    static func passphrase(words: Int) throws -> [UInt8] {
        var result: [UInt8] = []
        result.reserveCapacity(words * 8 + 2)
        for i in 0..<min(max(words, Passphrase.counts.lowerBound), Passphrase.counts.upperBound) {
            if i > 0 { result.append(UInt8(ascii: "-")) }
            result.append(contentsOf: passphraseWords[try SecureRandom.index(passphraseWords.count)].utf8)
        }
        result[0] -= 32 // capital first letter
        result.append(48 + UInt8(try SecureRandom.index(10)))
        return result
    }
}
