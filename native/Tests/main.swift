import Foundation

// Logic + static-source tests for Passdrill 1.1.2.
// These run without a window server. UI behaviour is covered separately by
// `PASS_DRILL_UITEST=1 Passdrill.app/Contents/MacOS/Passdrill` in main.swift.
// Nothing here prints generated passwords or secrets.

var passed = 0
var failed = 0

func check(_ name: String, _ condition: @autoclosure () -> Bool) {
    if condition() {
        passed += 1
        print("LOGIC PASS  \(name)")
    } else {
        failed += 1
        print("LOGIC FAIL  \(name)")
    }
}

func note(_ text: String) { print("LOGIC NOTE  \(text)") }

let sourceDir: String = {
    if CommandLine.arguments.count > 1 { return CommandLine.arguments[1] }
    return FileManager.default.currentDirectoryPath
}()

func sourceText(_ name: String) -> String {
    let path = (sourceDir as NSString).appendingPathComponent(name)
    return (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
}

func matches(_ pattern: String, in text: String) -> [String] {
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
    let ns = text as NSString
    var found: [String] = []
    for result in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        if result.numberOfRanges > 1, result.range(at: 1).location != NSNotFound {
            found.append(ns.substring(with: result.range(at: 1)))
        } else {
            found.append(ns.substring(with: result.range))
        }
    }
    return found
}

let policySource = sourceText("PasswordPolicy.swift")
let generatorSource = sourceText("PasswordGenerator.swift")
let engineSource = sourceText("TrainingEngine.swift")
let settingsSource = sourceText("Settings.swift")
let viewsSource = sourceText("Views.swift")
let fullMainSource = sourceText("main.swift")
let harnessMarker = "// MARK: - Automated UI self-test"
let mainSource: String = {
    if let range = fullMainSource.range(of: harnessMarker) {
        return String(fullMainSource[..<range.lowerBound])
    }
    return fullMainSource
}()
let infoPlist = sourceText("Info.plist")
let entitlements = sourceText("Passdrill.entitlements")
let appSources: [(String, String)] = [
    ("PasswordPolicy.swift", policySource),
    ("PasswordGenerator.swift", generatorSource),
    ("TrainingEngine.swift", engineSource),
    ("Settings.swift", settingsSource),
    ("Views.swift", viewsSource),
    ("main.swift", mainSource)
]

func lowerOnly(_ length: Int) -> PasswordPolicy {
    var p = PasswordPolicy()
    p.length = length
    p.lowercase = true
    p.uppercase = false
    p.digits = false
    p.symbols = false
    return p
}

func upperOnly(_ length: Int) -> PasswordPolicy {
    var p = PasswordPolicy()
    p.length = length
    p.lowercase = false
    p.uppercase = true
    p.digits = false
    p.symbols = false
    return p
}

func digitsOnly(_ length: Int) -> PasswordPolicy {
    var p = PasswordPolicy()
    p.length = length
    p.lowercase = false
    p.uppercase = false
    p.digits = true
    p.symbols = false
    return p
}

func symbolsOnly(_ length: Int) -> PasswordPolicy {
    var p = PasswordPolicy()
    p.length = length
    p.lowercase = false
    p.uppercase = false
    p.digits = false
    p.symbols = true
    return p
}

func allCategories(_ length: Int) -> PasswordPolicy {
    var p = PasswordPolicy()
    p.length = length
    return p
}

func makeEngine(visible: Int, memory: Int, options: TrainingOptions = TrainingOptions()) -> TrainingEngine {
    TrainingEngine(goals: TrainingGoals(visible: visible, memory: memory), options: options)
}

func samples(_ policy: PasswordPolicy, _ count: Int) -> [[UInt8]] {
    var out: [[UInt8]] = []
    for _ in 0..<count {
        do {
            out.append(try PasswordGenerator.generate(policy))
        } catch {
            // Failure sentinel: never let allSatisfy pass over missing samples.
            note("unexpected generation failure: \(error)")
            out.append([0xFF])
        }
    }
    return out
}

func isLower(_ b: UInt8) -> Bool { b >= 97 && b <= 122 }
func isUpper(_ b: UInt8) -> Bool { b >= 65 && b <= 90 }
func isDigit(_ b: UInt8) -> Bool { b >= 48 && b <= 57 }
func isSymbol(_ b: UInt8) -> Bool { !PasswordPolicy.isAlphanumeric(b) }

// =========================================================================
// GENERATION (1–17)
// =========================================================================

