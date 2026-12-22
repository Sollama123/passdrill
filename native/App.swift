import Cocoa

/// Opaque cover over the window while the app is in the background or idle.
final class CoverView: NSView {
    var onDismiss: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        let text = NSAttributedString(string: "Hidden. Click or press a key to continue.", attributes: [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.secondaryLabelColor
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
    override func mouseDown(with event: NSEvent) { onDismiss?() }
    override func keyDown(with event: NSEvent) { onDismiss?() }
}

final class PassdrillApp: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    static let contentWidth: CGFloat = 512

    private let defaults: UserDefaults
    private let pasteboard: NSPasteboard
    private(set) var settings: AppSettings

    // Secret state. Never written anywhere.
    private(set) var secret: [UInt8] = []
    private var chunks: [Range<Int>] = []
    private var isPhrase = false
    private(set) var engine: TrainingEngine?
    private var peeking = false
    private var copied = false // may already be set on a site, so ask before replacing it
    lazy var confirmReplace: () -> Bool = {
        let alert = NSAlert()
        alert.messageText = "Replace the password you copied?"
        alert.informativeText = "Passdrill cannot bring it back. If you already set it somewhere, keep it and practise it."
        alert.addButton(withTitle: "Keep It")
        alert.addButton(withTitle: "Replace")
        return alert.runModal() == .alertSecondButtonReturn
    }

    private var clipboardChange: Int?
    private var clipboardTimer: Timer?
    private var tickTimer: Timer?
    private var pauseEnd = Date()
    private var lastActivity = Date()

    private(set) var window: NSWindow!
    private let cover = CoverView()

    // Setup screen
    private var setupScreen: NSStackView!
    private var modeControl: NSSegmentedControl!
    let preview = SecretDisplay()
    private var strengthLabel: NSTextField!
    private var wordsRow: NSStackView!
    private var wordsSlider: NSSlider!
    private var wordsValue: NSTextField!
    private var randomRows: NSStackView!
    private var lengthSlider: NSSlider!
    private var lengthValue: NSTextField!
    private var categoryChecks: [NSButton] = []
    private var symbolPicker: NSPopUpButton!
    let ownInput = SecretInput()
    private var newButton: NSButton!
    private var setupCopyButton: NSButton!
    private var startButton: NSButton!
    private var setupMessage: NSTextField!

    // Practice screen
    private var practiceScreen: NSStackView!
    private var stageTitle: NSTextField!
    private var stageHint: NSTextField!
    private var progress: NSProgressIndicator!
    let practiceDisplay = SecretDisplay()
    let input = SecretInput()
    private(set) var feedback: NSTextField!
    private var capsLabel: NSTextField!
    private var peekButton: NSButton!
    private var skipButton: NSButton!
    private var practiceCopyButton: NSButton!
    private var maskCheck: NSButton!

    // Done screen
    private var doneScreen: NSStackView!
    private(set) var doneTitle: NSTextField!
    private var doneStats: NSTextField!
    private var doneButton: NSButton!

    init(defaults: UserDefaults = .standard, pasteboard: NSPasteboard = .general) {
        self.defaults = defaults
        self.pasteboard = pasteboard
        settings = AppSettings.load(defaults)
        super.init()
    }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        makeWindow()
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .mouseMoved, .scrollWheel]) { [weak self] event in
            self?.lastActivity = Date()
            self?.updateCapsLock(event.modifierFlags)
            return event
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
        window.center()
        window.setFrameAutosaveName("PassdrillWindow")
        window.makeKeyAndOrderFront(nil)
        if settings.mode == .own { window.makeFirstResponder(ownInput) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationDidResignActive(_ notification: Notification) { hideContent() }
    func applicationDidBecomeActive(_ notification: Notification) { revealContent() }

    func applicationWillTerminate(_ notification: Notification) {
        forget()
        ownInput.clear()
    }

    private func tick() {
        if settings.autoHideSeconds > 0, engine?.stage != .wait, Date().timeIntervalSince(lastActivity) >= Double(settings.autoHideSeconds),
           !secret.isEmpty || !ownInput.bytes.isEmpty {
            hideContent()
        }
        if engine?.stage == .wait {
            if Date() >= pauseEnd {
                endPause()
                lastActivity = Date()
                refreshPractice()
                announce("Pause over. Type the password from memory.")
            } else {
                refreshPause()
            }
        }
    }

    /// The hidden field keeps focus during the pause, so drop anything typed into it.
    func endPause() {
        input.clear()
        engine?.endPause()
    }

    // MARK: Window and views

    func makeWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 576, height: 600),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: true)
        window.title = "Passdrill"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        // Keeps the window out of screenshots and most screen sharing. Newer
        // macOS capture APIs can ignore this, so it is not a guarantee.
        window.sharingType = .none

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 576, height: 600))
        window.contentView = content

        buildSetup()
        buildPractice()
        buildDone()
        for screen in [setupScreen!, practiceScreen!, doneScreen!] {
            content.addSubview(screen)
            NSLayoutConstraint.activate([
                screen.topAnchor.constraint(equalTo: content.topAnchor, constant: 28),
                screen.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                screen.widthAnchor.constraint(equalToConstant: Self.contentWidth)
            ])
        }
        cover.frame = content.bounds
        cover.autoresizingMask = [.width, .height]
        cover.isHidden = true
        cover.onDismiss = { [weak self] in self?.revealContent() }
        content.addSubview(cover)

        preview.accessibilityText = "New password, not read aloud. Press Command I to hear it spelled."
        show(setupScreen)
        refreshSetupControls()
        newPassword()
    }

    private func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 12) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = vertical ? .vertical : .horizontal
        stack.alignment = vertical ? .leading : .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    /// Full-width arranged subviews.
    private func column(_ views: [NSView], spacing: CGFloat = 14) -> NSStackView {
        let column = stack(views, spacing: spacing)
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        return column
    }

    private func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = secondary ? .secondaryLabelColor : .labelColor
        label.isSelectable = false
        label.preferredMaxLayoutWidth = Self.contentWidth
        return label
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    private func slider(_ range: ClosedRange<Int>, _ name: String, _ action: Selector) -> (NSSlider, NSTextField, NSStackView) {
        let slider = NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound),
                              maxValue: Double(range.upperBound), target: self, action: action)
        slider.setAccessibilityLabel(name)
        slider.widthAnchor.constraint(equalToConstant: 320).isActive = true
        let value = label("")
        let title = label(name)
        title.widthAnchor.constraint(equalToConstant: 60).isActive = true
        return (slider, value, stack([title, slider, value], vertical: false))
    }

    private func buildSetup() {
        modeControl = NSSegmentedControl(labels: ["Passphrase", "Random characters", "My own"],
                                         trackingMode: .selectOne, target: self, action: #selector(modeChanged))
        modeControl.setAccessibilityLabel("Kind of password")

        (wordsSlider, wordsValue, wordsRow) = slider(Passphrase.counts, "Words", #selector(generatorChanged))
        let (length, value, lengthRow) = slider(PasswordPolicy.lengths, "Length", #selector(generatorChanged))
        (lengthSlider, lengthValue) = (length, value)

        categoryChecks = ["a–z", "A–Z", "0–9", "Symbols", "Skip look-alikes (0 O 1 l I)"].map {
            NSButton(checkboxWithTitle: $0, target: self, action: #selector(generatorChanged))
        }
        symbolPicker = NSPopUpButton()
        symbolPicker.addItems(withTitles: SymbolPreset.allCases.map(\.title))
        symbolPicker.target = self
        symbolPicker.action = #selector(generatorChanged)
        symbolPicker.setAccessibilityLabel("Symbol set")
        randomRows = stack([lengthRow, stack(Array(categoryChecks[0..<4]), vertical: false, spacing: 16),
                            stack([categoryChecks[4], symbolPicker], vertical: false, spacing: 16)])

        ownInput.allowsPaste = true
        ownInput.placeholder = "Type or paste your password, then press Return"
        ownInput.setAccessibilityLabel("Your password")
        ownInput.onSubmit = { [weak self] in self?.startPractice() }
        ownInput.onChange = { [weak self] in self?.refreshOwnStrength() }
        ownInput.onMessage = { [weak self] in self?.setupMessage.stringValue = $0 }

        strengthLabel = label("", secondary: true)
        setupMessage = label("", secondary: true)
        newButton = button("New", #selector(newPressed))
        setupCopyButton = button("Copy", #selector(copyPassword))
        startButton = button("Start practising", #selector(startPressed))
        startButton.keyEquivalent = "\r"
        startButton.controlSize = .large

        setupScreen = column([
            label("Learn a password by heart", size: 22, weight: .bold),
            modeControl, preview, ownInput, strengthLabel, wordsRow, randomRows,
            stack([startButton, newButton, setupCopyButton], vertical: false),
            setupMessage,
            label("Nothing is saved or sent. Set the password where you need it (Copy helps), then learn it here.",
                  size: 12, secondary: true)
        ])
    }

    private func buildPractice() {
        stageTitle = label("", size: 20, weight: .bold)
        stageHint = label("", secondary: true)
        progress = NSProgressIndicator()
        progress.isIndeterminate = false
        progress.setAccessibilityLabel("Progress")

        input.setAccessibilityLabel("Type the password")
        input.placeholder = "Type it, then press Return"
        input.onSubmit = { [weak self] in self?.submit() }
        input.onMessage = { [weak self] in self?.setFeedback($0, .secondaryLabelColor) }

        feedback = label("", weight: .medium)
        capsLabel = label("Caps Lock is on", size: 12, weight: .semibold)
        capsLabel.textColor = .systemOrange
        capsLabel.isHidden = true

        maskCheck = NSButton(checkboxWithTitle: "Hide what I type", target: self, action: #selector(maskChanged))
        peekButton = button("Peek", #selector(peek))
        skipButton = button("Skip the last check", #selector(skipPause))
        practiceCopyButton = button("Copy", #selector(copyPassword))

        practiceScreen = column([
            stageTitle, stageHint, progress, practiceDisplay, input, feedback, capsLabel,
            stack([peekButton, practiceCopyButton, skipButton, maskCheck], vertical: false),
            stack([button("Stop and forget", #selector(forgetPressed))], vertical: false)
        ])
    }

    private func buildDone() {
        doneTitle = label("", size: 26, weight: .bold)
        doneStats = label("")
        doneButton = button("Learn another", #selector(forgetPressed))
        doneButton.keyEquivalent = "\r"
        doneScreen = column([
            doneTitle,
            doneStats,
            label("Passdrill has forgotten the password.", weight: .semibold),
            label("Memory fades fastest at first. Use it again later today, tomorrow, in three days and in a week. "
                  + "Each time you recall it without looking, it lasts longer.", secondary: true),
            stack([doneButton], vertical: false)
        ])
    }

    private func show(_ screen: NSStackView) {
        for other in [setupScreen, practiceScreen, doneScreen] { other?.isHidden = other !== screen }
    }

    // MARK: Setup

    private func refreshSetupControls() {
        let p = settings.policy
        modeControl.selectedSegment = settings.mode.rawValue
        wordsSlider.integerValue = settings.words
        wordsValue.stringValue = "\(settings.words)"
        lengthSlider.integerValue = p.length
        lengthValue.stringValue = "\(p.length)"
        for (check, on) in zip(categoryChecks, [p.lowercase, p.uppercase, p.digits, p.symbols, p.excludeAmbiguous]) {
            check.state = on ? .on : .off
        }
        symbolPicker.selectItem(at: p.symbolPreset.rawValue)
        symbolPicker.isEnabled = p.symbols

        let own = settings.mode == .own
        preview.isHidden = own
        ownInput.isHidden = !own
        newButton.isHidden = own
        setupCopyButton.isHidden = own
        wordsRow.isHidden = settings.mode != .passphrase
        randomRows.isHidden = settings.mode != .random
    }

    private func mayReplace() -> Bool { !copied || confirmReplace() }

    @objc private func modeChanged() {
        guard mayReplace() else { return refreshSetupControls() }
        settings.mode = AppSettings.Mode(rawValue: modeControl.selectedSegment) ?? .passphrase
        ownInput.clear()
        settingsChanged()
        if settings.mode == .own { window.makeFirstResponder(ownInput) }
    }

    @objc private func generatorChanged() {
        let before = settings
        settings.words = wordsSlider.integerValue
        settings.policy.length = lengthSlider.integerValue
        let on = categoryChecks.map { $0.state == .on }
        (settings.policy.lowercase, settings.policy.uppercase, settings.policy.digits, settings.policy.symbols,
         settings.policy.excludeAmbiguous) = (on[0], on[1], on[2], on[3], on[4])
        settings.policy.symbolPreset = SymbolPreset(rawValue: symbolPicker.indexOfSelectedItem) ?? .standard
        guard settings != before else { return } // a slider drag repeats the same value
        guard mayReplace() else { settings = before; return refreshSetupControls() }
        settingsChanged()
    }

    private func settingsChanged() {
        settings.save(defaults)
        refreshSetupControls()
        newPassword()
    }

    @objc private func newPressed() { if mayReplace() { newPassword() } }

    private func newPassword() {
        wipe(&secret)
        copied = false
        clearClipboard()
        preview.clear()
        setupMessage.stringValue = ""
        startButton.isEnabled = true
        setupCopyButton.isEnabled = true
        if settings.mode == .own { return refreshOwnStrength() }
        do {
            let bits: Double
            if settings.mode == .passphrase {
                secret = try PasswordGenerator.passphrase(words: settings.words)
                bits = Passphrase.entropyBits(words: settings.words)
            } else {
                secret = try PasswordGenerator.generate(settings.policy)
                bits = settings.policy.entropyBits
            }
            isPhrase = settings.mode == .passphrase
            chunks = TrainingEngine.chunks(secret, isPhrase: isPhrase)
            preview.show(secret, chunks: chunks, hidden: 0, gaps: !isPhrase)
            strengthLabel.stringValue = "\(Strength.label(bits: bits)) · about \(Int(bits)) bits"
        } catch {
            strengthLabel.stringValue = ""
            setupMessage.stringValue = error.localizedDescription
            startButton.isEnabled = false
            setupCopyButton.isEnabled = false
        }
    }

    /// No bit count for a password a person chose: it cannot be estimated honestly.
    private func refreshOwnStrength() {
        guard settings.mode == .own else { return }
        let count = ownInput.bytes.count
        strengthLabel.stringValue = count > 0 && count < 12
            ? "Short. 12 or more characters is much harder to guess."
            : "Strength of a password you chose can’t be measured reliably."
    }

    // MARK: Practice

    @objc private func startPressed() { startPractice() }

    func startPractice() {
        guard cover.isHidden else { return revealContent() }
        if settings.mode == .own {
            if let message = CustomPassword.validationMessage(for: ownInput.bytes) {
                setupMessage.stringValue = message
                announce(message)
                return
            }
            wipe(&secret)
            secret = ownInput.bytes
            ownInput.clear()
            isPhrase = secret.filter { " -_.".utf8.contains($0) }.count >= 2
            chunks = TrainingEngine.chunks(secret, isPhrase: isPhrase)
        }
        guard !secret.isEmpty else { return }
        preview.clear()
        engine = TrainingEngine(chunkCount: chunks.count)
        peeking = false
        input.clear()
        setFeedback("", .labelColor)
        show(practiceScreen)
        refreshPractice()
        window.makeFirstResponder(input)
    }

    private func refreshPractice() {
        guard let engine = engine else { return }
        let waiting = engine.stage == .wait
        switch engine.stage {
        case .copy:
            stageTitle.stringValue = "1. Copy it"
            stageHint.stringValue = (isPhrase ? "Type it exactly as shown." : "Type it part by part. Don’t type the gaps.")
                + " \(TrainingEngine.copyGoal - engine.streak) to go."
        case .fade:
            stageTitle.stringValue = "2. Fill the gaps"
            stageHint.stringValue = "Type the whole password. The dotted parts come from memory."
        case .recall:
            stageTitle.stringValue = "3. From memory"
            stageHint.stringValue = "\(TrainingEngine.recallGoal - engine.streak) correct in a row to go."
        case .wait:
            stageTitle.stringValue = "4. Let it settle"
        case .delayed:
            stageTitle.stringValue = "4. One last time"
            stageHint.stringValue = "Type it from memory once more."
        case .learned:
            return finish()
        }
        progress.maxValue = Double(engine.totalSteps)
        progress.doubleValue = Double(engine.stepsDone)

        practiceDisplay.show(secret, chunks: chunks, hidden: peeking ? 0 : engine.hiddenChunks, gaps: !isPhrase)
        practiceDisplay.accessibilityText = engine.hiddenChunks == 0 || peeking
            ? "Password shown, not read aloud. Press Command I to hear it spelled."
            : "\(engine.hiddenChunks) of \(chunks.count) parts hidden."
        input.isHidden = waiting
        input.masked = settings.maskTyped
        maskCheck.state = settings.maskTyped ? .on : .off
        peekButton.isHidden = engine.stage == .copy || waiting
        peekButton.title = peeking ? "Hide" : "Peek"
        practiceCopyButton.isHidden = engine.stage != .copy
        skipButton.isHidden = !waiting
        if waiting { refreshPause() }
        updateCapsLock(NSEvent.modifierFlags)
    }

    private func refreshPause() {
        let seconds = max(0, Int(pauseEnd.timeIntervalSinceNow.rounded()))
        stageHint.stringValue = "Look away and think of something else. Last check in \(seconds) s."
    }

    private func setFeedback(_ text: String, _ color: NSColor) {
        feedback.stringValue = text
        feedback.textColor = color
    }

    private func announce(_ text: String) {
        guard let window = window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    func submit() {
        guard let stage = engine?.stage, stage != .wait, cover.isHidden, !input.bytes.isEmpty else { return }
        let correct = input.bytes == secret
        let wrongPart = correct ? nil : chunks.firstIndex { chunk in
            input.bytes.count < chunk.upperBound || input.bytes[chunk] != secret[chunk]
        }
        input.clear()
        let assisted = engine?.peeked == true
        engine?.attempt(correct: correct)
        peeking = false

        let message: String
        if correct {
            message = assisted ? "Correct, but you peeked, so it doesn’t count. Once more." : "Correct."
        } else if let part = wrongPart {
            message = "Not quite. First difference is in part \(part + 1) of \(chunks.count)."
        } else {
            message = "Not quite. There are extra characters at the end."
        }
        setFeedback((correct ? "✓ " : "✗ ") + message, correct ? .systemGreen : .systemRed)
        announce(message)

        if engine?.stage == .wait { pauseEnd = Date().addingTimeInterval(TrainingEngine.pause) }
        refreshPractice()
    }

    @objc private func peek() {
        guard engine != nil else { return }
        peeking.toggle()
        if peeking { engine?.peek() }
        refreshPractice()
        window.makeFirstResponder(input)
    }

    @objc func skipPause() {
        engine?.skipDelayedCheck()
        refreshPractice()
    }

    @objc private func maskChanged() {
        settings.maskTyped = maskCheck.state == .on
        settings.save(defaults)
        input.masked = settings.maskTyped
        window.makeFirstResponder(input)
    }

    private func finish() {
        guard let engine = engine else { return }
        let attempts = "\(engine.attempts) attempt\(engine.attempts == 1 ? "" : "s")"
        let mistakes = "\(engine.mistakes) mistake\(engine.mistakes == 1 ? "" : "s")"
        doneStats.stringValue = "\(attempts), \(mistakes). "
            + (engine.delayedCheckPassed ? "You recalled it after a pause." : "You skipped the check after the pause.")
        doneTitle.stringValue = engine.delayedCheckPassed ? "You know it." : "Learned, not yet checked."
        forget()
        show(doneScreen)
        window.makeFirstResponder(doneButton)
        announce("Finished. Passdrill has forgotten the password.")
    }

    /// Drop the password everywhere Passdrill holds it.
    private func forget() {
        wipe(&secret)
        chunks = []
        engine = nil
        peeking = false
        copied = false
        input.clear()
        practiceDisplay.clear()
        preview.clear()
        clearClipboard()
    }

    @objc private func forgetPressed() {
        revealContent() // nothing left to hide, and focus must not go under the cover
        forget()
        ownInput.clear()
        show(setupScreen)
        newPassword()
        window.makeFirstResponder(settings.mode == .own ? ownInput : nil)
    }

    // MARK: Clipboard

    @objc func copyPassword() {
        guard !secret.isEmpty, engine == nil || engine?.stage == .copy else { return }
        clearClipboard()
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(String(decoding: secret, as: UTF8.self), forType: .string)
        // Asks clipboard managers not to record it (nspasteboard.org).
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        clipboardChange = pasteboard.changeCount
        copied = true
        let timer = Timer(timeInterval: Double(settings.clipboardTimeout), repeats: false) { [weak self] _ in
            self?.clearClipboard()
        }
        RunLoop.main.add(timer, forMode: .common)
        clipboardTimer = timer
        let message = "Copied. The clipboard clears in \(settings.clipboardTimeout) s."
        if engine == nil { setupMessage.stringValue = message } else { setFeedback(message, .secondaryLabelColor) }
        announce(message)
    }

    /// Clears only what Passdrill itself put there.
    func clearClipboard() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        if clipboardChange == pasteboard.changeCount { pasteboard.clearContents() }
        clipboardChange = nil
    }

    // MARK: Privacy, Caps Lock, VoiceOver

    func hideContent() {
        guard window != nil, cover.isHidden else { return }
        if peeking { peek() }
        cover.isHidden = false
        window.makeFirstResponder(cover) // also ends Secure Event Input
    }

    private func revealContent() {
        guard window != nil, !cover.isHidden else { return }
        cover.isHidden = true
        lastActivity = Date()
        if engine != nil { window.makeFirstResponder(input) }
        else if settings.mode == .own && !setupScreen.isHidden { window.makeFirstResponder(ownInput) }
        else { window.makeFirstResponder(nil) }
    }

    private func updateCapsLock(_ flags: NSEvent.ModifierFlags) {
        capsLabel.isHidden = !flags.contains(.capsLock)
        if flags.contains(.capsLock) && settings.mode == .own && engine == nil {
            setupMessage.stringValue = "Caps Lock is on"
        } else if setupMessage.stringValue == "Caps Lock is on" {
            setupMessage.stringValue = ""
        }
    }

    @objc private func spellAloud() {
        let display = engine == nil ? preview : practiceDisplay
        announce(cover.isHidden && !display.isHidden ? display.spokenVisibleText : "Nothing shown.")
    }

    // MARK: Menu

    func makeMenu() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem()
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            item.submenu = menu
            main.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String, _ target: AnyObject? = nil, tag: Int = 0) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            item.tag = tag
            return item
        }
        func choices(_ title: String, _ options: [Int], _ action: Selector) -> NSMenuItem {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            for seconds in options {
                menu.addItem(item(seconds == 0 ? "Never" : "\(seconds) seconds", action, "", self, tag: seconds))
            }
            parent.submenu = menu
            return parent
        }
        submenu("Passdrill", [
            choices("Clear Clipboard After", AppSettings.clipboardOptions, #selector(setClipboardTimeout(_:))),
            choices("Hide When Idle After", AppSettings.autoHideOptions, #selector(setAutoHide(_:))),
            .separator(),
            item("Hide Passdrill", #selector(NSApplication.hide(_:)), "h"),
            item("Quit Passdrill", #selector(NSApplication.terminate(_:)), "q")
        ])
        submenu("Password", [
            item("Copy", #selector(copyPassword), "C", self),
            item("Peek or Hide", #selector(peek), "p", self),
            item("Spell Visible Password Aloud", #selector(spellAloud), "i", self),
            item("Stop and Forget", #selector(forgetPressed), "l", self)
        ])
        submenu("Edit", [item("Paste", #selector(SecretInput.paste(_:)), "v")])
        submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w")
        ])
        return main
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(setClipboardTimeout(_:)): item.state = item.tag == settings.clipboardTimeout ? .on : .off
        case #selector(setAutoHide(_:)): item.state = item.tag == settings.autoHideSeconds ? .on : .off
        case #selector(copyPassword): return cover.isHidden && !secret.isEmpty && (engine == nil || engine?.stage == .copy)
        case #selector(peek): return cover.isHidden && engine != nil && engine?.stage != .copy && engine?.stage != .wait
        default: break
        }
        return true
    }

    @objc private func setClipboardTimeout(_ item: NSMenuItem) {
        settings.clipboardTimeout = item.tag
        settings.save(defaults)
    }

    @objc private func setAutoHide(_ item: NSMenuItem) {
        settings.autoHideSeconds = item.tag
        settings.save(defaults)
    }
}
