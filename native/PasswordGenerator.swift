import Foundation
import Security

enum PasswordGenerationError: LocalizedError, Equatable {
    case invalidConfiguration(String)
    case randomSourceUnavailable
    case generationFailed

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let message): return message
        case .randomSourceUnavailable: return "The secure random source is unavailable."
        case .generationFailed: return "Could not generate a password with these settings."
        }
    }
}

/// Unbiased rejection sampling on top of `SecRandomCopyBytes`.
enum SecureRandom {
    static func index(_ upper: Int) throws -> Int {
        guard upper > 0 && upper <= 256 else { throw PasswordGenerationError.generationFailed }
        let limit = (256 / upper) * upper
        while true {
            var byte: UInt8 = 0
            let status = SecRandomCopyBytes(kSecRandomDefault, 1, &byte)
            guard status == errSecSuccess else { throw PasswordGenerationError.randomSourceUnavailable }
            let value = Int(byte)
            if value < limit { return value % upper }
        }
    }

    static func shuffle<T>(_ values: inout [T]) throws {
        guard values.count > 1 else { return }
        for i in stride(from: values.count - 1, through: 1, by: -1) {
            let j = try index(i + 1)
            if i != j { values.swapAt(i, j) }
        }
    }
}

enum PasswordGenerator {
    /// Constructive, bounded generation: every enabled category contributes at
    /// least one character, avoidance rules are honoured by construction, and
    /// there is no unbounded retry loop.
    static func generate(_ policy: PasswordPolicy) throws -> [UInt8] {
        if let message = policy.validationMessage {
            throw PasswordGenerationError.invalidConfiguration(message)
        }

        let groups = policy.characterGroups
        let alphabet = policy.alphabet
        guard !groups.isEmpty, !alphabet.isEmpty else {
            throw PasswordGenerationError.invalidConfiguration("Choose at least one character type.")
        }

        var result: [UInt8] = []
        result.reserveCapacity(policy.length)

        var used = Set<UInt8>()

        // One character from each enabled category. Groups are disjoint.
        var orderedGroups = groups
        try SecureRandom.shuffle(&orderedGroups)

        for group in orderedGroups {
            let candidates: [UInt8] = policy.avoidRepeatedCharacters
                ? group.filter { !used.contains($0) }
                : group
            guard !candidates.isEmpty else {
                throw PasswordGenerationError.invalidConfiguration("Not enough unique characters for this length.")
            }
            let byte = candidates[try SecureRandom.index(candidates.count)]
            result.append(byte)
            used.insert(byte)
        }

        let remaining = policy.length - result.count

        if policy.avoidRepeatedCharacters {
            var pool = alphabet.filter { !used.contains($0) }
            guard pool.count >= remaining else {
                throw PasswordGenerationError.invalidConfiguration("Not enough unique characters for this length.")
            }
            for _ in 0..<remaining {
                let i = try SecureRandom.index(pool.count)
                result.append(pool.remove(at: i))
            }
            try SecureRandom.shuffle(&result)
        } else if policy.avoidConsecutiveRepeats {
            // Required picks come from disjoint categories, so they are distinct.
            try SecureRandom.shuffle(&result)
            var last: UInt8? = result.last
            for _ in 0..<remaining {
                let choices = alphabet.filter { $0 != last }
                guard !choices.isEmpty else {
                    throw PasswordGenerationError.invalidConfiguration("Enable more characters to avoid repetition.")
                }
                let byte = choices[try SecureRandom.index(choices.count)]
                result.append(byte)
                last = byte
            }
        } else {
            for _ in 0..<remaining {
                result.append(alphabet[try SecureRandom.index(alphabet.count)])
            }
            try SecureRandom.shuffle(&result)
        }

        // Defensive verification; construction should make these unreachable.
        guard result.count == policy.length else { throw PasswordGenerationError.generationFailed }
        let allowed = Set(alphabet)
        guard result.allSatisfy({ allowed.contains($0) }) else { throw PasswordGenerationError.generationFailed }
        guard groups.allSatisfy({ group in result.contains { group.contains($0) } }) else {
            throw PasswordGenerationError.generationFailed
        }
        if policy.avoidRepeatedCharacters && Set(result).count != result.count {
            throw PasswordGenerationError.generationFailed
        }
        if policy.avoidConsecutiveRepeats && result.count > 1 {
            for i in 1..<result.count where result[i] == result[i - 1] {
                throw PasswordGenerationError.generationFailed
            }
        }

        return result
    }

    static func string(_ policy: PasswordPolicy) throws -> String {
        String(decoding: try generate(policy), as: UTF8.self)
    }
}
