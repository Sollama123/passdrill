// Logic and offscreen UI checks. No window is ever shown, preferences live in a
// throwaway suite and the clipboard is a private pasteboard. Prints no secrets.
// PASSDRILL_SHOTS=<dir> also writes PNGs of each screen (light and dark).
import Cocoa

var failures = 0
var checks = 0
func check(_ name: String, _ condition: Bool) {
    checks += 1
    if !condition { failures += 1; print("FAIL  \(name)") }
}

// Words
check("word list is large", passphraseWords.count >= 2048)
check("words are unique", Set(passphraseWords).count == passphraseWords.count)
check("words are 3-7 lowercase letters", passphraseWords.allSatisfy { (3...7).contains($0.count) && $0.utf8.allSatisfy { (97...122).contains($0) } })

// Random source
var seen = [Int](repeating: 0, count: 10)
for _ in 0..<20_000 { seen[try SecureRandom.index(10)] += 1 }
check("index is roughly uniform", seen.allSatisfy { (1700...2300).contains($0) })

// Generator
for length in [6, 16, 64] {
    var policy = PasswordPolicy()
    policy.length = length
    let groups = policy.characterGroups
    let alphabet = Set(groups.flatMap { $0 })
    var good = true
    for _ in 0..<200 {
        let p = try PasswordGenerator.generate(policy)
        good = good && p.count == length && p.allSatisfy(alphabet.contains)
            && groups.allSatisfy { g in p.contains { g.contains($0) } }
    }
    check("random \(length): length, alphabet, every category", good)
}
var none = PasswordPolicy()
(none.lowercase, none.uppercase, none.digits, none.symbols) = (false, false, false, false)
check("no category is rejected", none.validationMessage != nil && (try? PasswordGenerator.generate(none)) == nil)
var pin = none
pin.digits = true
pin.length = 6
pin.excludeAmbiguous = false
check("pin entropy is exact", abs(pin.entropyBits - 6 * log2(10.0)) < 1e-9)
var two = none
(two.lowercase, two.digits, two.excludeAmbiguous, two.length) = (true, true, false, 6)
let exact: Double = pow(36.0, 6.0) - pow(26.0, 6.0) - pow(10.0, 6.0)
check("inclusion-exclusion matches count", abs(two.entropyBits - log2(exact)) < 1e-9)

for _ in 0..<200 {
    let p = String(decoding: try PasswordGenerator.passphrase(words: 5), as: UTF8.self)
    let parts = p.dropLast().lowercased().split(separator: "-").map(String.init)
    if parts.count != 5 || !p.first!.isUppercase || !p.last!.isNumber || !parts.allSatisfy(passphraseWords.contains) {
        check("passphrase shape", false)
        break
    }
}
check("own password validation", CustomPassword.validationMessage(for: Array("   ".utf8)) != nil
      && CustomPassword.validationMessage(for: Array("é".utf8)) != nil
      && CustomPassword.validationMessage(for: [UInt8](repeating: 65, count: 129)) != nil
      && CustomPassword.validationMessage(for: Array(" a b ".utf8)) == nil)
var buffer: [UInt8] = [1, 2, 3]
wipe(&buffer)
check("wipe empties", buffer.isEmpty)

// Chunks
func sizes(_ s: String, _ phrase: Bool) -> [Int] { TrainingEngine.chunks(Array(s.utf8), isPhrase: phrase).map(\.count) }
check("fours", sizes("abcdefghijklmnop", false) == [4, 4, 4, 4])
check("no lone character", sizes("abcdefghi", false) == [4, 5])
check("phrase splits on separators", sizes("Ab-cde-f7", true) == [3, 4, 2])
check("chunks of one byte", sizes("a", false) == [1])