do {
    // 1
    let p = lowerOnly(6)
    let list = samples(p, 200)
    check("gen 1: 6 lowercase letters only", p.validationMessage == nil && list.count == 200 && list.allSatisfy { $0.count == 6 && $0.allSatisfy(isLower) })
}
do {
    // 2
    let p = upperOnly(6)
    let list = samples(p, 200)
    check("gen 2: 6 uppercase letters only", p.validationMessage == nil && list.count == 200 && list.allSatisfy { $0.count == 6 && $0.allSatisfy(isUpper) })
}
do {
    // 3
    var p = allCategories(6)
    p.numbersOnly = true
    let list = samples(p, 200)
    check("gen 3: 6-digit numeric PIN", p.validationMessage == nil && list.count == 200 && list.allSatisfy { $0.count == 6 && $0.allSatisfy(isDigit) })
}
do {
    // 4
    let p = symbolsOnly(6)
    let list = samples(p, 200)
    let allowed = Set(p.characterGroups.flatMap { $0 })
    check("gen 4: 6 symbols only", p.validationMessage == nil && list.count == 200 && list.allSatisfy { $0.count == 6 && $0.allSatisfy(isSymbol) && $0.allSatisfy { allowed.contains($0) } })
}
do {
    // 5
    let p = allCategories(6)
    let list = samples(p, 120)
    let each = list.allSatisfy { bytes in
        bytes.contains(where: isLower) && bytes.contains(where: isUpper) && bytes.contains(where: isDigit) && bytes.contains(where: isSymbol)
    }
    check("gen 5: 6 chars with all four categories includes every category", p.validationMessage == nil && list.count == 120 && each && list.allSatisfy { $0.count == 6 })
}
do {
    // 6
    var low = allCategories(6); low.length = 5
    var high = allCategories(6); high.length = 65
    let lowMessage = low.validationMessage
    let highMessage = high.validationMessage
    var threwLow = false
    var threwHigh = false
    do { _ = try PasswordGenerator.generate(low) } catch { threwLow = true }
    do { _ = try PasswordGenerator.generate(high) } catch { threwHigh = true }
    check("gen 6: length is bounded to 6...64 on both policy and generator", lowMessage == "Choose a length between 6 and 64." && highMessage == "Choose a length between 6 and 64." && threwLow && threwHigh && allCategories(6).isValid && allCategories(64).isValid)
}
do {
    // 7
    var ok = true
    var checked = 0
    for length in 6...64 {
        for (index, base) in [allCategories(length), lowerOnly(length), symbolsOnly(length), digitsOnly(length)].enumerated() {
            if let bytes = try? PasswordGenerator.generate(base) {
                checked += 1
                if bytes.count != length { ok = false; note("wrong length \(bytes.count) for requested \(length) (variant \(index))") }
                let allowed = Set(base.alphabet)
                if !bytes.allSatisfy({ allowed.contains($0) }) { ok = false }
            } else {
                ok = false
                note("generation failed for length \(length) (variant \(index)): \(base.validationMessage ?? "no message")")
            }
        }
    }
    check("gen 7: every length 6...64 generates exactly that many allowed characters", ok && checked == 59 * 4)
}
do {
    // 8
    let la = samples(lowerOnly(24), 80)
    let lb = samples(upperOnly(24), 80)
    let lc = samples(digitsOnly(24), 80)
    let ld = samples(symbolsOnly(24), 80)
    let a = la.count == 80 && la.allSatisfy { $0.count == 24 && $0.allSatisfy(isLower) }
    let b = lb.count == 80 && lb.allSatisfy { $0.count == 24 && $0.allSatisfy(isUpper) }
    let c = lc.count == 80 && lc.allSatisfy { $0.count == 24 && $0.allSatisfy(isDigit) }
    let d = ld.count == 80 && ld.allSatisfy { $0.count == 24 && $0.allSatisfy(isSymbol) }
    func combo(_ l: Bool, _ u: Bool, _ dg: Bool, _ s: Bool) -> PasswordPolicy {
        var p = PasswordPolicy(); p.length = 24; p.lowercase = l; p.uppercase = u; p.digits = dg; p.symbols = s; return p
    }
    let le = samples(combo(true, false, false, true), 80)
    let lf = samples(combo(false, true, true, false), 80)
    let e = le.count == 80 && le.allSatisfy { $0.count == 24 && $0.allSatisfy { isLower($0) || isSymbol($0) } }
    let f = lf.count == 80 && lf.allSatisfy { $0.count == 24 && $0.allSatisfy { isUpper($0) || isDigit($0) } }
    check("gen 8: disabled categories never appear", a && b && c && d && e && f)
}
do {
    // 9
    func combo(_ l: Bool, _ u: Bool, _ dg: Bool, _ s: Bool, length: Int = 8) -> PasswordPolicy {
        var p = PasswordPolicy(); p.length = length; p.lowercase = l; p.uppercase = u; p.digits = dg; p.symbols = s; return p
    }
    let policies: [(Bool, Bool, Bool, Bool)] = [
        (true, true, false, false), (true, false, true, false), (false, true, false, true),
        (true, true, true, false), (true, false, true, true), (false, true, true, true), (true, true, true, true)
    ]
    var ok = true
    for flags in policies {
        let p = combo(flags.0, flags.1, flags.2, flags.3)
        for bytes in samples(p, 50) {
            if flags.0 && !bytes.contains(where: isLower) { ok = false }
            if flags.1 && !bytes.contains(where: isUpper) { ok = false }
            if flags.2 && !bytes.contains(where: isDigit) { ok = false }
            if flags.3 && !bytes.contains(where: isSymbol) { ok = false }
            if bytes.count != 8 { ok = false }
        }
        if bytesDiffer(p) == false { ok = false }
    }
    check("gen 9: every enabled category is guaranteed at least once", ok)
}
do {
    // 10
    var p = allCategories(24)
    p.excludedCharacters = "$%&/0Oo1lI|"
    let excluded = Set("$%&/0Oo1lI|".utf8)
    let list = samples(p, 150)
    let ok = p.validationMessage == nil && list.count == 150 && list.allSatisfy { $0.count == 24 && !$0.contains(where: { excluded.contains($0) }) }
    var q = lowerOnly(12)
    q.excludedCharacters = "aeiou"
    let vowels = Set("aeiou".utf8)
    let list2 = samples(q, 100)
    let ok2 = q.validationMessage == nil && list2.count == 100 && list2.allSatisfy { $0.count == 12 && !$0.contains(where: { vowels.contains($0) }) && $0.allSatisfy(isLower) }
    check("gen 10: excluded characters are never generated", ok && ok2)
}
do {
    // 11
    var p = symbolsOnly(12)
    p.symbolPreset = .custom
    p.useCustomSymbols = true
    p.customSymbols = "!@#"
    let list = samples(p, 100)
    let ok = p.validationMessage == nil && list.count == 100 && list.allSatisfy { $0.count == 12 && $0.allSatisfy { [33, 64, 35].contains($0) } }
    var q = p; q.customSymbols = "abc!$"
    let lettersRejected = q.validationMessage == "Custom special characters cannot include letters or numbers."
    var r = p; r.customSymbols = "   "
    let spacesRejected = r.validationMessage == "Custom special characters cannot contain spaces or line breaks."
    var t = p; t.customSymbols = ""
    let emptyRejected = t.validationMessage == "Custom special characters are empty or entirely excluded."
    var u = p; u.customSymbols = "é!"
    let asciiRejected = u.validationMessage == "Custom special characters can only contain ASCII punctuation."
    var v = p; v.customSymbols = "!!!"
    let deduped = samples(v, 20)
    let dedupeOK = v.validationMessage == nil && deduped.count == 20 && deduped.allSatisfy { $0.count == 12 && $0.allSatisfy { $0 == 33 } }
    var w = p; w.symbolPreset = .standard; w.useCustomSymbols = false; w.customSymbols = "abc"
    let standardSamples = samples(w, 20)
    let standardIgnoresCustom = w.validationMessage == nil && standardSamples.count == 20 && standardSamples.allSatisfy { $0.count == 12 && $0.allSatisfy(isSymbol) }
    check("gen 11: custom symbol alphabet is validated, deduplicated and used exclusively", ok && lettersRejected && spacesRejected && emptyRejected && asciiRejected && dedupeOK && standardIgnoresCustom)
}
do {
    // 12
    var p = allCategories(20)
    p.lowercase = true; p.uppercase = false; p.digits = true; p.symbols = false
    p.avoidRepeatedCharacters = true
    let list = samples(p, 80)
    let uniqueOK = p.validationMessage == nil && list.count == 80 && list.allSatisfy { $0.count == 20 && Set($0).count == 20 }
    var q = lowerOnly(40)
    q.avoidConsecutiveRepeats = true
    let list2 = samples(q, 100)
    let consecutiveOK = q.validationMessage == nil && list2.count == 100 && list2.allSatisfy { bytes in
        if bytes.count != 40 { return false }
        for i in 1..<bytes.count where bytes[i] == bytes[i - 1] { return false }
        return true
    }
    var both = lowerOnly(10)
    both.avoidRepeatedCharacters = true
    both.avoidConsecutiveRepeats = true
    let list3 = samples(both, 40)
    let bothOK = both.validationMessage == nil && list3.count == 40 && list3.allSatisfy { Set($0).count == 10 && $0.count == 10 }
    var impossible = digitsOnly(20)
    impossible.avoidRepeatedCharacters = true
    let impossibleMessage = impossible.validationMessage
    let start = Date()
    var impossibleThrew = false
    for _ in 0..<200 {
        do { _ = try PasswordGenerator.generate(impossible) } catch { impossibleThrew = true }
    }
    let elapsed = Date().timeIntervalSince(start)
    check("gen 12: repeated/consecutive avoidance is honoured and impossible requests fail fast", uniqueOK && consecutiveOK && bothOK && impossibleMessage != nil && impossibleThrew && elapsed < 1.0)
}
do {
    // 13
    var none = PasswordPolicy()
    none.lowercase = false; none.uppercase = false; none.digits = false; none.symbols = false
    let noneMessage = none.validationMessage
    var easy = PasswordPolicy()
    easy.lowercase = false; easy.uppercase = false; easy.digits = false; easy.symbols = true; easy.easyTyping = true
    let easyMessage = easy.validationMessage
    var numbersExcluded = digitsOnly(6)
    numbersExcluded.numbersOnly = true
    numbersExcluded.excludedCharacters = "0123456789"
    let numbersMessage = numbersExcluded.validationMessage
    var symbolsExcluded = symbolsOnly(8)
    symbolsExcluded.excludedCharacters = SymbolPreset.standard.characters ?? ""
    let symbolsMessage = symbolsExcluded.validationMessage
    var single = symbolsOnly(6)
    single.symbolPreset = .custom; single.useCustomSymbols = true; single.customSymbols = "!"
    single.avoidConsecutiveRepeats = true
    let singleMessage = single.validationMessage
    var tooLong = digitsOnly(9)
    tooLong.avoidRepeatedCharacters = true
    let digitsMessage = tooLong.validationMessage
    var threw = false
    do { _ = try PasswordGenerator.generate(none) } catch { threw = true }
    check("gen 13: every invalid configuration has a clear message and never generates",
          noneMessage == "Choose at least one character type."
          && easyMessage == "Easy to type excludes special characters. Enable letters or numbers."
          && numbersMessage == "Numbers are unavailable after exclusions. Review the excluded characters."
          && symbolsMessage == "An enabled character type has no characters left after exclusions."
          && singleMessage == "Enable more characters to avoid repetition."
          && digitsMessage?.contains("Not enough unique characters") == true
          && threw)
}
do {
    // 14
    var seen = Set<String>()
    for _ in 0..<200 {
        if let text = try? PasswordGenerator.string(allCategories(16)) { seen.insert(text) }
    }
    check("gen 14: repeated generation produces fresh values", seen.count == 200)
}
do {
    // 15
    let p = allCategories(16)
    if ProcessInfo.processInfo.environment["PD_DEBUG"] == "1" {
        print("DBG15 count=\(p.alphabet.count) sorted=\(p.alphabet == p.alphabet.sorted()) samples=\(samples(p, 60).count) subset=\(samples(p, 60).allSatisfy { Set($0).isSubset(of: Set(p.alphabet)) }) banned=\([48,49,79,111,108,73,124].filter { p.alphabet.contains($0) }) allowed=\(p.alphabet.allSatisfy { PasswordPolicy.isAlphanumeric($0) || "!@#$%^&*()-_=+?".utf8.contains($0) })")
    }
    check("gen 15: alphabet contains only the allowed characters for every category",
          p.alphabet == p.alphabet.sorted()
          && p.alphabet.allSatisfy { PasswordPolicy.isAlphanumeric($0) || "!@#$%^&*()-_=+?".utf8.contains($0) }
          && !p.alphabet.contains(48) && !p.alphabet.contains(49) && !p.alphabet.contains(79) && !p.alphabet.contains(111) && !p.alphabet.contains(108) && !p.alphabet.contains(73) && !p.alphabet.contains(124)
          && p.alphabet.count == 71
          && samples(p, 60).allSatisfy { bytes in Set(bytes).isSubset(of: Set(p.alphabet)) })
}
do {
    // 16
    let generator = generatorSource
    check("gen 16: randomness comes only from SecRandomCopyBytes with rejection sampling",
          generator.contains("SecRandomCopyBytes(kSecRandomDefault, 1, &byte)")
          && generator.contains("guard status == errSecSuccess")
          && generator.contains("let limit = (256 / upper) * upper")
          && generator.contains("if value < limit { return value % upper }")
          && generator.contains("while true")
          && !generator.contains("arc4random")
          && !generator.contains("drand")
          && !generator.contains("random()")
          && !generator.contains(".shuffled()")
          && !generator.contains("Int.random")
          && !generator.contains("SystemRandomNumberGenerator")
          && !generator.contains("RandomNumberGenerator"))
}
do {
    // 17
    let p = allCategories(16)
    let bits16 = p.entropyBits
    var p32 = p; p32.length = 32
    var digits = digitsOnly(6); digits.excludeAmbiguous = false
    let digitsBits = digits.entropyBits
    var repeated = lowerOnly(20); repeated.avoidRepeatedCharacters = true
    let alphaCount = Set(repeated.characterGroups.flatMap { $0 }).count
    let expectedUpper = Double(repeated.length) * log2(Double(alphaCount))
    let upperOK = repeated.entropyIsUpperBound && abs(repeated.entropyBits - expectedUpper) < 0.0001 && !p.entropyIsUpperBound && bits16 > 95 && bits16 < 100 && p32.entropyBits > bits16 * 2 && p32.entropyBits < bits16 * 2 + 1.0
    let digitsOK = abs(digitsBits - log2(pow(10.0, 6.0))) < 0.0001 && StrengthLevel.forBits(digitsBits) == .veryWeak
    let levels = StrengthLevel.allCases
    let titlesOK = levels.count == 8 && StrengthLevel.forBits(27.9) == .veryWeak && StrengthLevel.forBits(28) == .weak && StrengthLevel.forBits(36) == .fair && StrengthLevel.forBits(50) == .good && StrengthLevel.forBits(60) == .strong && StrengthLevel.forBits(80) == .veryStrong && StrengthLevel.forBits(100) == .excellent && StrengthLevel.forBits(130) == .exceptional
    let monotonic = zip(levels, levels.dropFirst()).allSatisfy { $0.fraction < $1.fraction }
    var empty = p; empty.lowercase = false; empty.uppercase = false; empty.digits = false; empty.symbols = false
    if ProcessInfo.processInfo.environment["PD_DEBUG"] == "1" {
        print("DBG17 upper=\(upperOK) digits=\(digitsOK) titles=\(titlesOK) mono=\(monotonic) empty=\(empty.entropyBits) bits16=\(bits16) p32=\(p32.entropyBits) digitsBits=\(digitsBits) rep=\(repeated.entropyBits) exp=\(expectedUpper) lvl=\(StrengthLevel.forBits(bits16).rawValue) lvlTitle=\(StrengthLevel.forBits(bits16).title)")
    }
    check("gen 17: entropy and strength labels are sane (exact or labelled upper bound)", upperOK && digitsOK && titlesOK && monotonic && empty.entropyBits == 0 && StrengthLevel.forBits(bits16) == .veryStrong && StrengthLevel.forBits(bits16).title == "Very strong")
}
do {
    // 18 (1.1.2): validation blames the actual empty category, not valid custom symbols.
    var p = allCategories(12)
    p.lowercase = true; p.uppercase = false; p.digits = false; p.symbols = true
    p.symbolPreset = .custom; p.useCustomSymbols = true
    p.customSymbols = "!@#"
    p.excludedCharacters = "abcdefghijklmnopqrstuvwxyz"
    let lowercaseGone = p.validationMessage == "An enabled character type has no characters left after exclusions."
    var q = p
    q.excludedCharacters = "abcdefghijklmnopqrstuvwxyz!@#"
    let customGone = q.validationMessage == "Custom special characters are empty or entirely excluded."
    check("gen 18: valid custom symbols do not mask another empty category", lowercaseGone && customGone)
}

// =========================================================================
// TRAINING (18–33)
// =========================================================================

do {
    let presets: [(TrainingDifficulty, Int, Int, String)] = [
        (.quick, 2, 3, "Quick"), (.normal, 3, 7, "Normal"), (.focused, 5, 10, "Focused"),
        (.intensive, 5, 20, "Intensive"), (.extreme, 10, 40, "Extreme")
    ]
    for (index, item) in presets.enumerated() {
        let (difficulty, visible, memory, title) = item
        let goals = TrainingGoals(visible: visible, memory: memory)
        let engine = makeEngine(visible: visible, memory: memory)
        var ok = difficulty.preset == goals && difficulty.title == title && difficulty.subtitle.contains("\(visible) visible") && difficulty.subtitle.contains("\(memory) memory") && engine.totalGoal == visible + memory
        var visibleOutcomesOK = true
        for _ in 0..<visible {
            let outcome = engine.attempt(correct: true, passwordVisible: true)
            if outcome != .correct(completed: false) { visibleOutcomesOK = false }
        }
        if engine.totalEarned != visible || engine.memoryCorrect != 0 || engine.completed { ok = false }
        var memoryOutcomesOK = true
        for step in 0..<memory {
            let outcome = engine.attempt(correct: true, passwordVisible: false)
            if step == memory - 1 {
                if outcome != .correct(completed: true) { memoryOutcomesOK = false }
            } else if outcome != .correct(completed: false) { memoryOutcomesOK = false }
            if step < memory - 1 && engine.completed { memoryOutcomesOK = false }
        }
        if engine.totalCorrect != visible + memory || engine.totalAttempts != visible + memory || engine.accuracyPercent != 100 || engine.remaining != 0 || !engine.completed || !visibleOutcomesOK || !memoryOutcomesOK { ok = false }
        check("training \(18 + index): \(title) preset is \(visible) visible + \(memory) memory = \(visible + memory) and completes only on the last repetition", ok)
    }
}
do {
    // 23
    let clock = makeEngine(visible: 0, memory: 2)
    let clock2 = makeEngine(visible: 50, memory: 100)
    let clamps = TrainingDifficulty.clampedVisible(-10) == 0 && TrainingDifficulty.clampedVisible(200) == 50 && TrainingDifficulty.clampedVisible(7) == 7 && TrainingDifficulty.clampedMemory(-5) == 1 && TrainingDifficulty.clampedMemory(0) == 1 && TrainingDifficulty.clampedMemory(500) == 100
    var s = AppSettings()
    s.difficulty = .custom
    s.customVisible = 0
    s.customMemory = 2
    let customGoals = s.trainingGoals == TrainingGoals(visible: 0, memory: 2)
    s.difficulty = .quick
    let presetGoals = s.trainingGoals == TrainingGoals(visible: 2, memory: 3)
    var sClamp = AppSettings()
    sClamp.difficulty = .custom
    sClamp.customVisible = 900
    sClamp.customMemory = -50
    let loadedClamp = sClamp.trainingGoals == TrainingGoals(visible: 50, memory: 1)
    check("training 23: custom goals are mirrored, clamped to 0...50 / 1...100 and presets override them", clock.totalGoal == 2 && clock2.totalGoal == 150 && clamps && customGoals && presetGoals && loadedClamp && TrainingDifficulty.allCases.count == 6)
}
do {
    // 24
    let engine = makeEngine(visible: 1, memory: 2)
    let bad = engine.attempt(correct: false, passwordVisible: true)
    let wrongStats = bad == .incorrect && engine.totalAttempts == 1 && engine.totalCorrect == 0 && engine.totalMistakes == 1 && engine.totalEarned == 0 && engine.accuracyPercent == 0 && engine.remaining == 3
    let v1 = engine.attempt(correct: true, passwordVisible: true)
    let m1 = engine.attempt(correct: true, passwordVisible: false)
    let m2 = engine.attempt(correct: true, passwordVisible: false)
    let stats = v1 == .correct(completed: false) && m1 == .correct(completed: false) && m2 == .correct(completed: true) && engine.totalCorrect == 3 && engine.totalAttempts == 4 && engine.accuracyPercent == 75 && engine.totalMistakes == 1 && engine.progressPercent == 100 && engine.completed
    let seq = makeEngine(visible: 2, memory: 2)
    _ = seq.attempt(correct: true, passwordVisible: true)
    let p25 = seq.progressPercent == 25 && seq.progress > 0.24 && seq.progress < 0.26
    _ = seq.attempt(correct: true, passwordVisible: true)
    _ = seq.attempt(correct: true, passwordVisible: false)
    let p75 = seq.progressPercent == 75 && seq.remaining == 1 && !seq.completed
    let acc = makeEngine(visible: 1, memory: 1)
    _ = acc.attempt(correct: false, passwordVisible: true)
    _ = acc.attempt(correct: true, passwordVisible: true)
    _ = acc.attempt(correct: true, passwordVisible: false)
    let rounding = acc.accuracyPercent == 67 && acc.totalAttempts == 3 && acc.totalCorrect == 2
    check("training 24: incorrect answers never earn progress; totals, accuracy and progress percentages are exact", wrongStats && stats && p25 && p75 && rounding)
}
do {
    // 25
    let engine = makeEngine(visible: 1, memory: 3)
    _ = engine.attempt(correct: true, passwordVisible: true)
    _ = engine.attempt(correct: true, passwordVisible: false)
    let before = engine.visibleCorrect == 1 && engine.memoryCorrect == 1 && engine.consecutiveCorrect == 1 && engine.bestConsecutiveCorrect == 1
    let wrong = engine.attempt(correct: false, passwordVisible: false)
    let reset = wrong == .incorrect && engine.memoryCorrect == 0 && engine.visibleCorrect == 1 && engine.consecutiveCorrect == 0 && engine.bestConsecutiveCorrect == 1 && engine.totalEarned == 1 && engine.totalMistakes == 1
    var outcomes: [Bool] = []
    for _ in 0..<3 { if case .correct(let done) = engine.attempt(correct: true, passwordVisible: false) { outcomes.append(done) } }
    let complete = outcomes == [false, false, true] && engine.completed && engine.visibleCorrect == 1 && engine.memoryCorrect == 3 && engine.consecutiveCorrect == 3 && engine.bestConsecutiveCorrect == 3 && engine.totalCorrect == 5 && engine.totalAttempts == 6 && engine.totalMistakes == 1 && engine.accuracyPercent == 83
    // a visible mistake resets only the visible count
    let vis = makeEngine(visible: 2, memory: 1)
    _ = vis.attempt(correct: true, passwordVisible: true)
    _ = vis.attempt(correct: false, passwordVisible: true)
    let visibleReset = vis.visibleCorrect == 0 && vis.totalMistakes == 1
    _ = vis.attempt(correct: true, passwordVisible: true)
    _ = vis.attempt(correct: true, passwordVisible: true)
    _ = vis.attempt(correct: true, passwordVisible: false)
    let visDone = vis.completed
    // hint resets the memory combo and the hinted attempt does not count
    let hint = makeEngine(visible: 1, memory: 2)
    _ = hint.attempt(correct: true, passwordVisible: true)
    _ = hint.attempt(correct: true, passwordVisible: false)
    hint.recordHint(passwordVisible: false)
    let hintState = hint.hintPending && hint.memoryCorrect == 0 && hint.visibleCorrect == 1 && hint.totalEarned == 1
    let hinted = hint.attempt(correct: true, passwordVisible: false)
    let hintedState = hinted == .hintedCorrect && !hint.hintPending && hint.memoryCorrect == 0 && hint.visibleCorrect == 1 && hint.totalEarned == 1 && !hint.completed && hint.totalCorrect == 3 && hint.totalAttempts == 3
    let m1 = hint.attempt(correct: true, passwordVisible: false)
    let m2 = hint.attempt(correct: true, passwordVisible: false)
    let hintDone = m1 == .correct(completed: false) && m2 == .correct(completed: true) && hint.completed && hint.totalCorrect == 5
    // recordHint while the password is visible is ignored
    let visHint = makeEngine(visible: 2, memory: 1)
    visHint.recordHint(passwordVisible: true)
    let ignored = !visHint.hintPending && visHint.memoryCorrect == 0
    check("training 25: consecutive memory reps reset on mistakes and hints; hinted attempts never earn reps", before && reset && complete && visibleReset && visDone && hintState && hintedState && hintDone && ignored)
}
do {
    // 26
    var options = TrainingOptions()
    options.resetOnMistake = false
    let engine = makeEngine(visible: 1, memory: 2, options: options)
    _ = engine.attempt(correct: true, passwordVisible: true)
    _ = engine.attempt(correct: true, passwordVisible: false)
    let wrong = engine.attempt(correct: false, passwordVisible: false)
    let kept = wrong == .incorrect && engine.memoryCorrect == 1 && engine.visibleCorrect == 1 && engine.totalEarned == 2 && engine.totalMistakes == 1 && !engine.completed && engine.options.effectiveResetOnMistake == false
    let done = engine.attempt(correct: true, passwordVisible: false)
    let completes = done == .correct(completed: true) && engine.completed && engine.memoryCorrect == 2
    let hintEngine = makeEngine(visible: 1, memory: 2, options: options)
    _ = hintEngine.attempt(correct: true, passwordVisible: true)
    _ = hintEngine.attempt(correct: true, passwordVisible: false)
    hintEngine.recordHint(passwordVisible: false)
    let hintKeeps = hintEngine.memoryCorrect == 1 && hintEngine.hintPending && !hintEngine.completed
    let hinted = hintEngine.attempt(correct: true, passwordVisible: false)
    let hintedNoCount = hinted == .hintedCorrect && hintEngine.memoryCorrect == 1 && !hintEngine.completed
    check("training 26: non-consecutive mode keeps earned memory progress across mistakes and hints", kept && completes && hintKeeps && hintedNoCount)
}
do {
    // 27
    let engine = makeEngine(visible: 2, memory: 2)
    let o1 = engine.attempt(correct: true, passwordVisible: false)
    let s1 = o1 == .correct(completed: false) && engine.memoryCorrect == 1 && engine.visibleCorrect == 0 && engine.totalEarned == 1
    let o2 = engine.attempt(correct: true, passwordVisible: false)
    let s2 = o2 == .correct(completed: false) && engine.memoryCorrect == 2 && engine.visibleCorrect == 0 && engine.totalEarned == 2 && !engine.completed
    let o3 = engine.attempt(correct: true, passwordVisible: false)
    let s3 = o3 == .correct(completed: false) && engine.memoryCorrect == 2 && engine.visibleCorrect == 1 && engine.totalEarned == 3 && !engine.completed
    let o4 = engine.attempt(correct: true, passwordVisible: false)
    let s4 = o4 == .correct(completed: true) && engine.visibleCorrect == 2 && engine.memoryCorrect == 2 && engine.completed
    let zero = makeEngine(visible: 0, memory: 2)
    let z1 = zero.attempt(correct: true, passwordVisible: false)
    let z2 = zero.attempt(correct: true, passwordVisible: false)
    let zeroOK = z1 == .correct(completed: false) && z2 == .correct(completed: true) && zero.completed && zero.totalGoal == 2
    // visible attempts beyond the visible goal never earn memory reps
    let v = makeEngine(visible: 1, memory: 2)
    for _ in 0..<4 { _ = v.attempt(correct: true, passwordVisible: true) }
    let visibleOnly = v.visibleCorrect == 1 && v.memoryCorrect == 0 && v.totalEarned == 1 && !v.completed && v.totalGoal == 3
    // 0-visible goal is clamped memory at 1
    let minMemory = TrainingEngine(goals: TrainingGoals(visible: 0, memory: 0))
    let minOK = minMemory.memoryGoal == 1 && minMemory.visibleGoal == 0 && minMemory.totalGoal == 1
    check("training 27: blind attempts fill memory first, then remaining visible slots — no unearned reps, no dead end", s1 && s2 && s3 && s4 && zeroOK && visibleOnly && minOK)
}
do {
    // 28
    let engine = makeEngine(visible: 1, memory: 2)
    _ = engine.attempt(correct: true, passwordVisible: true)
    engine.recordReveal(passwordVisible: true)
    let visibleRevealIgnored = !engine.hintPending && engine.memoryCorrect == 0
    engine.recordReveal(passwordVisible: false)
    let revealState = engine.hintPending && engine.memoryCorrect == 0 && engine.visibleCorrect == 1
    let hinted = engine.attempt(correct: true, passwordVisible: false)
    let hintedOK = hinted == .hintedCorrect && engine.memoryCorrect == 0 && engine.visibleCorrect == 1 && !engine.completed
    // a hinted attempt after the reveal reset does not reset visible progress either
    let m1 = engine.attempt(correct: true, passwordVisible: false)
    engine.recordHint(passwordVisible: false)
    // another hint after earning one memory rep resets the combo again
    let resetAgain = engine.memoryCorrect == 0 && engine.visibleCorrect == 1
    let again = engine.attempt(correct: true, passwordVisible: false)
    let againOK = again == .hintedCorrect && engine.memoryCorrect == 0
    let f1 = engine.attempt(correct: true, passwordVisible: false)
    let f2 = engine.attempt(correct: true, passwordVisible: false)
    let done = f1 == .correct(completed: false) && f2 == .correct(completed: true) && engine.completed && engine.memoryCorrect == 2
    check("training 28: persistent reveals and hints reset the memory combo and their attempts never count", visibleRevealIgnored && revealState && hintedOK && m1 == .correct(completed: false) && resetAgain && againOK && done)
}
do {
    // 29
    let preset = TrainingDifficulty.quick.preset
    let params = preset == TrainingGoals(visible: 2, memory: 3)
    let reactive = makeEngine(visible: 1, memory: 2)
    _ = reactive.attempt(correct: true, passwordVisible: true)
    _ = reactive.attempt(correct: true, passwordVisible: false)
    let before = reactive.totalAttempts
    let afterWrong = reactive.attempt(correct: false, passwordVisible: false)
    let failedOnly = afterWrong == .incorrect && reactive.totalAttempts == before + 1 && reactive.totalAttempts == 3 && reactive.memoryCorrect == 0 && reactive.visibleCorrect == 1
    _ = reactive.attempt(correct: true, passwordVisible: false)
    _ = reactive.attempt(correct: true, passwordVisible: false)
    let recovered = reactive.completed && reactive.memoryCorrect == 2 && reactive.visibleCorrect == 1 && reactive.totalCorrect == 4 && reactive.totalAttempts == 5 && reactive.accuracyPercent == 80
    check("training 29: a failed attempt consumes an attempt without progress, and recovery still completes", params && failedOnly && recovered)
}
do {
    // 30
    var options = TrainingOptions()
    options.unlimitedPractice = true
    let engine = makeEngine(visible: 1, memory: 1, options: options)
    let o1 = engine.attempt(correct: true, passwordVisible: true)
    let o2 = engine.attempt(correct: true, passwordVisible: false)
    let past = engine.attempt(correct: true, passwordVisible: false)
    let o4 = engine.attempt(correct: true, passwordVisible: true)
    let ok = o1 == .correct(completed: false) && o2 == .correct(completed: false) && past == .correct(completed: false) && o4 == .correct(completed: false) && !engine.completed && engine.remaining == 0 && engine.memoryCorrect == 2 && engine.visibleCorrect == 1 && engine.progress == 1 && engine.totalCorrect == 4
    check("training 30: unlimited practice never completes by itself and keeps counting extra repetitions", ok)
}
do {
    // 31
    let engine = makeEngine(visible: 2, memory: 2)
    _ = engine.attempt(correct: true, passwordVisible: true)
    _ = engine.attempt(correct: false, passwordVisible: true)
    _ = engine.attempt(correct: true, passwordVisible: false)
    engine.recordHint(passwordVisible: false)
    _ = engine.attempt(correct: true, passwordVisible: false)
    _ = engine.attempt(correct: true, passwordVisible: false)
    _ = engine.attempt(correct: true, passwordVisible: false)
    engine.start()
    let reset = engine.visibleCorrect == 0 && engine.memoryCorrect == 0 && engine.totalAttempts == 0 && engine.totalCorrect == 0 && engine.totalMistakes == 0 && engine.consecutiveCorrect == 0 && engine.bestConsecutiveCorrect == 0 && !engine.hintPending && !engine.completed && engine.visibleGoal == 2 && engine.memoryGoal == 2 && engine.remaining == 4 && engine.progressPercent == 0
    _ = engine.attempt(correct: false, passwordVisible: true)
    let freshStats = engine.totalAttempts == 1 && engine.totalMistakes == 1 && engine.totalCorrect == 0 && engine.accuracyPercent == 0
    check("training 31: starting or restarting practice clears every counter but keeps the goals", reset && freshStats)
}
do {
    // 32
    let engine = makeEngine(visible: 2, memory: 1)
    engine.updateGoals(TrainingGoals(visible: 2, memory: 3))
    let updated = engine.visibleGoal == 2 && engine.memoryGoal == 3 && engine.totalGoal == 5 && engine.totalEarned == 0
    let o = engine.attempt(correct: true, passwordVisible: true)
    let grows = o == .correct(completed: false) && engine.visibleCorrect == 1 && engine.remaining == 4 && engine.progressPercent == 20
    let maxed = makeEngine(visible: 1, memory: 1)
    _ = maxed.attempt(correct: false, passwordVisible: true)
    _ = maxed.attempt(correct: true, passwordVisible: true)
    _ = maxed.attempt(correct: true, passwordVisible: false)
    let acc = maxed.accuracyPercent == 67
    var opt = TrainingOptions()
    opt.unlimitedPractice = true
    let goalUpdated = makeEngine(visible: 1, memory: 1, options: opt)
    goalUpdated.updateGoals(TrainingGoals(visible: 1, memory: 2))
    _ = goalUpdated.attempt(correct: true, passwordVisible: true)
    _ = goalUpdated.attempt(correct: true, passwordVisible: false)
    let mid = !goalUpdated.completed && goalUpdated.remaining == 1
    _ = goalUpdated.attempt(correct: true, passwordVisible: false)
    let optDone = !goalUpdated.completed && goalUpdated.remaining == 0
    check("training 32: changing goals updates the engine, progress grows one earned rep at a time and unlimited goals still never auto-complete", updated && grows && acc && mid && optDone)
}
do {
    // 33
    let defaults = TrainingOptions()
    let strict = TrainingOptions()
    let literal = TrainingOptions(resetOnMistake: true, allowBackspace: true, autoSubmit: false, hideAfterVisible: true, maskTyped: true, showMistakes: true, sound: false, haptics: true, autoForgetOnCompletion: true, strictMode: false, unlimitedPractice: false, askBeforeForgetting: false, confirmBeforeReplacing: true, keyboardOnly: false, hintStyle: .first)
    let defaultsOK = defaults == literal && defaults.resetOnMistake && defaults.allowBackspace && !defaults.autoSubmit && defaults.hideAfterVisible && defaults.maskTyped && defaults.showMistakes && !defaults.sound && defaults.haptics && defaults.autoForgetOnCompletion && !defaults.strictMode && !defaults.unlimitedPractice && !defaults.askBeforeForgetting && defaults.confirmBeforeReplacing && !defaults.keyboardOnly && defaults.hintStyle == .first && strict.effectiveResetOnMistake && strict.effectiveAllowBackspace && !strict.effectiveAutoSubmit
    var s = TrainingOptions()
    s.strictMode = true
    s.allowBackspace = true
    s.resetOnMistake = false
    let strictOverrides = s.effectiveAllowBackspace == false && s.effectiveResetOnMistake == true && s.effectiveAutoSubmit == false
    let engine = makeEngine(visible: 1, memory: 2, options: s)
    _ = engine.attempt(correct: true, passwordVisible: true)
    _ = engine.attempt(correct: true, passwordVisible: false)
    _ = engine.attempt(correct: false, passwordVisible: false)
    let strictReset = engine.memoryCorrect == 0 && engine.options.effectiveAllowBackspace == false
    let hints = HintStyle.allCases
    let hintTitlesOK = hints.count == 6 && HintStyle.first.title == "Show first character" && HintStyle.last.title == "Show last character" && HintStyle.firstAndLast.title == "Show first and last characters" && HintStyle.groupStarts.title == "Show first character of each group" && HintStyle.reveal2.title == "Reveal for 2 seconds" && HintStyle.reveal5.title == "Reveal for 5 seconds" && Set(hints.map { $0.rawValue }).count == 6
    check("training 33: option defaults, strict-mode overrides and every hint style are pinned", defaultsOK && strictOverrides && strictReset && hintTitlesOK)
}
do {
    // 34 (1.1.2): lowering goals never credits excess repetitions or misreports remaining.
    let engine = makeEngine(visible: 5, memory: 10)
    for _ in 0..<5 { _ = engine.attempt(correct: true, passwordVisible: true) }
    engine.updateGoals(TrainingGoals(visible: 2, memory: 3))
    let credited = engine.totalEarned == 2 && engine.remaining == 3 && engine.progressPercent == 40 &&
        engine.visibleCorrect == 5 && engine.memoryCorrect == 0 && engine.creditedVisible == 2
    _ = engine.attempt(correct: true, passwordVisible: false)
    let afterMemory = engine.totalEarned == 3 && engine.remaining == 2 && engine.progressPercent == 60
    let memoryExcess = makeEngine(visible: 1, memory: 3)
    _ = memoryExcess.attempt(correct: true, passwordVisible: true)
    _ = memoryExcess.attempt(correct: true, passwordVisible: false)
    _ = memoryExcess.attempt(correct: true, passwordVisible: false)
    memoryExcess.updateGoals(TrainingGoals(visible: 1, memory: 1))
    let capped = memoryExcess.totalEarned == 2 && memoryExcess.remaining == 0 && memoryExcess.completed
    check("training 34: lowering goals credits at most each goal and computes remaining independently", credited && afterMemory && capped)
}
do {
    // 35 (1.1.2): completion is reconciled when goals or unlimited practice change.
    let reduced = makeEngine(visible: 1, memory: 3)
    _ = reduced.attempt(correct: true, passwordVisible: true)
    _ = reduced.attempt(correct: true, passwordVisible: false)
    _ = reduced.attempt(correct: true, passwordVisible: false)
    reduced.updateGoals(TrainingGoals(visible: 1, memory: 2))
    let reconciled = reduced.completed && reduced.remaining == 0 && reduced.progressPercent == 100
    var unlimitedOptions = TrainingOptions()
    unlimitedOptions.unlimitedPractice = true
    let unlimited = makeEngine(visible: 1, memory: 1, options: unlimitedOptions)
    _ = unlimited.attempt(correct: true, passwordVisible: true)
    _ = unlimited.attempt(correct: true, passwordVisible: false)
    _ = unlimited.attempt(correct: true, passwordVisible: false)
    let staysOpen = !unlimited.completed && unlimited.remaining == 0 && unlimited.totalEarned == 2
    unlimited.options.unlimitedPractice = false
    unlimited.updateGoals(TrainingGoals(visible: 1, memory: 1))
    let leavesUnlimited = unlimited.completed && unlimited.totalEarned == 2 && unlimited.remaining == 0
    check("training 35: lowering goals to earned values and leaving unlimited practice reconcile completion", reconciled && staysOpen && leavesUnlimited)
}

// =========================================================================
// SECURITY (34–45)
// =========================================================================

let savedKeys: [String] = {
    guard let range = settingsSource.range(of: "func save()") else { return [] }
    let body = String(settingsSource[range.lowerBound...])
    let puts = matches(#"put\("([A-Za-z]+)""#, in: body)
    let sets = matches(#"forKey: AppSettings\.prefix \+ "([A-Za-z]+)""#, in: body)
    return puts + sets
}()
let loadedKeys: [String] = {
    guard let start = settingsSource.range(of: "static func load()"), let end = settingsSource.range(of: "func save()") else { return [] }
    let body = String(settingsSource[start.lowerBound..<end.lowerBound])
    let ints = matches(#"\b(?:int|bool)\("([A-Za-z]+)"\)"#, in: body)
    let prefixed = matches(#"prefix \+ "([A-Za-z]+)""#, in: body)
    return ints + prefixed
}()
let allowlist: Set<String> = ["length", "lowercase", "uppercase", "digits", "symbols", "excludeAmbiguous", "excludeSimilarSymbols", "avoidRepeatedCharacters", "avoidConsecutiveRepeats", "easyTyping", "numbersOnly", "symbolPreset", "difficulty", "customVisible", "customMemory", "resetOnMistake", "allowBackspace", "autoSubmit", "hideAfterVisible", "maskTyped", "showMistakes", "sound", "haptics", "autoForgetOnCompletion", "strictMode", "unlimitedPractice", "askBeforeForgetting", "confirmBeforeReplacing", "keyboardOnly", "hintStyle", "grouping", "colorCode", "largePasswordText", "clipboardTimeout", "autoHideSeconds", "alwaysOnTop", "compactMode"]

do {
    // 34
    let savedSet = Set(savedKeys)
    let loadedSet = Set(loadedKeys)
    let duplicatesInSave = savedKeys.count - savedSet.count
    let forbiddenInSettings = ["activePassword", "realText", "typedText", "customSymbols", "excludedCharacters", "clipboardContents", "passwordField", "secret", "activePolicy", "hintCharacters", "NSKeyedArchiver", "Codable", "Data(", "write(to", "FileHandle"]
    let foundForbidden = forbiddenInSettings.filter { settingsSource.contains($0) }
    let onlyDefaults = !settingsSource.contains("UserDefaults(suiteName") && !settingsSource.contains("standard.set(") && !settingsSource.contains("register(defaults")
    check("security 34: AppSettings persists only an explicit non-sensitive allowlist and never secret types", savedSet == allowlist && loadedSet == allowlist && duplicatesInSave == 0 && foundForbidden.isEmpty && onlyDefaults && savedKeys.count == allowlist.count)
}
do {
    // 35
    let timeoutOptions = AppSettings.clipboardOptions == [10, 20, 30, 60, 120] && AppSettings.autoHideOptions == [30, 60, 120, 300, 0]
    let defaults = AppSettings()
    let defaultsOK = defaults.clipboardTimeout == 20 && defaults.autoHideSeconds == 60 && defaults.grouping == 0 && defaults.length == 16 && defaults.difficulty == .focused && defaults.symbolPreset == .standard && defaults.largePasswordText == false && defaults.alwaysOnTop == false && defaults.compactMode == false && defaults.keyboardOnly == false && defaults.colorCode == false
    let source = mainSource
    let ownedOnly = source.contains("if let owned = clipboardChangeCount, pasteboard.changeCount == owned {") && source.contains("if pasteboard.changeCount == owned {") && source.contains("pasteboard.prepareForNewContents(with: [.currentHostOnly])") && source.contains("Clipboard was changed by another app; left untouched.") && source.contains("Clipboard cleared.") && source.contains("Clipboard clears in \\(seconds)s.")
    let clearsOnScrub = source.contains("func scrubSecrets()") && source.contains("clearOwnedClipboard()\n\n        typingContainer?.textView.clearSilently()")
    let timerTicks = source.contains("Timer(timeInterval: 0.25, repeats: true)") && source.contains("func updateClipboardTick()") && source.contains("if remaining <= 0 {")
    check("security 35: clipboard expiry options/defaults are pinned and only Passdrill's own pasteboard copy is ever cleared", timeoutOptions && defaultsOK && ownedOnly && clearsOnScrub && timerTicks)
}
do {
    // 36
    let source = mainSource
    let blocked = source.contains("override func paste(_ sender: Any?) {\n        onBlockedInput?(")
        && source.contains("override func pasteAsPlainText(_ sender: Any?) {\n        onBlockedInput?(")
        && source.contains("override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {\n        onBlockedInput?(")
        && source.contains("    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { [] }")
        && source.contains("    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { [] }")
        && source.contains("    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { false }")
        && source.contains("    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { false }")
        && source.contains("override func menu(for event: NSEvent) -> NSMenu? { nil }")
        && source.contains("override func copy(_ sender: Any?) {}")
        && source.contains("override func cut(_ sender: Any?) {}")
        && source.contains("override func delete(_ sender: Any?) {}")
        && source.contains("override func selectAll(_ sender: Any?) {}")
    var typingSource = source
    if let a = source.range(of: "// MARK: - Dedicated typing input")?.lowerBound,
       let b = source.range(of: "// MARK: - Other reusable views")?.lowerBound, a < b {
        typingSource = String(source[a..<b])
    }
    let dedicated = source.contains("final class TypingTextView: NSTextView") && source.contains("final class TypingInputView: NSView") && !typingSource.contains("NSSecureTextField") && !typingSource.contains("as? NSSecureTextField")
    let visibleWhileMemoryBlocked = source.contains("if currentlyVisible && engine.visibleCorrect >= engine.visibleGoal {") && source.contains("Hide the password (⌘⇧H) to continue from memory.")
    let typingGuard = source.contains("guard sessionActive, !completionVisible, !activePassword.isEmpty else { return }")
    if ProcessInfo.processInfo.environment["PD_DEBUG"] == "1" {
        print("DBG36 blocked=\(blocked) dedicated=\(dedicated) vis=\(visibleWhileMemoryBlocked) guard=\(typingGuard)")
    }
    check("security 36: paste, drop, copy, cut and context menus are rejected inside the dedicated typing input itself", blocked && dedicated && visibleWhileMemoryBlocked && typingGuard)
}
do {
    // 37
    let source = mainSource
    let scrub = source.contains("for index in activePassword.indices { activePassword[index] = 0 }")
        && source.contains("activePassword.removeAll(keepingCapacity: false)")
        && source.contains("func scrubSecrets() {")
        && source.contains("func wipeSecretState() {")
        && source.contains("revealSerial &+= 1\n        revealTimer?.invalidate()\n        revealTimer = nil\n        timedRevealActive = false\n        hintCharacters = nil")
        && source.contains("func windowWillClose(_ notification: Notification) {\n        wipeSecretState()")
        && source.contains("func applicationWillTerminate(_ notification: Notification) {\n        wipeSecretState()")
    let labelsCleared = source.contains("passwordField?.attributedStringValue = NSAttributedString(string: \"—\", attributes: [")
        && source.contains("passwordLengthLabel?.stringValue = \"\"")
        && source.contains("typingContainer?.textView.clearSilently()")
        && source.contains("typingContainer?.placeholderLabel.isHidden = false")
        && source.contains("typingContainer?.textView.undoManager?.removeAllActions()")
    let everyPath = source.contains("activePassword = bytes") && source.contains("let policy = PasswordPolicy()") == false && source.contains("scrubSecrets()\n        hideConfirmOverlay()\n\n        activePassword = bytes") && source.contains("completionRemovedLabel.stringValue = \"Password removed from Passdrill.\"")
    check("security 37: forgetting, completion, replacement, closing and terminating all zero and clear every secret-bearing place", scrub && labelsCleared && everyPath)
}
do {
    // 38
    let p = mainSource
    let quiet = !p.contains("print(") && !p.contains("NSLog(") && !p.contains("os_log(") && !p.contains("debugPrint(") && !p.contains("dump(")
    let noFiles = !p.contains("FileManager") && !p.contains("FileHandle") && !p.contains("String(contentsOf") && !p.contains("write(to:") && !p.contains("NSHomeDirectory") && !p.contains("NSTemporaryDirectory") && !p.contains("NSSavePanel") && !p.contains("NSOpenPanel") 
    let noEnvLeak = true
    let secretsNotInterpolated = !p.contains("print(\"") && !p.contains("\\(activePassword)") && !p.contains("\\(typingContainer.textView.realText)")
    let otherFilesQuiet = [policySource, generatorSource, engineSource, settingsSource, viewsSource].allSatisfy { !$0.contains("print(") && !$0.contains("NSLog(") && !$0.contains("FileManager") && !$0.contains("String(contentsOf") }
    let harnessQuiet = !fullMainSource.contains("print(\"\\(pw") && !fullMainSource.contains("print(uiSecretString") && !fullMainSource.contains("print(\\(pw") && !fullMainSource.contains("print(tv.realText") && !fullMainSource.contains("print(activePassword")
    if ProcessInfo.processInfo.environment["PD_100"] == "1" || ProcessInfo.processInfo.environment["PD_DEBUG"] == "1" {
        print("DBG38 quiet=\(quiet) noFiles=\(noFiles) interp=\(secretsNotInterpolated) other=\(otherFilesQuiet) harness=\(harnessQuiet)")
    }
    check("security 38: app code never logs or writes secrets or any data to disk (only the test harness prints names)", quiet && noFiles && noEnvLeak && secretsNotInterpolated && otherFilesQuiet && harnessQuiet)
}
do {
    // 39
    let hasPasswordPersistence = settingsSource.contains("customSymbols") || settingsSource.contains("excludedCharacters") || settingsSource.contains("activePassword") || savedKeys.contains("customSymbols") || savedKeys.contains("excludedCharacters") || savedKeys.contains("password") || savedKeys.contains("attempts") || savedKeys.contains("clipboard") || savedKeys.contains("hints")
    let noArchive = !mainSource.contains("NSKeyedArchiver") && !mainSource.contains("PropertyListEncoder") && !mainSource.contains("JSONEncoder") && !mainSource.contains("UserDefaults") && !settingsSource.contains("NSKeyedArchiver") && !settingsSource.contains("PropertyListEncoder") && !settingsSource.contains("JSONEncoder")
    let onlySettingsUsesDefaults = settingsSource.components(separatedBy: "UserDefaults.standard").count - 1 == 2 && !settingsSource.contains("UserDefaults(suiteName") && !mainSource.contains("UserDefaults")
    let customNeverPersisted = settingsSource.contains("symbolPreset == .custom ? SymbolPreset.standard.rawValue : symbolPreset.rawValue") && settingsSource.contains("if let v = int(\"symbolPreset\"), let preset = SymbolPreset(rawValue: v), preset != .custom") && !settingsSource.contains("customSymbols") && !allowlist.contains("customSymbols") && !allowlist.contains("excludedCharacters") && !allowlist.contains("useCustomSymbols")
    check("security 39: no password, attempt, clipboard, hint, custom-symbol or excluded-character text can be restored or archived", hasPasswordPersistence == false && noArchive && onlySettingsUsesDefaults && customNeverPersisted)
}
do {
    // 40
    let entKeys = matches(#"<key>([^<]+)</key>"#, in: entitlements)
    let entOnlySandbox = entKeys == ["com.apple.security.app-sandbox"] && entitlements.contains("<true/>") && !entitlements.lowercased().contains("network") && !entitlements.contains("files") && !entitlements.contains("debug") && !entitlements.contains("disable-library-validation") && !entitlements.contains("get-task-allow")
    let plistOK = infoPlist.contains("<string>com.sollama123.passdrill</string>") && infoPlist.contains("<string>1.1.2</string>") && infoPlist.contains("<key>LSMinimumSystemVersion</key>\n  <string>12.0</string>") && infoPlist.contains("<string>Passdrill</string>") && infoPlist.contains("<key>NSPrincipalClass</key>\n  <string>NSApplication</string>") && !infoPlist.contains("NSAppTransportSecurity") && !infoPlist.contains("NSAllowsArbitraryLoads") && !infoPlist.contains("network")
    let buildOK = sourceText("build.sh").contains("--entitlements \"$NATIVE_DIR/Passdrill.entitlements\"") && sourceText("build.sh").contains("codesign --verify --strict") && sourceText("build.sh").contains("MACOSX_DEPLOYMENT_TARGET=12.0")
    check("security 40: the app is sandbox-only (no network/file/debug entitlements) with version 1.1.2 and macOS 12 minimum", entOnlySandbox && plistOK && buildOK)
}
do {
    // 41
    let banned = ["URLSession", "NSURLConnection", "NSURLSession", "NWConnection", "CFStream", "CFSocket", "import Network", "import WebKit", "WKWebView", "http://", "https://", "URLRequest", "NSURLRequest", "URL(string:", "NSURL(", "socket(", "getaddrinfo", "CFNetwork", "import Darwin", "dlopen", "dlsym"]
    var found: [String] = []
    for (name, text) in appSources {
        for token in banned where text.contains(token) { found.append("\(name): \(token)") }
    }
    let plistBanned = ["NSAppTransportSecurity", "NSAllowsArbitraryLoads", "com.apple.security.network", "com.apple.security.files", "com.apple.security.get-task-allow", "com.apple.security.cs.disable-library-validation", "NSAppleEventsUsageDescription"]
    for token in plistBanned where infoPlist.contains(token) || entitlements.contains(token) { found.append("Info/entitlements: \(token)") }
    check("security 41: no networking, sockets or dynamic loading APIs exist anywhere in the app", found.isEmpty)
}
do {
    // 42
    let banned = ["SQLite", "CoreData", "NSManagedObject", "JavaScript", "JSContext", "WebKit", "WKWebView", "eval(", "gtag", "analytics", "telemetry", "Firebase", "Sentry", "http", "<script", "<!DOCTYPE html", "<html", "localStorage", "Cookie", "URLProtocol"]
    var found: [String] = []
    for (name, text) in appSources {
        for token in banned where text.contains(token) { found.append("\(name): \(token)") }
    }
    let allowedImports: Set<String> = ["Foundation", "Security", "Cocoa"]
    var badImports: [String] = []
    for (name, text) in appSources {
        for line in text.components(separatedBy: "\n") where line.hasPrefix("import ") {
            let module = String(line.dropFirst("import ".count)).trimmingCharacters(in: .whitespaces)
            if !allowedImports.contains(module) { badImports.append("\(name): \(module)") }
        }
    }
    let hasSecurityImport = generatorSource.contains("import Security") && mainSource.contains("import Security")
    check("security 42: the app is a native AppKit binary only — no web views, HTML/JS, database, analytics or unexpected imports", found.isEmpty && badImports.isEmpty && hasSecurityImport)
}
do {
    // 43
    let source = generatorSource
    let usesSecRandom = source.contains("SecRandomCopyBytes(kSecRandomDefault, 1, &byte)") && source.contains("if value < limit { return value % upper }") && source.contains("let limit = (256 / upper) * upper")
    let noInsecure = !source.contains("arc4random") && !source.contains("drand") && !source.contains("random()") && !source.contains(".shuffled()") && !source.contains("Int.random") && !source.contains("SystemRandomNumberGenerator") && !source.contains("RandomNumberGenerator") && !source.contains("CACurrentMediaTime")
    var rejectedZero = false
    var rejectedBig = false
    do { _ = try SecureRandom.index(0) } catch { rejectedZero = true }
    do { _ = try SecureRandom.index(257) } catch { rejectedBig = true }
    var oneOK = true
    for _ in 0..<50 where (try? SecureRandom.index(1)) != 0 { oneOK = false }
    var rangeOK = true
    for _ in 0..<500 { if let v = try? SecureRandom.index(256), !(0..<256).contains(v) { rangeOK = false } }
    var counts = [Int](repeating: 0, count: 6)
    for _ in 0..<6000 { if let v = try? SecureRandom.index(6), v >= 0, v < 6 { counts[v] += 1 } else { rangeOK = false } }
    let uniformEnough = counts.allSatisfy { $0 >= 800 && $0 <= 1200 } && counts.reduce(0, +) == 6000
    var values = Array(0..<64)
    try? SecureRandom.shuffle(&values)
    let shuffleOK = values.sorted() == Array(0..<64)
    var single = [7]
    try? SecureRandom.shuffle(&single)
    let singleOK = single == [7]
    check("security 43: SecureRandom uses SecRandomCopyBytes with unbiased rejection sampling and index/shuffle bounds", usesSecRandom && noInsecure && rejectedZero && rejectedBig && oneOK && rangeOK && uniformEnough && shuffleOK && singleOK)
}
do {
    // 44
    let s = mainSource
    let timerGuards = s.contains("guard self.revealSerial == serial, self.passwordGeneration == generation else { return }")
        && s.contains("passwordGeneration &+= 1") && s.contains("activePolicy = nil")
        && s.contains("guard self.sessionActive else { return }")
        && s.contains("revealTimer?.invalidate()\n        revealTimer = nil\n        timedRevealActive = false\n        hintCharacters = nil\n        autoSubmitted = false\n\n        for index in activePassword.indices")
        && s.contains("if timedRevealActive {\n            endTimedReveal(restoreHidden: true)\n            focusTypingFieldIfAllowed()")
        && s.contains("if key == \"strictMode\" && on {\n            endTimedReveal(restoreHidden: true)")
        && s.contains("self.focusTypingFieldIfAllowed()")
        && s.contains("private func focusTypingFieldIfAllowed()")
    let revealDoesNotCount = s.contains("engine.recordReveal(passwordVisible: false)") && engineSource.contains("guard !passwordVisible else { return }") && s.contains("engine.recordHint(passwordVisible: false)") && engineSource.contains("func recordReveal(passwordVisible: Bool)")
    if ProcessInfo.processInfo.environment["PD_DEBUG"] == "1" {
        let g1 = s.contains("guard self.revealSerial == serial, self.passwordGeneration == generation else { return }")
        let g2 = s.contains("passwordGeneration &+= 1") && s.contains("activePolicy = nil")
        let g3 = s.contains("guard self.sessionActive else { return }")
        let g4 = s.contains("revealTimer?.invalidate()\n        revealTimer = nil\n        timedRevealActive = false\n        hintCharacters = nil\n        autoSubmitted = false\n\n        for index in activePassword.indices")
        let g5 = s.contains("if timedRevealActive {\n            endTimedReveal(restoreHidden: true)\n            focusTypingFieldIfAllowed()")
        let g6 = s.contains("if key == \"strictMode\" && on {\n            endTimedReveal(restoreHidden: true)") && s.contains("guard sessionActive, !activePassword.isEmpty, !settings.training.strictMode, !passwordVisible else { return }")
        let r1 = s.contains("engine.recordReveal(passwordVisible: false)") && s.contains("engine.recordHint(passwordVisible: false)")
        let r2 = engineSource.contains("guard !passwordVisible else { return }") && engineSource.contains("func recordReveal(passwordVisible: Bool)")
        print("DBG44 guards=\(timerGuards) reveal=\(revealDoesNotCount) g1=\(g1) g2=\(g2) g3=\(g3) g4=\(g4) g5=\(g5) g6=\(g6) r1=\(r1) r2=\(r2)")
    }
    check("security 44: timed reveals are serial-guarded per password generation, cancelled on forget/replace/strict, and never count as blind reps", timerGuards && revealDoesNotCount)
}
do {
    // 45
    let s = mainSource
    let confirmLogic = s.contains("let practicedOrCopied = sessionActive && (engine.totalAttempts > 0 || passwordCopied)")
        && s.contains("if practicedOrCopied && settings.training.confirmBeforeReplacing {")
        && s.contains("let shouldAsk = settings.training.askBeforeForgetting || !settings.training.autoForgetOnCompletion")
        && s.contains("if shouldAsk {")
    let askNeverShowsPassword = s.contains("// completion screen itself must never contain the password.")
        && s.contains("completionPromptLabel.stringValue = \"Are you ready to forget this password?\"")
        && s.contains("keepPracticingPressed")
        && s.contains("forgetCompletedPressed")
    let forgottenMessage = s.contains("completionRemovedLabel.stringValue = \"Password removed from Passdrill.\"") && s.contains("completionTitleLabel.stringValue = \"Password forgotten.\"") && s.contains("completionTitleLabel.stringValue = \"You've got it.\"")
    let autoForget = TrainingOptions().autoForgetOnCompletion == true && TrainingOptions().askBeforeForgetting == false && TrainingOptions().confirmBeforeReplacing == true
    check("security 45: replacement asks only for practiced/copied passwords, completion asks before keeping the secret, and auto-forget is the default", confirmLogic && askNeverShowsPassword && forgottenMessage && autoForget)
}
do {
    // 46 (1.1.2): small instructional labels use readable muted text, never low-contrast subtle.
    let oldInstructional = mainSource.contains("size: 10.5, color: Palette.subtle") || mainSource.contains("symbolPresetInfoLabel.textColor = Palette.subtle")
    let mutedInstructional = mainSource.contains("size: 10.5, color: Palette.muted") && mainSource.contains("symbolPresetInfoLabel.textColor = Palette.muted") && mainSource.contains("placeholderLabel.textColor = Palette.muted")
    check("security 46: small instructional and symbol guidance labels avoid low-contrast subtle text", !oldInstructional && mutedInstructional)
}

// =========================================================================
// CUSTOM PASSWORD ENTRY (1.1.1)
// =========================================================================

do {
    let empty = CustomPassword.validationMessage(for: "")
    let spaces = CustomPassword.validationMessage(for: "   ")
    let ok = CustomPassword.validationMessage(for: "My Own Pass 42!")
    let min = CustomPassword.validationMessage(for: "x")
    check("custom 1: empty or whitespace-only input is rejected, real passwords are accepted", empty == "Enter the password you want to practice." && spaces == empty && ok == nil && min == nil && CustomPassword.maxLength == 128)
}
do {
    let nonAscii = CustomPassword.validationMessage(for: "pässwörd")
    let emoji = CustomPassword.validationMessage(for: "pass🔒")
    let newline = CustomPassword.validationMessage(for: "abc\ndef")
    let tooLong = CustomPassword.validationMessage(for: String(repeating: "a", count: 129))
    let atLimit = CustomPassword.validationMessage(for: String(repeating: "a", count: 128))
    let withSpace = CustomPassword.validationMessage(for: " correct horse battery staple ")
    check("custom 2: only printable ASCII up to 128 characters is accepted (spaces allowed)", nonAscii == "Use printable ASCII characters only (letters, numbers, symbols and spaces)." && emoji == nonAscii && newline == nonAscii && tooLong == "Use 128 characters or fewer." && atLimit == nil && withSpace == nil && CustomPassword.bytes(for: "My Own Pass 42!") == Array("My Own Pass 42!".utf8) && CustomPassword.bytes(for: "abc").count == 3)
}
do {
    let s = mainSource
    let overlay = s.contains("private func buildCustomEntryOverlay()") && s.contains("customPasswordField = NSSecureTextField()") && s.contains("customPasswordField.setAccessibilityLabel(\"Password to practice\")") && s.contains("Use my own password")
    let customInstall = s.contains("CustomPassword.validationMessage(for: text)") && s.contains("let bytes = CustomPassword.bytes(for: text)") && s.contains("installActivePassword(bytes: bytes, policy: nil, focus: true)")
    let scrubbed = s.contains("customPasswordField?.stringValue = \"\"") && s.contains("hideCustomPasswordEntry(focusTyping: false)") && s.contains("func wipeSecretState() {\n        scrubSecrets()\n        hideCustomPasswordEntry(focusTyping: false)") && s.contains("if customEntryOverlay != nil && !customEntryOverlay.isHidden {\n            cancelCustomPasswordEntry(nil)")
    let confirmation = s.contains("pendingReplacementIsCustom") && s.contains("if replaceWithCustom {\n            installCustomPassword()\n        } else {\n            performGeneration(focus: true)\n        }")
    let notPersisted = !settingsSource.contains("customPassword") && !allowlist.contains("customPassword") && !settingsSource.contains("ownPassword") && !s.contains("print(customPasswordField") && !s.contains("UserDefaults")
    check("custom 3: own password entry is memory-only, uses a secure field, is scrubbed on clear/close, and honours replace confirmation", overlay && customInstall && scrubbed && confirmation && notPersisted)
}

print("LOGIC SUMMARY passed=\(passed) failed=\(failed)")
exit(failed == 0 ? 0 : 1)

func bytesDiffer(_ policy: PasswordPolicy) -> Bool {
    guard let a = try? PasswordGenerator.generate(policy), let b = try? PasswordGenerator.generate(policy) else { return false }
    return a != b
}