// Engine
func advance(_ e: inout TrainingEngine, _ n: Int) { for _ in 0..<n { e.attempt(correct: true) } }
var e = TrainingEngine(chunkCount: 6)
check("starts visible", e.stage == .copy && e.hiddenChunks == 0)
advance(&e, 2)
check("then fades", e.stage == .fade(step: 1) && e.hiddenChunks == 2)
advance(&e, 1)
check("fades further", e.hiddenChunks == 3)
advance(&e, 2)
check("then recall, all hidden", e.stage == .recall && e.hiddenChunks == 6)
advance(&e, 2)
e.attempt(correct: false)
check("a miss resets the streak", e.stage == .recall && e.streak == 0)
e.attempt(correct: false)
check("two misses bring cues back", e.stage == .fade(step: 3) && e.hiddenChunks < 6)
advance(&e, 1)
e.peek()
advance(&e, 1)
check("a peeked attempt does not count", e.stage == .recall && e.streak == 0)
advance(&e, 3)
check("then a pause", e.stage == .wait)
e.attempt(correct: true)
check("no attempts while pausing", e.stage == .wait)
e.endPause()
e.attempt(correct: false)
check("missing the delayed check returns to recall", e.stage == .recall)
advance(&e, 3); e.endPause(); advance(&e, 1)
check("learned after delayed check", e.stage == .learned && e.delayedCheckPassed && e.stepsDone == e.totalSteps)
var one = TrainingEngine(chunkCount: 1)
advance(&one, 2)
check("single chunk skips fading", one.stage == .recall)
advance(&one, 3); one.skipDelayedCheck()
check("skip is recorded", one.stage == .learned && !one.delayedCheckPassed)

// Settings
let suite = "passdrill.tests.\(ProcessInfo.processInfo.processIdentifier)"
let defaults = UserDefaults(suiteName: suite)!
defaults.removePersistentDomain(forName: suite)
defaults.set(24, forKey: "passdrill.pref.length")
defaults.set(true, forKey: "passdrill.pref.numbersOnly")
defaults.set(3, forKey: "passdrill.pref.symbolPreset")
defaults.set(5, forKey: "passdrill.pref.grouping")
defaults.set(999, forKey: "passdrill.pref.words")
var s = AppSettings.load(defaults)
check("1.x settings carry over", s.policy.length == 24 && s.policy.symbolPreset == .simple && s.policy.digits && !s.policy.lowercase)
check("bad values are clamped", s.words == Passphrase.counts.upperBound)
s.policy.lowercase = true
s.save(defaults)
check("PIN migration does not override later choices", AppSettings.load(defaults) == s)
check("unused 1.x keys are kept", defaults.object(forKey: "passdrill.pref.grouping") != nil)
defaults.removePersistentDomain(forName: suite)

// Offscreen app
_ = NSApplication.shared
let board = NSPasteboard(name: NSPasteboard.Name(suite))
let ui = PassdrillApp(defaults: defaults, pasteboard: board)
ui.makeWindow()

func shot(_ name: String) {
    guard let dir = ProcessInfo.processInfo.environment["PASSDRILL_SHOTS"], let view = ui.window.contentView else { return }
    for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
        ui.window.appearance = NSAppearance(named: appearance)
        view.layoutSubtreeIfNeeded()
        view.appearance = ui.window.appearance
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.windowBackgroundColor.setFill()
            view.bounds.fill()
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)-\(suffix).png"))
    }
}

func type(_ bytes: [UInt8], into view: SecretInput) {
    view.insertText(String(decoding: bytes, as: UTF8.self), replacementRange: NSRange())
}

check("window is private", ui.window.sharingType == .none && !ui.window.isRestorable && ui.window.title == "Passdrill")
check("a password is ready at launch", !ui.secret.isEmpty)
func allControls(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + allControls($0) } }
check("a passphrase is drawn without extra gaps", allControls(ui.window.contentView!).compactMap { $0 as? SecretDisplay }.contains { !$0.gaps })
let modes = allControls(ui.window.contentView!).compactMap { $0 as? NSSegmentedControl }[0]
func select(_ mode: Int) { modes.selectedSegment = mode; modes.sendAction(modes.action, to: modes.target) }
select(1)
let lengthSlider = allControls(ui.window.contentView!).compactMap { $0 as? NSSlider }.first { $0.maxValue == 64 }!
lengthSlider.integerValue = 64
lengthSlider.sendAction(lengthSlider.action, to: lengthSlider.target)
check("random mode makes the chosen length", ui.secret.count == 64)
func displays() -> [SecretDisplay] { allControls(ui.window.contentView!).compactMap { $0 as? SecretDisplay } }
check("random characters are drawn in spaced parts", displays().contains { $0.gaps && $0.spokenVisibleText.count > 64 })
shot("1b-random")
func fits() -> Bool {
    ui.window.contentView!.layoutSubtreeIfNeeded()
    let bounds = ui.window.contentView!.bounds
    return bounds.width == 576 && allControls(ui.window.contentView!).filter { !$0.isHiddenOrHasHiddenAncestor && $0 is NSControl }
        .allSatisfy { bounds.contains($0.convert($0.bounds, to: ui.window.contentView!).insetBy(dx: 3, dy: 3)) }
}
check("longest random setup fits the window", fits())
select(2)
type(Array(String(repeating: "Ab3$", count: 32).utf8), into: ui.ownInput)
ui.startPractice()
check("own 128-character password practises", ui.secret.count == 128 && ui.ownInput.bytes.isEmpty)
check("longest practice screen fits the window", fits())
shot("2b-long")
ui.skipPause()
check("skip does nothing before the pause", ui.engine?.stage == .copy)
let stop = allControls(ui.window.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "Stop and forget" }!
stop.performClick(nil)
check("stop forgets", ui.secret.isEmpty && ui.engine == nil)
select(0)
shot("1-setup")
ui.copyPassword()
check("copy is concealed", board.string(forType: .string) != nil
      && board.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) == true)
ui.clearClipboard()
check("clipboard is cleared", board.string(forType: .string) == nil)
ui.copyPassword()
board.clearContents()
board.setString("someone else's", forType: .string)
ui.clearClipboard()
check("another app's clipboard is left alone", board.string(forType: .string) == "someone else's")
let kept = ui.secret
var asked = 0
ui.confirmReplace = { asked += 1; return false }
select(1)
check("a copied password is not replaced without consent", asked == 1 && ui.secret == kept && modes.selectedSegment == 0)
ui.confirmReplace = { true }
ui.hideContent()
ui.startPractice()
check("Return on the cover only uncovers", ui.engine == nil)
check("menu builds", ui.makeMenu().items.count == 4)

ui.startPractice()
check("practice starts", ui.engine?.stage == .copy)
shot("2-copy")
func returnKey() -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: ui.window.windowNumber,
                     context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
}
check("no hidden default button steals Return while practising", !ui.window.performKeyEquivalent(with: returnKey()))
type([121], into: ui.input)
ui.input.keyDown(with: returnKey())
check("Return submits", ui.input.bytes.isEmpty && ui.engine?.attempts == 1)
type([120], into: ui.input)
check("input never exposes text to accessibility", ui.input.accessibilityValue() as? String == "1 characters typed")
ui.submit()
check("wrong attempt counted and input cleared", ui.engine?.mistakes == 2 && ui.input.bytes.isEmpty)
for _ in 0..<2 { type(ui.secret, into: ui.input); ui.submit() }
check("advances to gaps", ui.engine?.stage == .fade(step: 1))
check("copy is off once recalling", !ui.validateMenuItem(NSMenuItem(title: "", action: #selector(PassdrillApp.copyPassword), keyEquivalent: "")))
shot("3-gaps")
for _ in 0..<10 where ui.engine?.stage != .wait { type(ui.secret, into: ui.input); ui.submit() }
check("reaches the pause", ui.engine?.stage == .wait)
shot("4-pause")
ui.hideContent()
type(ui.secret, into: ui.input)
shot("6-covered")
check("menu cannot act under the cover", !ui.validateMenuItem(NSMenuItem(title: "", action: NSSelectorFromString("peek"), keyEquivalent: "")))
ui.endPause()
check("typing during the pause is dropped", ui.input.bytes.isEmpty && ui.engine?.stage == .delayed)
(ui.window.contentView!.subviews.last as! CoverView).onDismiss?()
ui.skipPause()
check("finishing forgets everything", ui.secret.isEmpty && ui.engine == nil && ui.input.bytes.isEmpty)
check("a skipped delayed check is not called known", ui.doneTitle.stringValue == "Learned, not yet checked.")
shot("5-done")
ui.hideContent()
let stopItem = ui.makeMenu().items[1].submenu!.items.last!
_ = NSApp.sendAction(stopItem.action!, to: stopItem.target, from: stopItem)
check("stop and forget never leaves focus under the cover", ui.window.contentView!.subviews.last!.isHidden)

print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
