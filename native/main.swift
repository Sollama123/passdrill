import Cocoa
import Security

// MARK: - Dedicated typing input
//
// The typing field is a plain NSTextView subclass owned by Passdrill rather
// than a field editor, so paste, drag-and-drop, copying and context menus are
// rejected by the input itself (not by guessing from length changes). The
// text view only ever shows bullets while masked; the real attempt lives in
// `realText` and is never written to disk or logs.

final class TypingTextView: NSTextView {
    var isMasked = true { didSet { render() } }
    var allowBackspace = true

    var onChange: (() -> Void)?
    var onInsert: (() -> Void)?
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?
    var onBlockedInput: ((String) -> Void)?
    var onBackspaceDenied: (() -> Void)?
    var onFlagsChanged: (() -> Void)?
    var onFocusChange: ((Bool) -> Void)?

    private(set) var realText: String = ""

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    // MARK: Text management

    private func render() {
        let font = self.font ?? NSFont.monospacedSystemFont(ofSize: 20, weight: .medium)
        let shown = isMasked ? String(repeating: "•", count: realText.count) : realText
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: Palette.text,
            .kern: isMasked ? 2.0 : 0.8
        ]
        let attributed = NSAttributedString(string: shown, attributes: attrs)
        textStorage?.setAttributedString(attributed)
        let length = (shown as NSString).length
        setSelectedRange(NSRange(location: length, length: 0))
        scrollRangeToVisible(NSRange(location: length, length: 0))
    }

    func setText(_ value: String) {
        realText = value
        render()
        onChange?()
    }

    func clearSilently() {
        realText = ""
        render()
    }

    private func handleInserted(_ raw: String) {
        var text = raw
        var wantsSubmit = false
        if text.contains("\n") || text.contains("\r") {
            wantsSubmit = true
            text = text.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
        }
        let unfiltered = text
        let filtered = text.unicodeScalars.filter { $0.value >= 32 && $0.value <= 126 }
        text = String(String.UnicodeScalarView(filtered))
        if text != unfiltered {
            onBlockedInput?("Use printable ASCII characters only in the typing field.")
        }
        if !text.isEmpty {
            realText += text
            render()
            onChange?()
            onInsert?()
        }
        if wantsSubmit { onSubmit?() }
    }

    private func deleteLast() {
        guard !realText.isEmpty else { return }
        realText.removeLast()
        render()
        onChange?()
    }

    // MARK: Rejecting paste, copy, drop, context menu

    override func paste(_ sender: Any?) {
        onBlockedInput?("Pasting is not allowed in the typing field.")
    }

    override func pasteAsPlainText(_ sender: Any?) {
        onBlockedInput?("Pasting is not allowed in the typing field.")
    }

    override func pasteFont(_ sender: Any?) {}
    override func pasteRuler(_ sender: Any?) {}

    override func copy(_ sender: Any?) {}
    override func cut(_ sender: Any?) {}
    override func delete(_ sender: Any?) {}
    override func selectAll(_ sender: Any?) {}

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        onBlockedInput?("Drag and drop is not allowed in the typing field.")
        return false
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { [] }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { false }

    // MARK: Key handling

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
            super.keyDown(with: event)
            return
        }
        interpretKeyEvents([event])
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let text = string as? String {
            handleInserted(text)
        } else if let attributed = string as? NSAttributedString {
            handleInserted(attributed.string)
        }
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(NSResponder.insertText(_:)):
            if let characters = NSApp.currentEvent?.characters {
                handleInserted(characters)
            }
        case #selector(NSResponder.insertNewline(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertParagraphSeparator(_:)):
            onSubmit?()
        case #selector(NSResponder.deleteBackward(_:)),
             #selector(NSResponder.deleteBackwardByDecomposingPreviousCharacter(_:)):
            if allowBackspace {
                deleteLast()
            } else {
                onBackspaceDenied?()
            }
        case #selector(NSResponder.insertTab(_:)):
            window?.selectNextKeyView(nil)
        case #selector(NSResponder.insertBacktab(_:)):
            window?.selectPreviousKeyView(nil)
        case #selector(NSResponder.cancelOperation(_:)):
            onEscape?()
        case #selector(NSText.paste(_:)), #selector(NSTextView.pasteAsPlainText(_:)):
            onBlockedInput?("Pasting is not allowed in the typing field.")
        default:
            // Movement keys, selection, deletion ranges, yank, completion and
            // anything else are ignored: the caret simply stays at the end.
            break
        }
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        onFlagsChanged?()
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            let length = (string as NSString).length
            setSelectedRange(NSRange(location: length, length: 0))
            onFocusChange?(true)
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
    }
}

/// Rounded input container: scrolling single-line bullet text view + placeholder.
final class TypingInputView: NSView {
    let textView = TypingTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 36))
    let placeholderLabel: NSTextField
    private let scrollView = NSScrollView()

    init(placeholder: String) {
        placeholderLabel = NSTextField(labelWithString: placeholder)
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 46))
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor(srgbRed: 21 / 255, green: 21 / 255, blue: 27 / 255, alpha: 1).cgColor
        layer?.borderWidth = 1.5
        layer?.borderColor = Palette.border.cgColor

        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.font = NSFont.monospacedSystemFont(ofSize: 16, weight: .regular)
        placeholderLabel.textColor = Palette.muted
        placeholderLabel.isSelectable = false
        placeholderLabel.isEditable = false
        placeholderLabel.drawsBackground = false
        placeholderLabel.isBezeled = false
        placeholderLabel.lineBreakMode = .byTruncatingTail
        addSubview(placeholderLabel)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        addSubview(scrollView)

        textView.translatesAutoresizingMaskIntoConstraints = true
        textView.autoresizingMask = [.width]
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.usesFontPanel = false
        textView.usesFindBar = false
        textView.isIncrementalSearchingEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.allowsUndo = false
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.textColor = Palette.text
        textView.insertionPointColor = Palette.accent
        textView.font = NSFont.monospacedSystemFont(ofSize: 20, weight: .medium)
        textView.textContainerInset = NSSize(width: 0, height: 5)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 36)
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = true
        textView.minSize = NSSize(width: 0, height: 36)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: 36)
        textView.setAccessibilityLabel("Typing practice input")
        textView.setAccessibilityHelp("Type the password here. Paste and drag and drop are blocked.")
        scrollView.documentView = textView

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 46),
            placeholderLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 15),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -15),
            placeholderLabel.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 0.5),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            scrollView.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5)
        ])
        setAccessibilityRole(.group)
        setAccessibilityLabel("Typing practice input container")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setFocused(_ focused: Bool) {
        layer?.borderColor = (focused ? Palette.accent : Palette.border).cgColor
    }
}

// MARK: - Other reusable views

/// Eight-segment animated strength bar.
final class StrengthBarView: NSView {
    @objc dynamic var fill: CGFloat = 0 { didSet { needsDisplay = true } }
    var fillColor: NSColor = Palette.accent { didSet { needsDisplay = true } }
    static let segmentCount = 8

    override class func defaultAnimation(forKey key: String) -> Any? {
        if key == "fill" { return CABasicAnimation() }
        return super.defaultAnimation(forKey: key)
    }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 10) }

    override func draw(_ dirtyRect: NSRect) {
        let count = StrengthBarView.segmentCount
        let gap: CGFloat = 4
        let segmentWidth = (bounds.width - gap * CGFloat(count - 1)) / CGFloat(count)
        let lit = min(max(fill, 0), CGFloat(count)).rounded()
        for index in 0..<count {
            let rect = NSRect(x: CGFloat(index) * (segmentWidth + gap), y: 0, width: max(segmentWidth, 0), height: bounds.height)
            let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
            if CGFloat(index) < lit {
                fillColor.setFill()
            } else {
                Palette.raised.setFill()
            }
            path.fill()
        }
    }
}

/// Dark rounded card container.
final class CardView: NSView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.backgroundColor = Palette.card.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = Palette.border.cgColor
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

func makeCard(_ content: NSView, padding: CGFloat = 18) -> CardView {
    let card = CardView()
    content.translatesAutoresizingMaskIntoConstraints = false
    card.addSubview(content)
    NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: padding),
        content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -padding),
        content.topAnchor.constraint(equalTo: card.topAnchor, constant: padding),
        content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -padding)
    ])
    return card
}

final class PassdrillWindow: NSWindow {
    var onEscape: (() -> Void)?
    var onActivity: (() -> Void)?

    // Programmatic resizes (autosave restore, tests, compact-mode toggling)
    // must never slip below the window's declared minimum content size.
    override func setContentSize(_ size: NSSize) {
        let minimum = contentMinSize
        super.setContentSize(NSSize(width: max(size.width, minimum.width), height: max(size.height, minimum.height)))
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel, .leftMouseDragged, .mouseMoved:
            onActivity?()
        default:
            break
        }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

func makePopUp(_ titles: [String], target: AnyObject, action: Selector, width: CGFloat? = nil) -> NSPopUpButton {
    let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    popup.translatesAutoresizingMaskIntoConstraints = false
    popup.addItems(withTitles: titles)
    popup.target = target
    popup.action = action
    popup.controlSize = .regular
    popup.font = NSFont.systemFont(ofSize: 12.5)
    if let width = width {
        popup.widthAnchor.constraint(equalToConstant: width).isActive = true
    }
    return popup
}

func makeTextField(_ placeholder: String, target: AnyObject, action: Selector) -> NSTextField {
    let field = NSTextField()
    field.translatesAutoresizingMaskIntoConstraints = false
    field.placeholderString = placeholder
    field.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    field.controlSize = .regular
    field.target = target
    field.action = action
    field.isEditable = true
    field.isSelectable = true
    field.isBezeled = true
    field.bezelStyle = .roundedBezel
    field.focusRingType = .default
    return field
}

func makeSectionTitle(_ title: String, color: NSColor = Palette.accent) -> NSTextField {
    let label = makeLabel(title, size: 11, weight: .bold, color: color)
    label.attributedStringValue = NSAttributedString(string: title, attributes: [
        .font: NSFont.systemFont(ofSize: 11, weight: .bold),
        .foregroundColor: color,
        .kern: 1.1
    ])
    return label
}

// MARK: - Application delegate

final class PassdrillApp: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {

    // MARK: State

    private var settings = AppSettings()
    private var currentPolicy = PasswordPolicy()
    private var activePassword: [UInt8] = []
    private var activePolicy: PasswordPolicy?
    private var engine = TrainingEngine(goals: TrainingGoals(visible: 5, memory: 10))
    private var sessionActive = false
    private var passwordVisible = false
    private var timedRevealActive = false
    private var hintCharacters: [Character?]?
    private var passwordGeneration = 0
    private var passwordCopied = false
    private var completionVisible = false
    private var pendingReplacement = false
    private var pendingReplacementIsCustom = false
    private var autoSubmitted = false
    private var suppressPreferenceSaves = false

    private var visibleGoal = 5
    private var memoryGoal = 10
    private var totalGoal: Int { visibleGoal + memoryGoal }

    // MARK: Timers / transient state

    private var clipboardDeadline: Date?
    private var clipboardCopiedAt: Date?
    private var clipboardChangeCount: Int?
    private var clipboardTimer: Timer?
    private var copyFeedbackToken = 0
    private var revealTimer: Timer?
    private var revealSerial = 0
    private var inactivityTimer: Timer?
    private var lastActivity = Date()
    private var normalWindowFrame: NSRect?
    private var isRebuildingTypingInput = false

    // MARK: Views

    private var window: PassdrillWindow!
    private var root: NSView!
    private var privacyCover: CoverView!
    private var confirmOverlay: NSView!
    private var leftStack: NSStackView!
    private var rightStack: NSStackView!
    private var settingsButton: NSButton!

    // Generator
    private var presetPicker: NSPopUpButton!
    private var lengthSlider: NSSlider!
    private var lengthField: NSTextField!
    private var lengthMinusButton: NSButton!
    private var lengthPlusButton: NSButton!
    private var lowercaseCheck: NSButton!
    private var uppercaseCheck: NSButton!
    private var digitsCheck: NSButton!
    private var symbolsCheck: NSButton!
    private var excludeAmbiguousCheck: NSButton!
    private var excludeSimilarCheck: NSButton!
    private var avoidRepeatedCheck: NSButton!
    private var avoidConsecutiveCheck: NSButton!
    private var easyTypingCheck: NSButton!
    private var numbersOnlyCheck: NSButton!
    private var customSymbolsCheck: NSButton!
    private var symbolPresetPicker: NSPopUpButton!
    private var symbolPresetInfoLabel: NSTextField!
    private var customSymbolsField: NSTextField!
    private var customSymbolsRow: NSStackView!
    private var excludedField: NSTextField!
    private var advancedDisclosure: NSButton!
    private var advancedStack: NSStackView!
    private var advancedExpanded = false
    private var strengthLabel: NSTextField!
    private var strengthBitsLabel: NSTextField!
    private var strengthBar: StrengthBarView!
    private var shortWarningLabel: NSTextField!
    private var generatorMessageLabel: NSTextField!
    private var generateButton: NSButton!
    private var rerollButton: NSButton!
    private var useOwnPasswordButton: NSButton!

    // Custom password entry
    private var customEntryOverlay: NSView!
    private var customPasswordField: NSSecureTextField!
    private var customPasswordMessageLabel: NSTextField!

    // Training
    private var difficultyPicker: NSPopUpButton!
    private var goalsSummaryLabel: NSTextField!
    private var customGoalsStack: NSStackView!
    private var customVisibleValueLabel: NSTextField!
    private var customMemoryValueLabel: NSTextField!
    private var customTotalLabel: NSTextField!
    private var customVisibleMinus: NSButton!
    private var customVisiblePlus: NSButton!
    private var customMemoryMinus: NSButton!
    private var customMemoryPlus: NSButton!
    private var trainingDisclosure: NSButton!
    private var trainingOptionsStack: NSStackView!
    private var trainingExpanded = false
    private var optionChecks: [String: NSButton] = [:]

    // Password card
    private var passwordCard: CardView!
    private var passwordField: NSTextField!
    private var passwordLengthLabel: NSTextField!
    private var displayButton: NSButton!
    private var copyButton: NSButton!
    private var revealButton: NSButton!
    private var hintButton: NSButton!
    private var cardRerollButton: NSButton!
    private var clipboardLabel: NSTextField!
    private var clipboardTimeoutPicker: NSPopUpButton!
    private var clearClipboardButton: NSButton!
    private var passwordButtonsStack: NSStackView!

    // Practice card
    private var practiceCard: CardView!
    private var phaseLabel: NSTextField!
    private var repsLabel: NSTextField!
    private var instructionLabel: NSTextField!
    private var typingContainer: TypingInputView!
    private var checkButton: NSButton!
    private var charCountLabel: NSTextField!
    private var capsLockLabel: NSTextField!
    private var feedbackLabel: NSTextField!
    private var practiceProgressBar: ProgressBarView!
    private var progressPercentLabel: NSTextField!
    private var correctStatLabel: NSTextField!
    private var mistakesStatLabel: NSTextField!
    private var accuracyStatLabel: NSTextField!
    private var remainingStatLabel: NSTextField!
    private var restartButton: NSButton!
    private var finishButton: NSButton!
    private var forgetButton: NSButton!

    // Completion card
    private var completionCard: CardView!
    private var completionIconLabel: NSTextField!
    private var completionTitleLabel: NSTextField!
    private var completionStatsLabel: NSTextField!
    private var completionRemovedLabel: NSTextField!
    private var completionPromptLabel: NSTextField!
    private var generateAnotherButton: NSButton!
    private var keepPracticingButton: NSButton!
    private var forgetCompletedButton: NSButton!

    // Replacement confirmation
    private var replaceButton: NSButton!
    private var cancelReplaceButton: NSButton!

    // Settings window
    private var settingsWindow: NSWindow?
    private var settingsControls: [String: NSView] = [:]

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)

        settings = AppSettings.load()
        currentPolicy = PasswordPolicy()
        settings.apply(to: &currentPolicy)
        if currentPolicy.symbolPreset == .custom { currentPolicy.symbolPreset = .standard }

        engine = TrainingEngine(goals: currentGoals(), options: settings.training)
        applyGoalsMirror()

        createMenu()
        createWindow()
        buildInterface()
        configureTypingCallbacks()

        syncOptionChecks()
        syncTrainingControls()
        syncGeneratorControlsFromPolicy()
        syncSettingsControls()
        applyWindowLevel()
        updateAdvancedVisibility()
        updateTrainingOptionsVisibility()
        updateRevealButtonsState()
        updateKeyboardOnlyMode()

        startInactivityTimer()

        // A fresh password is generated on every launch. Nothing is restored.
        performGeneration(focus: false)

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        focusTypingField()
        lastActivity = Date()

        if ProcessInfo.processInfo.environment["PASS_DRILL_UITEST"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.runAutomatedUITests()
            }
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        showPrivacyCover()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        hidePrivacyCover()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func windowWillClose(_ notification: Notification) {
        wipeSecretState()
        cancelAllTimers()
        if !suppressPreferenceSaves {
            saveGeneratorSettings()
            settings.save()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        wipeSecretState()
        cancelAllTimers()
        if !suppressPreferenceSaves {
            saveGeneratorSettings()
            settings.save()
        }
    }

    // MARK: Menu

    private func createMenu() {
        let mainMenu = NSMenu()

        // Application menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Passdrill", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Passdrill", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Passdrill", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Password menu
        let passwordItem = NSMenuItem()
        let passwordMenu = NSMenu(title: "Password")

        func addItem(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = self
            passwordMenu.addItem(item)
        }

        addItem("Generate New Password", #selector(generatePressed(_:)), "n", [.command])
        addItem("Reroll Password", #selector(rerollPressed(_:)), "r", [.command])
        addItem("Copy Password", #selector(copyPressed(_:)), "c", [.command, .shift])
        addItem("Toggle Password Visibility", #selector(toggleVisibilityPressed(_:)), "h", [.command, .shift])
        addItem("Restart Practice", #selector(restartPracticePressed(_:)), "r", [.command, .shift])
        passwordMenu.addItem(.separator())
        addItem("Forget Password Now", #selector(forgetPressed(_:)), "l", [.command])
        addItem("Reset Generator Settings", #selector(resetGeneratorSettings(_:)), "0", [.command])
        passwordItem.submenu = passwordMenu
        mainMenu.addItem(passwordItem)

        // Edit menu (standard responder actions; the typing view itself refuses paste/copy/cut)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window menu
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    // MARK: Window

    private func createWindow() {
        window = PassdrillWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1050, height: 790),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Passdrill"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Palette.background
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.delegate = self
        window.contentMinSize = NSSize(width: 820, height: 620)
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.fullScreenPrimary]
        window.onEscape = { [weak self] in self?.handleEscape() }
        window.onActivity = { [weak self] in self?.lastActivity = Date() }

        if settings.compactMode {
            window.setContentSize(NSSize(width: 880, height: 660))
            window.center()
            normalWindowFrame = NSRect(x: 0, y: 0, width: 1050, height: 790)
            window.setFrameAutosaveName("PassdrillMainWindow")
        } else {
            window.setContentSize(NSSize(width: 1050, height: 790))
            if !window.setFrameUsingName("PassdrillMainWindow") {
                window.center()
            }
            window.setFrameAutosaveName("PassdrillMainWindow")
        }

        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if !visible.intersects(window.frame) { window.center() }
        }

        // A frame restored from an older version or another display may be
        // smaller than the current minimum; bring it up to the minimum.
        let contentSize = window.contentView?.frame.size ?? window.frame.size
        if contentSize.width < 820 || contentSize.height < 620 {
            window.setContentSize(contentSize)
        }
    }

    private func focusTypingField() {
        guard let window = window else { return }
        window.makeFirstResponder(typingContainer.textView)
        lastActivity = Date()
    }

    /// Timer-driven focus must never steal the first responder from an overlay.
    private func focusTypingFieldIfAllowed() {
        guard let window = window, window.isKeyWindow,
              sessionActive, !completionVisible,
              privacyCover?.isHidden ?? true,
              confirmOverlay?.isHidden ?? true,
              customEntryOverlay?.isHidden ?? true else { return }
        focusTypingField()
    }

    private func leaveTypingFocus() {
        guard let window = window else { return }
        if window.firstResponder === typingContainer.textView {
            window.makeFirstResponder(nil)
        }
    }

    // MARK: Interface construction

    private func makeDisclosureButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isBordered = false
        button.setButtonType(.momentaryChange)
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: Palette.accent
        ])
        button.alignment = .left
        button.setAccessibilityLabel(title)
        return button
    }

    private func setDisclosureTitle(_ button: NSButton, _ title: String) {
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: Palette.accent
        ])
        button.setAccessibilityLabel(title)
    }

    private func makeCaption(_ text: String) -> NSTextField {
        makeLabel(text, size: 11.5, color: Palette.muted, wrap: true)
    }

    private func checkRow(_ check: NSButton, _ example: String) -> NSStackView {
        let exampleLabel = makeLabel(example, size: 10.5, color: Palette.muted, mono: true)
        let row = makeStack([check, makeSpacer(), exampleLabel], vertical: false, spacing: 8)
        row.orientation = .horizontal
        return row
    }

    private func buildInterface() {
        root = NSView(frame: NSRect(x: 0, y: 0, width: 1050, height: 790))
        root.wantsLayer = true
        root.layer?.backgroundColor = Palette.background.cgColor
        window.contentView = root

        // Header
        let titleLabel = makeLabel("Passdrill", size: 20, weight: .bold, color: Palette.text)
        let offlineLabel = makeLabel("● Offline", size: 11.5, weight: .semibold, color: Palette.success)
        let gearImage = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings") ?? NSImage(size: NSSize(width: 18, height: 18))
        settingsButton = NSButton(image: gearImage, target: self, action: #selector(showSettings(_:)))
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.isBordered = false
        settingsButton.bezelStyle = .regularSquare
        settingsButton.contentTintColor = Palette.muted
        settingsButton.toolTip = "Settings (⌘,)"
        settingsButton.setAccessibilityLabel("Settings")
        let header = makeStack([titleLabel, makeSpacer(), offlineLabel, settingsButton], vertical: false, spacing: 12)
        root.addSubview(header)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 15),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 88),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            settingsButton.widthAnchor.constraint(equalToConstant: 26),
            settingsButton.heightAnchor.constraint(equalToConstant: 26)
        ])

        // Left column
        leftStack = makeStack([], vertical: true, spacing: 16, alignment: .leading)
        let leftDoc = FlippedView()
        leftDoc.translatesAutoresizingMaskIntoConstraints = false
        leftDoc.addSubview(leftStack)
        let leftScroll = NSScrollView()
        leftScroll.translatesAutoresizingMaskIntoConstraints = false
        leftScroll.drawsBackground = false
        leftScroll.contentView.drawsBackground = false
        leftScroll.hasVerticalScroller = true
        leftScroll.autohidesScrollers = true
        leftScroll.borderType = .noBorder
        leftScroll.scrollerStyle = .overlay
        leftScroll.documentView = leftDoc
        root.addSubview(leftScroll)
        NSLayoutConstraint.activate([
            leftDoc.leadingAnchor.constraint(equalTo: leftScroll.contentView.leadingAnchor),
            leftDoc.topAnchor.constraint(equalTo: leftScroll.contentView.topAnchor),
            leftDoc.widthAnchor.constraint(equalTo: leftScroll.contentView.widthAnchor),
            leftStack.leadingAnchor.constraint(equalTo: leftDoc.leadingAnchor),
            leftStack.trailingAnchor.constraint(equalTo: leftDoc.trailingAnchor),
            leftStack.topAnchor.constraint(equalTo: leftDoc.topAnchor),
            leftStack.bottomAnchor.constraint(equalTo: leftDoc.bottomAnchor, constant: -6)
        ])

        // Right column
        rightStack = makeStack([], vertical: true, spacing: 16, alignment: .leading)
        let rightDoc = FlippedView()
        rightDoc.translatesAutoresizingMaskIntoConstraints = false
        rightDoc.addSubview(rightStack)
        let rightScroll = NSScrollView()
        rightScroll.translatesAutoresizingMaskIntoConstraints = false
        rightScroll.drawsBackground = false
        rightScroll.contentView.drawsBackground = false
        rightScroll.hasVerticalScroller = true
        rightScroll.autohidesScrollers = true
        rightScroll.borderType = .noBorder
        rightScroll.scrollerStyle = .overlay
        rightScroll.documentView = rightDoc
        root.addSubview(rightScroll)
        NSLayoutConstraint.activate([
            rightDoc.leadingAnchor.constraint(equalTo: rightScroll.contentView.leadingAnchor),
            rightDoc.topAnchor.constraint(equalTo: rightScroll.contentView.topAnchor),
            rightDoc.widthAnchor.constraint(equalTo: rightScroll.contentView.widthAnchor),
            rightStack.leadingAnchor.constraint(equalTo: rightDoc.leadingAnchor),
            rightStack.trailingAnchor.constraint(equalTo: rightDoc.trailingAnchor),
            rightStack.topAnchor.constraint(equalTo: rightDoc.topAnchor),
            rightStack.bottomAnchor.constraint(equalTo: rightDoc.bottomAnchor, constant: -6)
        ])

        NSLayoutConstraint.activate([
            leftScroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            leftScroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            leftScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            leftScroll.widthAnchor.constraint(equalToConstant: 348),
            rightScroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            rightScroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            rightScroll.leadingAnchor.constraint(equalTo: leftScroll.trailingAnchor, constant: 20),
            rightScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24)
        ])

        // Cards
        leftStack.addArrangedSubview(buildGeneratorCard())
        leftStack.addArrangedSubview(buildTrainingCard())
        leftStack.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: leftStack.widthAnchor).isActive = true }

        passwordCard = buildPasswordCard()
        practiceCard = buildPracticeCard()
        completionCard = buildCompletionCard()
        rightStack.addArrangedSubview(passwordCard)
        rightStack.addArrangedSubview(practiceCard)
        rightStack.addArrangedSubview(completionCard)
        rightStack.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: rightStack.widthAnchor).isActive = true }
        completionCard.isHidden = true

        // Privacy cover overlay
        privacyCover = CoverView()
        privacyCover.translatesAutoresizingMaskIntoConstraints = false
        privacyCover.isHidden = true
        privacyCover.onClick = { [weak self] in self?.hidePrivacyCover() }
        root.addSubview(privacyCover)
        let coverTitle = makeLabel("Passdrill", size: 30, weight: .bold, color: Palette.text, alignment: .center)
        let coverSubtitle = makeLabel("Covered while you're away — click to resume", size: 13, color: Palette.muted, alignment: .center)
        let coverStack = makeStack([coverTitle, coverSubtitle], vertical: true, spacing: 8, alignment: .centerX)
        privacyCover.addSubview(coverStack)
        NSLayoutConstraint.activate([
            privacyCover.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            privacyCover.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            privacyCover.topAnchor.constraint(equalTo: root.topAnchor),
            privacyCover.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            coverStack.centerXAnchor.constraint(equalTo: privacyCover.centerXAnchor),
            coverStack.centerYAnchor.constraint(equalTo: privacyCover.centerYAnchor)
        ])

        // Replacement confirmation overlay
        confirmOverlay = NSView()
        confirmOverlay.translatesAutoresizingMaskIntoConstraints = false
        confirmOverlay.wantsLayer = true
        confirmOverlay.layer?.backgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.62).cgColor
        confirmOverlay.isHidden = true
        root.addSubview(confirmOverlay)

        let confirmTitle = makeLabel("Replace the current password?", size: 18, weight: .bold, color: Palette.text, wrap: true)
        let confirmMessage = makeLabel(
            "The current password has been practiced or copied. Replacing it erases its practice progress and clears Passdrill's clipboard copy if it is still on the clipboard.",
            size: 12.5, color: Palette.muted, wrap: true
        )
        replaceButton = makeButton("Replace password", target: self, action: #selector(replacePressed(_:)), primary: true)
        cancelReplaceButton = makeButton("Cancel", target: self, action: #selector(cancelReplacePressed(_:)))
        let confirmButtons = makeStack([replaceButton, cancelReplaceButton], vertical: false, spacing: 10)
        let confirmStack = makeStack([confirmTitle, confirmMessage, confirmButtons], vertical: true, spacing: 12, alignment: .leading)
        let confirmCard = makeCard(confirmStack, padding: 22)
        confirmOverlay.addSubview(confirmCard)
        NSLayoutConstraint.activate([
            confirmOverlay.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            confirmOverlay.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            confirmOverlay.topAnchor.constraint(equalTo: root.topAnchor),
            confirmOverlay.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            confirmCard.centerXAnchor.constraint(equalTo: confirmOverlay.centerXAnchor),
            confirmCard.centerYAnchor.constraint(equalTo: confirmOverlay.centerYAnchor),
            confirmCard.widthAnchor.constraint(equalToConstant: 440),
            confirmMessage.widthAnchor.constraint(equalTo: confirmStack.widthAnchor),
            confirmTitle.widthAnchor.constraint(equalTo: confirmStack.widthAnchor)
        ])

        buildCustomEntryOverlay()
    }

    private func buildCustomEntryOverlay() {
        customEntryOverlay = NSView()
        customEntryOverlay.translatesAutoresizingMaskIntoConstraints = false
        customEntryOverlay.wantsLayer = true
        customEntryOverlay.layer?.backgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.62).cgColor
        customEntryOverlay.isHidden = true
        root.addSubview(customEntryOverlay)

        let title = makeLabel("Use your own password", size: 18, weight: .bold, color: Palette.text, wrap: true)
        let message = makeLabel(
            "Type or paste a password you want to remember. It stays in memory only — it is never saved, logged or sent anywhere, and it is erased when you forget it, finish practicing, replace it or close Passdrill.",
            size: 12.5, color: Palette.muted, wrap: true
        )
        customPasswordField = NSSecureTextField()
        customPasswordField.translatesAutoresizingMaskIntoConstraints = false
        customPasswordField.placeholderString = "Your password"
        customPasswordField.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        customPasswordField.controlSize = .regular
        customPasswordField.target = self
        customPasswordField.action = #selector(customPasswordSubmitted(_:))
        customPasswordField.delegate = self
        customPasswordField.setAccessibilityLabel("Password to practice")
        customPasswordMessageLabel = makeLabel("", size: 12, weight: .medium, color: Palette.error, wrap: true)
        let hint = makeLabel(
            "Printable ASCII characters only (letters, numbers, symbols and spaces), up to 128 characters. Masked while you type.",
            size: 10.5, color: Palette.muted, wrap: true
        )
        let startButton = makeButton("Start practicing", target: self, action: #selector(customPasswordSubmitted(_:)), primary: true)
        let cancelButton = makeButton("Cancel", target: self, action: #selector(cancelCustomPasswordEntry(_:)))
        let buttons = makeStack([startButton, cancelButton], vertical: false, spacing: 10)
        let stack = makeStack([title, message, customPasswordField, hint, customPasswordMessageLabel, buttons], vertical: true, spacing: 10, alignment: .leading)
        let card = makeCard(stack, padding: 22)
        customEntryOverlay.addSubview(card)
        NSLayoutConstraint.activate([
            customEntryOverlay.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            customEntryOverlay.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            customEntryOverlay.topAnchor.constraint(equalTo: root.topAnchor),
            customEntryOverlay.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            card.centerXAnchor.constraint(equalTo: customEntryOverlay.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: customEntryOverlay.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 460),
            title.widthAnchor.constraint(equalTo: stack.widthAnchor),
            message.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hint.widthAnchor.constraint(equalTo: stack.widthAnchor),
            customPasswordMessageLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            customPasswordField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            customPasswordField.heightAnchor.constraint(greaterThanOrEqualToConstant: 26)
        ])
    }

    private func buildGeneratorCard() -> CardView {
        let stack = makeStack([], vertical: true, spacing: 10, alignment: .leading)
        let title = makeSectionTitle("GENERATOR")
        stack.addArrangedSubview(title)

        // Strength preset
        presetPicker = makePopUp(LengthPreset.all.map { preset in
            if let length = preset.length { return "\(preset.title) — \(length)" }
            return preset.title
        }, target: self, action: #selector(presetChanged(_:)), width: 176)
        presetPicker.setAccessibilityLabel("Strength preset")
        let presetRow = makeStack([makeLabel("Strength", size: 12.5, weight: .medium), makeSpacer(), presetPicker], vertical: false, spacing: 8)
        stack.addArrangedSubview(presetRow)
        presetRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Length label + editable numeric field
        lengthField = makeTextField("16", target: self, action: #selector(lengthFieldCommitted(_:)))
        lengthField.delegate = self
        lengthField.alignment = .center
        lengthField.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        lengthField.setAccessibilityLabel("Password length, 6 to 64")
        lengthField.toolTip = "Password length (6–64)"
        let lengthRow = makeStack([makeLabel("Password length", size: 12.5, weight: .medium), makeSpacer(), lengthField], vertical: false, spacing: 8)
        stack.addArrangedSubview(lengthRow)
        lengthRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        lengthField.widthAnchor.constraint(equalToConstant: 54).isActive = true

        // Minus / slider / plus
        lengthMinusButton = makeButton("−", target: self, action: #selector(lengthMinusPressed(_:)), small: true)
        lengthMinusButton.setAccessibilityLabel("Decrease password length")
        lengthPlusButton = makeButton("+", target: self, action: #selector(lengthPlusPressed(_:)), small: true)
        lengthPlusButton.setAccessibilityLabel("Increase password length")
        lengthSlider = NSSlider(value: Double(currentPolicy.length), minValue: 6, maxValue: 64, target: self, action: #selector(lengthSliderChanged(_:)))
        lengthSlider.translatesAutoresizingMaskIntoConstraints = false
        lengthSlider.isContinuous = true
        lengthSlider.controlSize = .small
        lengthSlider.setAccessibilityLabel("Password length slider")
        lengthSlider.setContentHuggingPriority(.init(1), for: .horizontal)
        let sliderRow = makeStack([lengthMinusButton, lengthSlider, lengthPlusButton], vertical: false, spacing: 8)
        stack.addArrangedSubview(sliderRow)
        sliderRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        lengthMinusButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        lengthPlusButton.widthAnchor.constraint(equalToConstant: 28).isActive = true

        // Character toggles
        lowercaseCheck = makeCheck("Lowercase letters", target: self, action: #selector(generatorCheckChanged(_:)))
        uppercaseCheck = makeCheck("Uppercase letters", target: self, action: #selector(generatorCheckChanged(_:)))
        digitsCheck = makeCheck("Numbers", target: self, action: #selector(generatorCheckChanged(_:)))
        symbolsCheck = makeCheck("Special characters", target: self, action: #selector(generatorCheckChanged(_:)))
        excludeAmbiguousCheck = makeCheck("Exclude ambiguous: 0 O o 1 l I |", target: self, action: #selector(generatorCheckChanged(_:)))
        let charStack = makeStack([
            checkRow(lowercaseCheck, "a–z"),
            checkRow(uppercaseCheck, "A–Z"),
            checkRow(digitsCheck, "0–9"),
            checkRow(symbolsCheck, "!@#$…"),
            excludeAmbiguousCheck
        ], vertical: true, spacing: 6, alignment: .leading)
        stack.addArrangedSubview(charStack)
        charStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        charStack.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: charStack.widthAnchor).isActive = true }

        // Advanced options
        advancedDisclosure = makeDisclosureButton("▸ Advanced options", action: #selector(toggleAdvanced(_:)))
        stack.addArrangedSubview(advancedDisclosure)

        excludeSimilarCheck = makeCheck("Exclude similar symbols  ` ' \" ; : , . |", target: self, action: #selector(generatorCheckChanged(_:)))
        avoidRepeatedCheck = makeCheck("Avoid repeated characters", target: self, action: #selector(generatorCheckChanged(_:)))
        avoidConsecutiveCheck = makeCheck("Avoid consecutive identical characters", target: self, action: #selector(generatorCheckChanged(_:)))
        easyTypingCheck = makeCheck("Easy to type (turns off special characters)", target: self, action: #selector(generatorCheckChanged(_:)))
        numbersOnlyCheck = makeCheck("Numbers only / PIN", target: self, action: #selector(generatorCheckChanged(_:)))
        customSymbolsCheck = makeCheck("Custom special characters", target: self, action: #selector(generatorCheckChanged(_:)))

        symbolPresetPicker = makePopUp(SymbolPreset.allCases.map { $0.title }, target: self, action: #selector(symbolPresetChanged(_:)), width: 214)
        symbolPresetPicker.setAccessibilityLabel("Special character set")
        symbolPresetInfoLabel = makeLabel("", size: 10.5, color: Palette.muted, mono: true, wrap: true)
        let symbolSetRow = makeStack([makeLabel("Special character set", size: 12, color: Palette.muted), makeSpacer(), symbolPresetPicker], vertical: false, spacing: 8)

        customSymbolsField = makeTextField("!@#$%^&*()-_=+?", target: self, action: #selector(customSymbolsCommitted(_:)))
        customSymbolsField.delegate = self
        customSymbolsField.setAccessibilityLabel("Allowed special characters")
        let customSymbolsStack = makeStack([
            makeLabel("Allowed special characters", size: 12, color: Palette.muted),
            customSymbolsField,
            makeLabel("Punctuation only — no letters, digits or spaces. Duplicates are removed.", size: 10.5, color: Palette.muted, wrap: true)
        ], vertical: true, spacing: 5, alignment: .leading)
        customSymbolsRow = customSymbolsStack

        excludedField = makeTextField("e.g. $%&/", target: self, action: #selector(excludedCommitted(_:)))
        excludedField.delegate = self
        excludedField.setAccessibilityLabel("Exclude specific characters")
        let excludedStack = makeStack([
            makeLabel("Exclude specific characters", size: 12, color: Palette.muted),
            excludedField,
            makeLabel("These characters are never generated.", size: 10.5, color: Palette.muted, wrap: true)
        ], vertical: true, spacing: 5, alignment: .leading)

        advancedStack = makeStack([
            excludeSimilarCheck,
            avoidRepeatedCheck,
            avoidConsecutiveCheck,
            easyTypingCheck,
            numbersOnlyCheck,
            customSymbolsCheck,
            symbolSetRow,
            symbolPresetInfoLabel,
            customSymbolsStack,
            excludedStack
        ], vertical: true, spacing: 7, alignment: .leading)
        stack.addArrangedSubview(advancedStack)
        advancedStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        for view in [excludeSimilarCheck, avoidRepeatedCheck, avoidConsecutiveCheck, easyTypingCheck, numbersOnlyCheck, customSymbolsCheck] {
            view?.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        }
        symbolSetRow.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        symbolPresetInfoLabel.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        customSymbolsStack.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        excludedStack.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        customSymbolsField.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        excludedField.widthAnchor.constraint(equalTo: advancedStack.widthAnchor).isActive = true
        customSymbolsStack.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: customSymbolsStack.widthAnchor).isActive = true }
        excludedStack.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: excludedStack.widthAnchor).isActive = true }

        // Strength display
        strengthLabel = makeLabel("", size: 13.5, weight: .semibold, color: Palette.text)
        strengthBitsLabel = makeLabel("", size: 11.5, color: Palette.muted, mono: true, alignment: .right)
        let strengthHeader = makeStack([strengthLabel, makeSpacer(), strengthBitsLabel], vertical: false, spacing: 8)
        strengthBar = StrengthBarView()
        strengthBar.translatesAutoresizingMaskIntoConstraints = false
        strengthBar.setAccessibilityLabel("Password strength")
        shortWarningLabel = makeLabel(
            "Short passwords are easier to guess. Use 16 or more random characters for important accounts when supported.",
            size: 11, color: Palette.warning, wrap: true
        )
        generatorMessageLabel = makeLabel("", size: 12, weight: .medium, color: Palette.error, wrap: true)
        let strengthStack = makeStack([strengthHeader, strengthBar, shortWarningLabel, generatorMessageLabel], vertical: true, spacing: 6, alignment: .leading)
        stack.addArrangedSubview(strengthStack)
        strengthStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        strengthHeader.widthAnchor.constraint(equalTo: strengthStack.widthAnchor).isActive = true
        strengthBar.widthAnchor.constraint(equalTo: strengthStack.widthAnchor).isActive = true
        strengthBar.heightAnchor.constraint(equalToConstant: 10).isActive = true
        shortWarningLabel.widthAnchor.constraint(equalTo: strengthStack.widthAnchor).isActive = true
        generatorMessageLabel.widthAnchor.constraint(equalTo: strengthStack.widthAnchor).isActive = true

        // Generate / Reroll
        generateButton = makeButton("Generate password", target: self, action: #selector(generatePressed(_:)), primary: true)
        generateButton.toolTip = "Generate a new password with the current settings (⌘N)"
        rerollButton = makeButton("↻ Reroll", target: self, action: #selector(rerollPressed(_:)))
        rerollButton.toolTip = "Generate a fresh password with the same settings (⌘R)"
        let buttonRow = makeStack([generateButton, rerollButton, makeSpacer()], vertical: false, spacing: 8)
        stack.addArrangedSubview(buttonRow)
        buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        useOwnPasswordButton = makeButton("Use my own password…", target: self, action: #selector(showOwnPasswordEntry(_:)))
        useOwnPasswordButton.toolTip = "Practice a password you type yourself — kept in memory only, never saved"
        useOwnPasswordButton.setAccessibilityLabel("Use my own password")
        let ownRow = makeStack([useOwnPasswordButton, makeSpacer()], vertical: false, spacing: 0)
        stack.addArrangedSubview(ownRow)
        ownRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let resetButton = makeButton("Reset generator settings", target: self, action: #selector(resetGeneratorSettings(_:)), small: true)
        resetButton.toolTip = "Restore generator defaults (⌘0)"
        let resetRow = makeStack([resetButton, makeSpacer()], vertical: false, spacing: 0)
        stack.addArrangedSubview(resetRow)
        resetRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        return makeCard(stack)
    }

    private func makeStepperButton(_ title: String, _ action: Selector, label: String) -> NSButton {
        let button = makeButton(title, target: self, action: action, small: true)
        button.setAccessibilityLabel(label)
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }

    private func makeValueLabel() -> NSTextField {
        let label = makeLabel("0", size: 13, weight: .semibold, color: Palette.text, mono: true, alignment: .center)
        label.widthAnchor.constraint(equalToConstant: 34).isActive = true
        return label
    }

    private func buildTrainingCard() -> CardView {
        let stack = makeStack([], vertical: true, spacing: 10, alignment: .leading)
        stack.addArrangedSubview(makeSectionTitle("TRAINING"))

        difficultyPicker = makePopUp(TrainingDifficulty.allCases.map { $0.title }, target: self, action: #selector(difficultyChanged(_:)), width: 140)
        difficultyPicker.setAccessibilityLabel("Training difficulty")
        let diffRow = makeStack([makeLabel("Training difficulty", size: 12.5, weight: .medium), makeSpacer(), difficultyPicker], vertical: false, spacing: 8)
        stack.addArrangedSubview(diffRow)
        diffRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        goalsSummaryLabel = makeLabel("", size: 11.5, color: Palette.muted, wrap: true)

        customVisibleMinus = makeStepperButton("−", #selector(customVisibleMinusPressed(_:)), label: "Decrease visible repetitions")
        customVisiblePlus = makeStepperButton("+", #selector(customVisiblePlusPressed(_:)), label: "Increase visible repetitions")
        customVisibleValueLabel = makeValueLabel()
        customVisibleValueLabel.setAccessibilityLabel("Visible repetitions")
        let visibleRow = makeStack([
            makeLabel("Visible repetitions", size: 12, color: Palette.muted),
            makeSpacer(),
            customVisibleMinus, customVisibleValueLabel, customVisiblePlus
        ], vertical: false, spacing: 6)

        customMemoryMinus = makeStepperButton("−", #selector(customMemoryMinusPressed(_:)), label: "Decrease memory repetitions")
        customMemoryPlus = makeStepperButton("+", #selector(customMemoryPlusPressed(_:)), label: "Increase memory repetitions")
        customMemoryValueLabel = makeValueLabel()
        customMemoryValueLabel.setAccessibilityLabel("Memory repetitions")
        let memoryRow = makeStack([
            makeLabel("Memory repetitions", size: 12, color: Palette.muted),
            makeSpacer(),
            customMemoryMinus, customMemoryValueLabel, customMemoryPlus
        ], vertical: false, spacing: 6)

        customTotalLabel = makeLabel("", size: 11.5, color: Palette.muted)
        customGoalsStack = makeStack([visibleRow, memoryRow, customTotalLabel], vertical: true, spacing: 6, alignment: .leading)
        stack.addArrangedSubview(goalsSummaryLabel)
        stack.addArrangedSubview(customGoalsStack)
        goalsSummaryLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        customGoalsStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        visibleRow.widthAnchor.constraint(equalTo: customGoalsStack.widthAnchor).isActive = true
        memoryRow.widthAnchor.constraint(equalTo: customGoalsStack.widthAnchor).isActive = true

        trainingDisclosure = makeDisclosureButton("▸ Training options", action: #selector(toggleTrainingOptions(_:)))
        stack.addArrangedSubview(trainingDisclosure)

        let optionDefs: [(String, String)] = [
            ("hideAfterVisible", "Automatically hide password after visible repetitions"),
            ("resetOnMistake", "Require consecutive correct memory attempts"),
            ("allowBackspace", "Allow backspace"),
            ("autoSubmit", "Automatically submit when finished typing"),
            ("maskTyped", "Mask typed password"),
            ("showTyped", "Show typed characters"),
            ("showMistakes", "Show mistakes"),
            ("sound", "Play subtle success sound"),
            ("haptics", "Haptic feedback when supported"),
            ("autoForgetOnCompletion", "Automatically forget completed password"),
            ("strictMode", "Strict mode (no backspace, paste, hints or reveal)"),
            ("unlimitedPractice", "Unlimited practice (Finish erases password and progress)"),
            ("askBeforeForgetting", "Ask before forgetting completed password"),
            ("confirmBeforeReplacing", "Confirm before replacing a practiced password")
        ]
        var optionViews: [NSView] = []
        for (key, title) in optionDefs {
            let check = makeCheck(title, target: self, action: #selector(optionToggled(_:)))
            check.toolTip = title
            optionChecks[key] = check
            optionViews.append(check)
        }
        if let strict = optionChecks["strictMode"] {
            strict.toolTip = "Strict mode: no backspace, no paste, no hints or reveal, consecutive correct memory attempts required, and the input is cleared after a mistake."
        }
        trainingOptionsStack = makeStack(optionViews, vertical: true, spacing: 6, alignment: .leading)
        stack.addArrangedSubview(trainingOptionsStack)
        trainingOptionsStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        optionViews.forEach { $0.widthAnchor.constraint(equalTo: trainingOptionsStack.widthAnchor).isActive = true }

        let resetTraining = makeButton("Reset training settings", target: self, action: #selector(resetTrainingSettings(_:)), small: true)
        let resetRow = makeStack([resetTraining, makeSpacer()], vertical: false, spacing: 0)
        stack.addArrangedSubview(resetRow)
        resetRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        return makeCard(stack)
    }

    private func buildPasswordCard() -> CardView {
        let stack = makeStack([], vertical: true, spacing: 12, alignment: .leading)

        passwordLengthLabel = makeLabel("", size: 11.5, color: Palette.muted)
        displayButton = makeButton("Display ▾", target: self, action: #selector(showDisplayMenu(_:)), small: true)
        displayButton.toolTip = "Password display options"
        let header = makeStack([makeSectionTitle("YOUR PASSWORD"), makeSpacer(), passwordLengthLabel, displayButton], vertical: false, spacing: 10)
        stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        passwordField = NSTextField(wrappingLabelWithString: "—")
        passwordField.translatesAutoresizingMaskIntoConstraints = false
        passwordField.isEditable = false
        passwordField.isSelectable = false
        passwordField.drawsBackground = false
        passwordField.isBezeled = false
        passwordField.maximumNumberOfLines = 0
        passwordField.lineBreakMode = .byCharWrapping
        passwordField.cell?.wraps = true
        passwordField.cell?.isScrollable = false
        passwordField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        passwordField.setContentCompressionResistancePriority(.required, for: .vertical)
        passwordField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        passwordField.setAccessibilityLabel("Generated password")
        passwordField.setAccessibilityRole(.staticText)
        stack.addArrangedSubview(passwordField)
        passwordField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        passwordField.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true

        copyButton = makeButton("Copy password", target: self, action: #selector(copyPressed(_:)))
        copyButton.toolTip = "Copy password (⌘⇧C) — clears automatically"
        revealButton = makeButton("Reveal", target: self, action: #selector(toggleVisibilityPressed(_:)))
        revealButton.toolTip = "Show or hide the password (⌘⇧H)"
        hintButton = makeButton("Hint ▾", target: self, action: #selector(showHintMenu(_:)))
        hintButton.toolTip = "Temporary hints that never count as memorized"
        cardRerollButton = makeButton("↻ Reroll", target: self, action: #selector(rerollPressed(_:)))
        cardRerollButton.toolTip = "Generate a fresh password with the current settings (⌘R)"
        passwordButtonsStack = makeStack([copyButton, revealButton, hintButton, cardRerollButton, makeSpacer()], vertical: false, spacing: 8)
        stack.addArrangedSubview(passwordButtonsStack)
        passwordButtonsStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        clipboardLabel = makeLabel("No password on the clipboard.", size: 11.5, color: Palette.muted, wrap: true)
        clipboardLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        clearClipboardButton = makeButton("Clear clipboard now", target: self, action: #selector(clearClipboardPressed(_:)), small: true)
        clearClipboardButton.isEnabled = false
        let clipboardRow = makeStack([clipboardLabel, makeSpacer(), clearClipboardButton], vertical: false, spacing: 10)
        stack.addArrangedSubview(clipboardRow)
        clipboardRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        let timeoutTitles = ["10 seconds", "20 seconds", "30 seconds", "60 seconds", "2 minutes"]
        clipboardTimeoutPicker = makePopUp(timeoutTitles, target: self, action: #selector(clipboardTimeoutChanged(_:)), width: 108)
        clipboardTimeoutPicker.setAccessibilityLabel("Clipboard expiration")
        let clipboardOptionsRow = makeStack([makeLabel("Clear copied password after", size: 11.5, color: Palette.muted), makeSpacer(), clipboardTimeoutPicker], vertical: false, spacing: 8)
        stack.addArrangedSubview(clipboardOptionsRow)
        clipboardOptionsRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        return makeCard(stack)
    }

    private func buildPracticeCard() -> CardView {
        let stack = makeStack([], vertical: true, spacing: 12, alignment: .leading)

        phaseLabel = makeLabel("TYPE IT AGAIN", size: 11.5, weight: .bold, color: Palette.accent)
        phaseLabel.attributedStringValue = NSAttributedString(string: "TYPE IT AGAIN", attributes: [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .bold),
            .foregroundColor: Palette.accent,
            .kern: 1.2
        ])
        repsLabel = makeLabel("0 / 0", size: 12.5, weight: .semibold, color: Palette.muted, mono: true, alignment: .right)
        let header = makeStack([phaseLabel, makeSpacer(), repsLabel], vertical: false, spacing: 10)
        stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        instructionLabel = makeLabel("Type your password exactly as shown.", size: 13.5, color: Palette.text, wrap: true)
        stack.addArrangedSubview(instructionLabel)
        instructionLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        typingContainer = TypingInputView(placeholder: "Type your password…")
        checkButton = makeButton("Check", target: self, action: #selector(checkPressed(_:)), primary: true)
        checkButton.controlSize = .large
        checkButton.toolTip = "Check the attempt (Return)"
        checkButton.setContentHuggingPriority(.required, for: .horizontal)
        let typingRow = makeStack([typingContainer, checkButton], vertical: false, spacing: 10)
        stack.addArrangedSubview(typingRow)
        typingRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        typingContainer.setContentHuggingPriority(.init(1), for: .horizontal)
        typingContainer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        charCountLabel = makeLabel("0 / 0 characters", size: 11.5, color: Palette.muted, mono: true)
        capsLockLabel = makeLabel("⇪ Caps Lock is on", size: 11.5, weight: .semibold, color: Palette.warning)
        capsLockLabel.isHidden = true
        let countRow = makeStack([charCountLabel, makeSpacer(), capsLockLabel], vertical: false, spacing: 8)
        stack.addArrangedSubview(countRow)
        countRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        feedbackLabel = makeLabel("", size: 13, weight: .medium, color: Palette.muted, wrap: true)
        feedbackLabel.setContentCompressionResistancePriority(.defaultHigh, for: .vertical)
        stack.addArrangedSubview(feedbackLabel)
        feedbackLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        feedbackLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 18).isActive = true

        practiceProgressBar = ProgressBarView()
        practiceProgressBar.translatesAutoresizingMaskIntoConstraints = false
        practiceProgressBar.setAccessibilityLabel("Practice progress")
        practiceProgressBar.setContentHuggingPriority(.init(1), for: .horizontal)
        practiceProgressBar.heightAnchor.constraint(equalToConstant: 10).isActive = true
        progressPercentLabel = makeLabel("0%", size: 12, weight: .semibold, color: Palette.text, mono: true, alignment: .right)
        progressPercentLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let progressRow = makeStack([practiceProgressBar, progressPercentLabel], vertical: false, spacing: 10)
        stack.addArrangedSubview(progressRow)
        progressRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        func makeStat(_ value: NSTextField, _ caption: String) -> NSStackView {
            value.font = NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
            value.alignment = .center
            let captionLabel = makeLabel(caption, size: 10.5, color: Palette.muted, alignment: .center)
            return makeStack([value, captionLabel], vertical: true, spacing: 2, alignment: .centerX)
        }
        correctStatLabel = makeLabel("0", size: 17, weight: .semibold, color: Palette.text)
        mistakesStatLabel = makeLabel("0", size: 17, weight: .semibold, color: Palette.text)
        accuracyStatLabel = makeLabel("100%", size: 17, weight: .semibold, color: Palette.text)
        remainingStatLabel = makeLabel("0", size: 17, weight: .semibold, color: Palette.accent)
        let statsRow = NSStackView(views: [
            makeStat(correctStatLabel, "Correct"),
            makeStat(mistakesStatLabel, "Mistakes"),
            makeStat(accuracyStatLabel, "Accuracy"),
            makeStat(remainingStatLabel, "Remaining")
        ])
        statsRow.translatesAutoresizingMaskIntoConstraints = false
        statsRow.orientation = .horizontal
        statsRow.distribution = .fillEqually
        statsRow.alignment = .centerY
        stack.addArrangedSubview(statsRow)
        statsRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        restartButton = makeButton("Restart practice", target: self, action: #selector(restartPracticePressed(_:)))
        restartButton.toolTip = "Restart practice with the same password (⌘⇧R)"
        finishButton = makeButton("Finish", target: self, action: #selector(finishPressed(_:)))
        finishButton.toolTip = "Unlimited practice: finish now and erase the password and progress"
        finishButton.isHidden = true
        forgetButton = makeButton("Forget password", target: self, action: #selector(forgetPressed(_:)))
        forgetButton.toolTip = "Forget the password immediately (⌘L)"
        forgetButton.contentTintColor = Palette.error
        let buttonsRow = makeStack([restartButton, finishButton, makeSpacer(), forgetButton], vertical: false, spacing: 8)
        stack.addArrangedSubview(buttonsRow)
        buttonsRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        return makeCard(stack)
    }

    private func buildCompletionCard() -> CardView {
        completionIconLabel = makeLabel("✓", size: 46, weight: .bold, color: Palette.success, alignment: .center)
        completionTitleLabel = makeLabel("You've got it.", size: 26, weight: .bold, color: Palette.text, alignment: .center)
        completionStatsLabel = makeLabel("", size: 13.5, color: Palette.muted, wrap: true, alignment: .center)
        completionRemovedLabel = makeLabel("Password removed from Passdrill.", size: 13, color: Palette.text, wrap: true, alignment: .center)
        completionPromptLabel = makeLabel("Are you ready to forget this password?", size: 13.5, weight: .semibold, color: Palette.text, wrap: true, alignment: .center)
        generateAnotherButton = makeButton("Generate another", target: self, action: #selector(generatePressed(_:)), primary: true)
        keepPracticingButton = makeButton("Keep practicing", target: self, action: #selector(keepPracticingPressed(_:)))
        forgetCompletedButton = makeButton("Forget password", target: self, action: #selector(forgetCompletedPressed(_:)))
        forgetCompletedButton.contentTintColor = Palette.error
        keepPracticingButton.isHidden = true
        forgetCompletedButton.isHidden = true

        let buttons = NSStackView(views: [generateAnotherButton, keepPracticingButton, forgetCompletedButton])
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.orientation = .horizontal
        buttons.spacing = 10
        buttons.alignment = .centerY

        let inner = makeStack([
            completionIconLabel,
            completionTitleLabel,
            completionStatsLabel,
            completionRemovedLabel,
            completionPromptLabel,
            buttons
        ], vertical: true, spacing: 10, alignment: .centerX)
        for label in [completionStatsLabel!, completionRemovedLabel!, completionPromptLabel!] {
            label.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        }

        let outer = NSView()
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: outer.leadingAnchor, constant: 24),
            inner.trailingAnchor.constraint(equalTo: outer.trailingAnchor, constant: -24),
            inner.centerXAnchor.constraint(equalTo: outer.centerXAnchor),
            inner.topAnchor.constraint(equalTo: outer.topAnchor),
            inner.bottomAnchor.constraint(equalTo: outer.bottomAnchor)
        ])
        let card = makeCard(outer, padding: 36)
        return card
    }

    // MARK: Settings window

    @objc private func runAutomatedUITests() { uiRunSelfTest() }

    private func makeSettingsCheck(_ key: String, _ title: String) -> NSButton {
        let check = makeCheck(title, target: self, action: #selector(settingsCheckToggled(_:)))
        check.toolTip = title
        settingsControls[key] = check
        return check
    }

    private func makeSettingsPopup(_ key: String, _ titles: [String], width: CGFloat) -> NSPopUpButton {
        let popup = makePopUp(titles, target: self, action: #selector(settingsPopupChanged(_:)), width: width)
        settingsControls[key] = popup
        return popup
    }

    private func settingsRow(_ title: String, _ control: NSView) -> NSStackView {
        let row = makeStack([makeLabel(title, size: 12.5, color: Palette.text), makeSpacer(), control], vertical: false, spacing: 10)
        return row
    }

    private func buildSettingsWindow() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 720),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "Passdrill Settings"
        w.backgroundColor = Palette.background
        w.isReleasedWhenClosed = false
        w.isRestorable = false
        w.tabbingMode = .disallowed

        let content = NSView(frame: NSRect(x: 0, y: 0, width: 560, height: 720))
        content.wantsLayer = true
        content.layer?.backgroundColor = Palette.background.cgColor
        w.contentView = content

        let stack = makeStack([], vertical: true, spacing: 10, alignment: .leading)
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20)
        ])

        func add(_ view: NSView, fullWidth: Bool = true) {
            stack.addArrangedSubview(view)
            if fullWidth { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        }

        // WINDOW
        add(makeSectionTitle("WINDOW"))
        add(makeSettingsCheck("alwaysOnTop", "Always on top"))
        add(makeSettingsCheck("compactMode", "Compact window mode"))
        add(makeSettingsCheck("largePasswordText", "Larger password text"))

        // PASSWORD DISPLAY
        add(makeSpacer(height: 6))
        add(makeSectionTitle("PASSWORD DISPLAY"))
        let groupingPopup = makeSettingsPopup("grouping", ["Groups of 4", "Groups of 3", "Groups of 6", "Continuous"], width: 140)
        groupingPopup.setAccessibilityLabel("Password grouping")
        add(settingsRow("Group password characters", groupingPopup))
        add(makeSettingsCheck("colorCode", "Color-code character categories"))

        // CLIPBOARD
        add(makeSpacer(height: 6))
        add(makeSectionTitle("CLIPBOARD"))
        let clipboardPopup = makeSettingsPopup("clipboardTimeout", ["10 seconds", "20 seconds", "30 seconds", "60 seconds", "2 minutes"], width: 140)
        clipboardPopup.setAccessibilityLabel("Clipboard expiration")
        add(settingsRow("Clear copied password after", clipboardPopup))

        // PRIVACY
        add(makeSpacer(height: 6))
        add(makeSectionTitle("PRIVACY"))
        let autoHidePopup = makeSettingsPopup("autoHide", ["30 seconds", "1 minute", "2 minutes", "5 minutes", "Never"], width: 140)
        autoHidePopup.setAccessibilityLabel("Hide password after inactivity")
        add(settingsRow("Hide password after inactivity", autoHidePopup))
        add(makeCaption("A privacy cover hides Passdrill whenever it is in the background. Only non-sensitive preferences are remembered."))

        // INPUT
        add(makeSpacer(height: 6))
        add(makeSectionTitle("INPUT"))
        add(makeSettingsCheck("keyboardOnly", "Keyboard-only mode"))
        add(makeCaption("Hides the on-screen Copy, Reveal and Hint buttons. All keyboard shortcuts keep working."))

        // SHORTCUTS
        add(makeSpacer(height: 6))
        add(makeSectionTitle("SHORTCUTS"))
        let shortcuts = makeLabel(
            """
            ⌘N  Generate new password          ⌘R  Reroll password
            ⌘⇧C  Copy password                 ⌘⇧H  Toggle visibility
            ⌘L  Forget password now            ⌘⇧R  Restart practice
            ⌘,  Settings                       ⌘0  Reset generator settings
            Return  Submit typing attempt      Esc  Dismiss menu or hide reveal
            ⌘H  Hide Passdrill                 ⌘Q  Quit and forget
            """,
            size: 11.5, color: Palette.muted, mono: true, wrap: true
        )
        add(shortcuts)

        w.center()
        settingsWindow = w
    }

    @objc private func showSettings(_ sender: Any?) {
        if settingsWindow == nil { buildSettingsWindow() }
        syncSettingsControls()
        guard let w = settingsWindow else { return }
        if let mainScreen = (window.screen ?? NSScreen.main)?.visibleFrame {
            var frame = w.frame
            frame.origin.x = min(max(frame.origin.x, mainScreen.minX), mainScreen.maxX - frame.width)
            frame.origin.y = min(max(frame.origin.y, mainScreen.minY), mainScreen.maxY - frame.height)
            w.setFrameOrigin(frame.origin)
        }
        w.makeKeyAndOrderFront(nil)
        lastActivity = Date()
    }

    @objc private func settingsCheckToggled(_ sender: Any?) {
        guard let check = sender as? NSButton,
              let key = settingsControls.first(where: { $0.value === check })?.key else { return }
        let on = check.state == .on
        switch key {
        case "alwaysOnTop":
            settings.alwaysOnTop = on
            applyWindowLevel()
        case "compactMode":
            settings.compactMode = on
            applyCompactMode(on)
        case "largePasswordText":
            settings.largePasswordText = on
            updatePasswordDisplay()
        case "keyboardOnly":
            settings.keyboardOnly = on
            settings.training.keyboardOnly = on
            updateKeyboardOnlyMode()
        case "colorCode":
            settings.colorCode = on
            updatePasswordDisplay()
        default:
            break
        }
        settings.save()
        syncSettingsControls()
    }

    @objc private func settingsPopupChanged(_ sender: Any?) {
        guard let popup = sender as? NSPopUpButton,
              let key = settingsControls.first(where: { $0.value === popup })?.key else { return }
        switch key {
        case "grouping":
            let order = [4, 3, 6, 0]
            settings.grouping = order[max(0, min(order.count - 1, popup.indexOfSelectedItem))]
            updatePasswordDisplay()
        case "clipboardTimeout":
            let options = AppSettings.clipboardOptions
            settings.clipboardTimeout = options[max(0, min(options.count - 1, popup.indexOfSelectedItem))]
            applyClipboardTimeout()
        case "autoHide":
            let options = AppSettings.autoHideOptions
            settings.autoHideSeconds = options[max(0, min(options.count - 1, popup.indexOfSelectedItem))]
            lastActivity = Date()
        default:
            break
        }
        settings.save()
        syncSettingsControls()
    }

    private func syncSettingsControls() {
        for (key, view) in settingsControls {
            switch key {
            case "alwaysOnTop":
                (view as? NSButton)?.state = settings.alwaysOnTop ? .on : .off
            case "compactMode":
                (view as? NSButton)?.state = settings.compactMode ? .on : .off
            case "largePasswordText":
                (view as? NSButton)?.state = settings.largePasswordText ? .on : .off
            case "keyboardOnly":
                (view as? NSButton)?.state = settings.keyboardOnly ? .on : .off
            case "colorCode":
                (view as? NSButton)?.state = settings.colorCode ? .on : .off
            case "grouping":
                let order = [4, 3, 6, 0]
                (view as? NSPopUpButton)?.selectItem(at: order.firstIndex(of: settings.grouping) ?? 0)
            case "clipboardTimeout":
                (view as? NSPopUpButton)?.selectItem(at: AppSettings.clipboardOptions.firstIndex(of: settings.clipboardTimeout) ?? 1)
            case "autoHide":
                (view as? NSPopUpButton)?.selectItem(at: AppSettings.autoHideOptions.firstIndex(of: settings.autoHideSeconds) ?? 1)
            default:
                break
            }
        }
        if clipboardTimeoutPicker != nil {
            clipboardTimeoutPicker.selectItem(at: AppSettings.clipboardOptions.firstIndex(of: settings.clipboardTimeout) ?? 1)
        }
    }

    private func applyWindowLevel() {
        guard window != nil else { return }
        window.level = settings.alwaysOnTop ? .floating : .normal
    }

    private func applyCompactMode(_ compact: Bool) {
        guard let window = window else { return }
        if compact {
            if normalWindowFrame == nil { normalWindowFrame = window.frame }
            let size = NSSize(width: 880, height: 660)
            var frame = window.frame
            frame.size = size
            if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
                frame.origin.x = min(max(frame.origin.x, visible.minX), max(visible.minX, visible.maxX - size.width))
                frame.origin.y = min(max(frame.origin.y, visible.minY), max(visible.minY, visible.maxY - size.height))
            }
            window.setFrame(frame, display: true, animate: true)
        } else {
            let target = normalWindowFrame ?? NSRect(x: 0, y: 0, width: 1050, height: 790)
            window.setFrame(target, display: true, animate: true)
            normalWindowFrame = nil
        }
    }

    private func updateKeyboardOnlyMode() {
        let hide = settings.keyboardOnly
        copyButton?.isHidden = hide
        revealButton?.isHidden = hide
        hintButton?.isHidden = hide
        if let stack = passwordButtonsStack { stack.layoutSubtreeIfNeeded() }
    }

    // MARK: Option checks

    private func syncOptionChecks() {
        let t = settings.training
        optionChecks["hideAfterVisible"]?.state = t.hideAfterVisible ? .on : .off
        optionChecks["resetOnMistake"]?.state = t.resetOnMistake ? .on : .off
        optionChecks["resetOnMistake"]?.isEnabled = !t.strictMode
        optionChecks["allowBackspace"]?.state = t.allowBackspace ? .on : .off
        optionChecks["allowBackspace"]?.isEnabled = !t.strictMode
        optionChecks["autoSubmit"]?.state = t.autoSubmit ? .on : .off
        optionChecks["maskTyped"]?.state = t.maskTyped ? .on : .off
        optionChecks["showTyped"]?.state = t.maskTyped ? .off : .on
        optionChecks["showMistakes"]?.state = t.showMistakes ? .on : .off
        optionChecks["sound"]?.state = t.sound ? .on : .off
        optionChecks["haptics"]?.state = t.haptics ? .on : .off
        optionChecks["autoForgetOnCompletion"]?.state = t.autoForgetOnCompletion ? .on : .off
        optionChecks["strictMode"]?.state = t.strictMode ? .on : .off
        optionChecks["unlimitedPractice"]?.state = t.unlimitedPractice ? .on : .off
        optionChecks["askBeforeForgetting"]?.state = t.askBeforeForgetting ? .on : .off
        optionChecks["confirmBeforeReplacing"]?.state = t.confirmBeforeReplacing ? .on : .off
    }

    @objc private func optionToggled(_ sender: Any?) {
        guard let check = sender as? NSButton,
              let key = optionChecks.first(where: { $0.value === check })?.key else { return }
        var t = settings.training
        let on = check.state == .on
        switch key {
        case "hideAfterVisible": t.hideAfterVisible = on
        case "resetOnMistake": t.resetOnMistake = on
        case "allowBackspace": t.allowBackspace = on
        case "autoSubmit": t.autoSubmit = on
        case "maskTyped": t.maskTyped = on
        case "showTyped": t.maskTyped = !on
        case "showMistakes": t.showMistakes = on
        case "sound": t.sound = on
        case "haptics": t.haptics = on
        case "autoForgetOnCompletion": t.autoForgetOnCompletion = on
        case "strictMode": t.strictMode = on
        case "unlimitedPractice": t.unlimitedPractice = on
        case "askBeforeForgetting": t.askBeforeForgetting = on
        case "confirmBeforeReplacing": t.confirmBeforeReplacing = on
        default: break
        }
        settings.training = t
        engine.options = t
        if key == "strictMode" && on {
            endTimedReveal(restoreHidden: true)
            if hintCharacters != nil {
                hintCharacters = nil
                updatePasswordDisplay()
            }
        }
        syncOptionChecks()
        syncInputPermissions()
        updateRevealButtonsState()
        settings.save()
        if completeIfGoalsMet() { return }
        refreshPracticeUI()
    }

    private func syncInputPermissions() {
        guard typingContainer != nil else { return }
        typingContainer.textView.allowBackspace = engine.options.effectiveAllowBackspace
        typingContainer.textView.isMasked = settings.training.maskTyped
    }

    @objc private func toggleTrainingOptions(_ sender: Any?) {
        trainingExpanded.toggle()
        updateTrainingOptionsVisibility()
    }

    private func updateTrainingOptionsVisibility() {
        trainingOptionsStack?.isHidden = !trainingExpanded
        if let button = trainingDisclosure {
            setDisclosureTitle(button, trainingExpanded ? "▾ Training options" : "▸ Training options")
        }
    }

    @objc private func toggleAdvanced(_ sender: Any?) {
        advancedExpanded.toggle()
        updateAdvancedVisibility()
    }

    private func updateAdvancedVisibility() {
        advancedStack?.isHidden = !advancedExpanded
        if let button = advancedDisclosure {
            setDisclosureTitle(button, advancedExpanded ? "▾ Advanced options" : "▸ Advanced options")
        }
    }

    // MARK: Training settings

    private func currentGoals() -> TrainingGoals {
        settings.trainingGoals
    }

    private func applyGoalsMirror() {
        let goals = currentGoals()
        visibleGoal = goals.visible
        memoryGoal = goals.memory
    }

    /// A goal or option edit can make the current session complete without a
    /// new attempt (e.g. lowering a goal, or leaving unlimited practice).
    private func completeIfGoalsMet() -> Bool {
        guard sessionActive, !completionVisible,
              !engine.options.unlimitedPractice,
              engine.remaining == 0 else { return false }
        engine.reconcileCompletion()
        handleCompletion()
        return true
    }

    private func syncTrainingControls() {
        guard difficultyPicker != nil else { return }
        if let index = TrainingDifficulty.allCases.firstIndex(of: settings.difficulty) {
            difficultyPicker.selectItem(at: index)
        }
        customVisibleValueLabel.stringValue = "\(settings.customVisible)"
        customMemoryValueLabel.stringValue = "\(settings.customMemory)"
        applyGoalsMirror()
        let isCustom = settings.difficulty == .custom
        customGoalsStack.isHidden = !isCustom
        goalsSummaryLabel.isHidden = isCustom
        goalsSummaryLabel.stringValue = "Includes \(visibleGoal) correct while visible and \(memoryGoal) correct from memory (\(totalGoal) total)."
        customTotalLabel.stringValue = "Total required correct repetitions: \(totalGoal)"
        engine.updateGoals(currentGoals())
        engine.options = settings.training
        finishButton?.isHidden = !settings.training.unlimitedPractice
        typingContainer?.textView.allowBackspace = engine.options.effectiveAllowBackspace
        if sessionActive, visibleGoal == 0, passwordVisible, !completionVisible, engine.totalEarned == 0 {
            passwordVisible = false
            updatePasswordDisplay()
            updateRevealButtonsState()
        }
        if completeIfGoalsMet() { return }
        refreshPracticeUI()
    }

    @objc private func difficultyChanged(_ sender: Any?) {
        guard let popup = sender as? NSPopUpButton else { return }
        let index = max(0, min(TrainingDifficulty.allCases.count - 1, popup.indexOfSelectedItem))
        settings.difficulty = TrainingDifficulty.allCases[index]
        syncTrainingControls()
        settings.save()
    }

    private func changeCustomVisible(_ delta: Int) {
        settings.customVisible = TrainingDifficulty.clampedVisible(settings.customVisible + delta)
        settings.difficulty = .custom
        syncTrainingControls()
        settings.save()
    }

    private func changeCustomMemory(_ delta: Int) {
        settings.customMemory = TrainingDifficulty.clampedMemory(settings.customMemory + delta)
        settings.difficulty = .custom
        syncTrainingControls()
        settings.save()
    }

    @objc private func customVisibleMinusPressed(_ sender: Any?) { changeCustomVisible(-1) }
    @objc private func customVisiblePlusPressed(_ sender: Any?) { changeCustomVisible(1) }
    @objc private func customMemoryMinusPressed(_ sender: Any?) { changeCustomMemory(-1) }
    @objc private func customMemoryPlusPressed(_ sender: Any?) { changeCustomMemory(1) }

    @objc private func resetTrainingSettings(_ sender: Any?) {
        settings.difficulty = .focused
        settings.customVisible = TrainingDifficulty.defaultVisible
        settings.customMemory = TrainingDifficulty.defaultMemory
        settings.training = TrainingOptions()
        engine.options = settings.training
        settings.save()
        syncOptionChecks()
        syncTrainingControls()
        syncInputPermissions()
        updateRevealButtonsState()
        refreshPracticeUI()
    }

    // MARK: Generator settings

    private func saveGeneratorSettings() {
        settings.captureGenerator(from: currentPolicy)
    }

    @objc private func resetGeneratorSettings(_ sender: Any?) {
        let defaults = PasswordPolicy()
        var fresh = PasswordPolicy()
        fresh.customSymbols = defaults.customSymbols
        fresh.excludedCharacters = ""
        currentPolicy = fresh
        saveGeneratorSettings()
        settings.save()
        syncGeneratorControlsFromPolicy()
        focusTypingField()
    }

    private func syncGeneratorControlsFromPolicy() {
        guard presetPicker != nil else { return }
        lengthSlider.doubleValue = Double(currentPolicy.length)
        if lengthField.currentEditor() == nil {
            lengthField.stringValue = "\(currentPolicy.length)"
        }
        presetPicker.selectItem(at: LengthPreset.index(forLength: currentPolicy.length))
        if let index = SymbolPreset.allCases.firstIndex(of: currentPolicy.symbolPreset) {
            symbolPresetPicker.selectItem(at: index)
        }
        if customSymbolsField.currentEditor() == nil {
            customSymbolsField.stringValue = currentPolicy.customSymbols
        }
        if excludedField.currentEditor() == nil {
            excludedField.stringValue = currentPolicy.excludedCharacters
        }
        updateGeneratorUI()
    }

    private func applyLength(_ value: Int) {
        let clamped = min(max(value, 6), 64)
        currentPolicy.length = clamped
        if lengthSlider.doubleValue != Double(clamped) { lengthSlider.doubleValue = Double(clamped) }
        if lengthField.currentEditor() == nil {
            lengthField.stringValue = "\(clamped)"
        }
        presetPicker.selectItem(at: LengthPreset.index(forLength: clamped))
        policyEdited()
    }

    private func policyEdited() {
        saveGeneratorSettings()
        settings.save()
        syncGeneratorControlsFromPolicy()
    }

    @objc private func presetChanged(_ sender: Any?) {
        guard let popup = sender as? NSPopUpButton else { return }
        let index = max(0, min(LengthPreset.all.count - 1, popup.indexOfSelectedItem))
        guard let length = LengthPreset.all[index].length else {
            // "Custom": user-defined length stays as-is.
            return
        }
        applyLength(length)
    }

    @objc private func lengthSliderChanged(_ sender: Any?) {
        let raw = lengthSlider.doubleValue.rounded()
        let value = Int(raw)
        if value != currentPolicy.length {
            applyLength(value)
        } else if lengthSlider.doubleValue != raw {
            lengthSlider.doubleValue = raw
        }
    }

    @objc private func lengthMinusPressed(_ sender: Any?) { applyLength(currentPolicy.length - 1) }
    @objc private func lengthPlusPressed(_ sender: Any?) { applyLength(currentPolicy.length + 1) }

    @objc private func lengthFieldCommitted(_ sender: Any?) {
        commitLengthField()
    }

    private func commitLengthField() {
        let text = lengthField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(text) {
            applyLength(value)
        }
        lengthField.stringValue = "\(currentPolicy.length)"
        updateGeneratorUI()
    }

    @objc private func generatorCheckChanged(_ sender: Any?) {
        if lowercaseCheck.isEnabled { currentPolicy.lowercase = lowercaseCheck.state == .on }
        if uppercaseCheck.isEnabled { currentPolicy.uppercase = uppercaseCheck.state == .on }
        if digitsCheck.isEnabled { currentPolicy.digits = digitsCheck.state == .on }
        if symbolsCheck.isEnabled { currentPolicy.symbols = symbolsCheck.state == .on }
        if excludeAmbiguousCheck.isEnabled { currentPolicy.excludeAmbiguous = excludeAmbiguousCheck.state == .on }
        if excludeSimilarCheck.isEnabled { currentPolicy.excludeSimilarSymbols = excludeSimilarCheck.state == .on }
        if avoidRepeatedCheck.isEnabled { currentPolicy.avoidRepeatedCharacters = avoidRepeatedCheck.state == .on }
        if avoidConsecutiveCheck.isEnabled { currentPolicy.avoidConsecutiveRepeats = avoidConsecutiveCheck.state == .on }
        if easyTypingCheck.isEnabled { currentPolicy.easyTyping = easyTypingCheck.state == .on }
        if numbersOnlyCheck.isEnabled { currentPolicy.numbersOnly = numbersOnlyCheck.state == .on }
        if let changed = sender as? NSButton, changed === customSymbolsCheck, customSymbolsCheck.isEnabled {
            if customSymbolsCheck.state == .on {
                currentPolicy.symbolPreset = .custom
            } else if currentPolicy.symbolPreset == .custom {
                currentPolicy.symbolPreset = .standard
            }
        }
        if numbersOnlyCheck.state == .on && numbersOnlyCheck.isEnabled {
            currentPolicy.numbersOnly = true
        }
        currentPolicy.useCustomSymbols = currentPolicy.symbolPreset == .custom
        policyEdited()
    }

    @objc private func symbolPresetChanged(_ sender: Any?) {
        let index = max(0, min(SymbolPreset.allCases.count - 1, symbolPresetPicker.indexOfSelectedItem))
        currentPolicy.symbolPreset = SymbolPreset.allCases[index]
        currentPolicy.useCustomSymbols = currentPolicy.symbolPreset == .custom
        policyEdited()
    }

    @objc private func customSymbolsCommitted(_ sender: Any?) {
        currentPolicy.customSymbols = customSymbolsField.stringValue
        policyEdited()
    }

    @objc private func excludedCommitted(_ sender: Any?) {
        currentPolicy.excludedCharacters = excludedField.stringValue
        policyEdited()
    }

    // MARK: Text field delegate (length, custom symbols, excluded characters)

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        if field === customPasswordField {
            customPasswordMessageLabel?.stringValue = ""
        } else if field === lengthField {
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let value = Int(text), (6...64).contains(value), value != currentPolicy.length {
                applyLength(value)
            }
        } else if field === customSymbolsField {
            currentPolicy.customSymbols = field.stringValue
            currentPolicy.symbolPreset = .custom
            currentPolicy.useCustomSymbols = true
            policyEdited()
        } else if field === excludedField {
            currentPolicy.excludedCharacters = field.stringValue
            policyEdited()
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        if field === lengthField {
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let value = Int(text) {
                applyLength(value)
            }
            field.stringValue = "\(currentPolicy.length)"
            updateGeneratorUI()
        } else if field === customSymbolsField {
            currentPolicy.customSymbols = field.stringValue
            policyEdited()
        } else if field === excludedField {
            currentPolicy.excludedCharacters = field.stringValue
            policyEdited()
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard let field = control as? NSTextField else { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if field === customPasswordField {
                customPasswordSubmitted(nil)
                return true
            }
            if field === lengthField {
                commitLengthField()
            } else if field === customSymbolsField {
                currentPolicy.customSymbols = field.stringValue
                policyEdited()
            } else if field === excludedField {
                currentPolicy.excludedCharacters = field.stringValue
                policyEdited()
            }
            focusTypingField()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if field === customPasswordField {
                cancelCustomPasswordEntry(nil)
                return true
            }
            if field === lengthField {
                lengthField.stringValue = "\(currentPolicy.length)"
            } else if field === customSymbolsField {
                field.stringValue = currentPolicy.customSymbols
            } else if field === excludedField {
                field.stringValue = currentPolicy.excludedCharacters
            }
            focusTypingField()
            return true
        }
        return false
    }

    private func updateGeneratorUI() {
        guard generateButton != nil else { return }

        let numbersOnly = currentPolicy.numbersOnly
        let easy = currentPolicy.easyTyping
        let symbolsUsable = !numbersOnly && !easy

        lowercaseCheck.state = currentPolicy.lowercase ? .on : .off
        uppercaseCheck.state = currentPolicy.uppercase ? .on : .off
        digitsCheck.state = (numbersOnly || currentPolicy.digits) ? .on : .off
        symbolsCheck.state = (symbolsUsable && currentPolicy.symbols) ? .on : .off
        lowercaseCheck.isEnabled = !numbersOnly
        uppercaseCheck.isEnabled = !numbersOnly
        digitsCheck.isEnabled = !numbersOnly
        symbolsCheck.isEnabled = symbolsUsable

        excludeAmbiguousCheck.state = currentPolicy.excludeAmbiguous ? .on : .off
        excludeSimilarCheck.state = currentPolicy.excludeSimilarSymbols ? .on : .off
        avoidRepeatedCheck.state = currentPolicy.avoidRepeatedCharacters ? .on : .off
        avoidConsecutiveCheck.state = currentPolicy.avoidConsecutiveRepeats ? .on : .off
        easyTypingCheck.state = easy ? .on : .off
        numbersOnlyCheck.state = numbersOnly ? .on : .off
        customSymbolsCheck.state = currentPolicy.symbolPreset == .custom ? .on : .off

        let symbolControlsOn = symbolsUsable && currentPolicy.symbols
        symbolPresetPicker.isEnabled = symbolControlsOn
        customSymbolsCheck.isEnabled = symbolControlsOn
        customSymbolsField.isEnabled = symbolControlsOn && currentPolicy.symbolPreset == .custom
        customSymbolsRow.isHidden = currentPolicy.symbolPreset != .custom
        symbolPresetInfoLabel.textColor = Palette.muted
        if let preset = symbolPresetPicker.selectedItem?.title {
            let list = currentPolicy.symbolPreset == .custom ? currentPolicy.customSymbols : (currentPolicy.symbolPreset.characters ?? "")
            if symbolsUsable && list.isEmpty {
                symbolPresetInfoLabel.stringValue = "No characters in this set."
            } else if symbolsUsable {
                symbolPresetInfoLabel.stringValue = list
            } else {
                symbolPresetInfoLabel.stringValue = "Special characters are off."
            }
            _ = preset
        }

        let message = currentPolicy.validationMessage
        if let message = message {
            generatorMessageLabel.stringValue = message
            generatorMessageLabel.isHidden = false
            generatorMessageLabel.textColor = Palette.error
            strengthLabel.stringValue = "—"
            strengthLabel.textColor = Palette.muted
            strengthBitsLabel.stringValue = ""
            strengthBar.fillColor = Palette.raised
            animateStrength(to: 0)
        } else {
            generatorMessageLabel.stringValue = ""
            generatorMessageLabel.isHidden = true
            if currentPolicy.customSymbolsMessage != nil {
                // handled above by validationMessage
            } else if currentPolicy.symbolPreset == .custom && currentPolicy.symbols && currentPolicy.easyTyping == false && currentPolicy.numbersOnly == false && currentPolicy.customSymbols.isEmpty {
                generatorMessageLabel.stringValue = "Custom special characters are empty."
                generatorMessageLabel.isHidden = false
            }
            let bits = currentPolicy.entropyBits
            let level = StrengthLevel.forBits(bits)
            let color = Palette.strength(level)
            strengthLabel.stringValue = level.title
            strengthLabel.textColor = color
            if currentPolicy.entropyIsUpperBound {
                strengthBitsLabel.stringValue = String(format: "≤ %.0f bits · upper bound", bits)
            } else {
                strengthBitsLabel.stringValue = String(format: "%.0f bits", bits)
            }
            strengthBar.fillColor = color
            animateStrength(to: CGFloat(level.rawValue + 1))
        }

        shortWarningLabel.isHidden = currentPolicy.length >= 16

        generateButton.isEnabled = message == nil
        rerollButton.isEnabled = message == nil
        cardRerollButton.isEnabled = message == nil
        generateAnotherButton.isEnabled = message == nil
    }

    private func animateStrength(to value: CGFloat) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            strengthBar.fill = value
        } else {
            strengthBar.animator().fill = value
        }
    }

    // MARK: Generation and replacement

    /// Pull the latest editor contents into `currentPolicy` before validating or
    /// generating. Nothing here touches the active password.
    private func refreshPolicyFromFields() {
        let lengthText = lengthField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(lengthText) {
            currentPolicy.length = min(max(value, 6), 64)
        }
        currentPolicy.customSymbols = customSymbolsField.stringValue
        currentPolicy.excludedCharacters = excludedField.stringValue
        currentPolicy.useCustomSymbols = currentPolicy.symbolPreset == .custom
        saveGeneratorSettings()
        syncGeneratorControlsFromPolicy()
    }

    @objc private func generatePressed(_ sender: Any?) { requestGeneration() }
    @objc private func rerollPressed(_ sender: Any?) { requestGeneration() }

    private func requestGeneration() {
        refreshPolicyFromFields()
        guard currentPolicy.validationMessage == nil else {
            updateGeneratorUI()
            return
        }
        let practicedOrCopied = sessionActive && (engine.totalAttempts > 0 || passwordCopied)
        if practicedOrCopied && settings.training.confirmBeforeReplacing {
            pendingReplacement = true
            pendingReplacementIsCustom = false
            showConfirmOverlay()
            return
        }
        pendingReplacement = false
        pendingReplacementIsCustom = false
        performGeneration(focus: true)
    }

    /// Validate → generate securely → keep the old password if anything fails →
    /// otherwise install the new password and reset counters.
    private func performGeneration(focus: Bool) {
        refreshPolicyFromFields()
        if let message = currentPolicy.validationMessage {
            generatorMessageLabel.stringValue = message
            generatorMessageLabel.isHidden = false
            updateGeneratorUI()
            return
        }
        let bytes: [UInt8]
        do {
            bytes = try PasswordGenerator.generate(currentPolicy)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? "Could not generate a password with these settings."
            generatorMessageLabel.stringValue = message
            generatorMessageLabel.isHidden = false
            return   // old password and practice state stay untouched
        }
        installActivePassword(bytes: bytes, policy: currentPolicy, focus: focus)
    }

    /// Installs a generated or user-supplied password as the active session.
    /// The caller must have validated `bytes`; the previous secret is scrubbed.
    private func installActivePassword(bytes: [UInt8], policy: PasswordPolicy?, focus: Bool) {
        hideCustomPasswordEntry(focusTyping: false)
        scrubSecrets()
        hideConfirmOverlay()

        activePassword = bytes
        activePolicy = policy
        passwordGeneration &+= 1
        engine.updateGoals(currentGoals())
        engine.options = settings.training
        engine.start()
        passwordVisible = visibleGoal > 0
        timedRevealActive = false
        hintCharacters = nil
        sessionActive = true
        completionVisible = false
        passwordCopied = false

        passwordCard.isHidden = false
        practiceCard.isHidden = false
        completionCard.isHidden = true
        leaveTypingFocusIfNeeded()
        typingContainer.textView.clearSilently()
        typingContainer.placeholderLabel.isHidden = false
        clearFeedback()

        syncInputPermissions()
        updatePasswordDisplay()
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
        saveGeneratorSettings()
        settings.save()
        lastActivity = Date()
        if focus { focusTypingField() }
    }

    private func leaveTypingFocusIfNeeded() {
        // Nothing to do in the normal path: the typing view is reused. Kept as
        // a hook so the completion/forget paths can release first responder.
    }

    /// Zeros the active password buffer and clears every secret-bearing place:
    /// labels, hints, typing input, reveal timers and Passdrill's clipboard copy.
    private func scrubSecrets() {
        revealSerial &+= 1
        revealTimer?.invalidate()
        revealTimer = nil
        timedRevealActive = false
        hintCharacters = nil
        autoSubmitted = false

        for index in activePassword.indices { activePassword[index] = 0 }
        activePassword.removeAll(keepingCapacity: false)
        activePolicy = nil
        passwordGeneration &+= 1

        copyFeedbackToken &+= 1
        copyButton?.title = "Copy password"
        clearOwnedClipboard()

        typingContainer?.textView.clearSilently()
        typingContainer?.placeholderLabel.isHidden = false
        typingContainer?.textView.undoManager?.removeAllActions()
        customPasswordField?.stringValue = ""
        customPasswordMessageLabel?.stringValue = ""
        passwordField?.attributedStringValue = NSAttributedString(string: "—", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular),
            .foregroundColor: Palette.subtle
        ])
        passwordLengthLabel?.stringValue = ""
        capsLockLabel?.isHidden = true
        settings.training.maskTyped ? (typingContainer?.textView.isMasked = true) : (typingContainer?.textView.isMasked = false)
        engine.start()
    }

    /// Manual Forget, Finish, and app-level scrubbing all go through this.
    private func wipeSecretState() {
        scrubSecrets()
        hideCustomPasswordEntry(focusTyping: false)
        hideConfirmOverlay()
        sessionActive = false
        passwordVisible = false
        passwordCopied = false
        completionVisible = false
        refreshPracticeUI()
        updateRevealButtonsState()
        updateTypedCount()
    }

    // MARK: Password display

    private func displayColor(for byte: UInt8) -> NSColor {
        if byte >= 97 && byte <= 122 { return Palette.lowercase }
        if byte >= 65 && byte <= 90 { return Palette.uppercase }
        if byte >= 48 && byte <= 57 { return Palette.number }
        return Palette.symbol
    }

    private func updatePasswordDisplay() {
        guard passwordField != nil else { return }
        let fontSize: CGFloat = settings.largePasswordText ? 34 : 26
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 8
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.alignment = .left
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: Palette.text,
            .paragraphStyle: paragraph,
            .kern: settings.grouping > 0 ? 0.4 : 1.4
        ]

        guard sessionActive, !activePassword.isEmpty else {
            passwordField.attributedStringValue = NSAttributedString(string: "—", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular),
                .foregroundColor: Palette.subtle
            ])
            passwordLengthLabel.stringValue = ""
            return
        }

        passwordLengthLabel.stringValue = "\(activePassword.count) characters"
        let grouping = settings.grouping
        let colorCode = settings.colorCode
        let bytes = activePassword
        let result = NSMutableAttributedString()

        if passwordVisible {
            for (index, byte) in bytes.enumerated() {
                if grouping > 0 && index > 0 && index % grouping == 0 {
                    result.append(NSAttributedString(string: " ", attributes: baseAttrs))
                }
                var attrs = baseAttrs
                if colorCode { attrs[.foregroundColor] = displayColor(for: byte) }
                result.append(NSAttributedString(string: String(decoding: [byte], as: UTF8.self), attributes: attrs))
            }
        } else if let hint = hintCharacters, hint.count == bytes.count {
            for (index, character) in hint.enumerated() {
                if grouping > 0 && index > 0 && index % grouping == 0 {
                    result.append(NSAttributedString(string: " ", attributes: baseAttrs))
                }
                if let character = character {
                    var attrs = baseAttrs
                    if let ascii = character.asciiValue {
                        if colorCode { attrs[.foregroundColor] = displayColor(for: ascii) }
                    }
                    result.append(NSAttributedString(string: String(character), attributes: attrs))
                } else {
                    var attrs = baseAttrs
                    attrs[.foregroundColor] = Palette.subtle
                    attrs[.kern] = 2.0
                    result.append(NSAttributedString(string: "•", attributes: attrs))
                }
            }
        } else {
            var hiddenAttrs = baseAttrs
            hiddenAttrs[.foregroundColor] = Palette.muted
            hiddenAttrs[.kern] = 2.0
            for index in 0..<bytes.count {
                if grouping > 0 && index > 0 && index % grouping == 0 {
                    result.append(NSAttributedString(string: " ", attributes: baseAttrs))
                }
                result.append(NSAttributedString(string: "•", attributes: hiddenAttrs))
            }
        }

        passwordField.attributedStringValue = result
        passwordField.setAccessibilityLabel(passwordVisible ? "Password, visible" : "Password, hidden")
    }

    @objc private func showDisplayMenu(_ sender: Any?) {
        guard let button = sender as? NSButton else { return }
        let menu = NSMenu()
        let groupingOptions: [(String, Int)] = [
            ("Group password into sets of four", 4),
            ("Group password into sets of three", 3),
            ("Group password into sets of six", 6),
            ("Show continuous password", 0)
        ]
        for (title, value) in groupingOptions {
            let item = NSMenuItem(title: title, action: #selector(displayOptionChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = "grouping:\(value)"
            item.state = settings.grouping == value ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let colorItem = NSMenuItem(title: "Color-code character categories", action: #selector(displayOptionChosen(_:)), keyEquivalent: "")
        colorItem.target = self
        colorItem.representedObject = "colorCode"
        colorItem.state = settings.colorCode ? .on : .off
        menu.addItem(colorItem)
        _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func displayOptionChosen(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let raw = item.representedObject as? String else { return }
        if raw == "colorCode" {
            settings.colorCode.toggle()
        } else if raw.hasPrefix("grouping:"), let value = Int(raw.dropFirst("grouping:".count)) {
            settings.grouping = value
        }
        settings.save()
        syncSettingsControls()
        updatePasswordDisplay()
        focusTypingField()
    }

    // MARK: Visibility, hints, Escape

    private func updateRevealButtonsState() {
        guard revealButton != nil else { return }
        let strict = settings.training.strictMode
        revealButton.title = passwordVisible ? "Hide" : "Reveal"
        revealButton.isEnabled = sessionActive && (passwordVisible || !strict)
        hintButton.isEnabled = sessionActive && !strict && !passwordVisible
        copyButton.isEnabled = sessionActive
        clearClipboardButton.isEnabled = clipboardChangeCount != nil
    }

    @objc private func toggleVisibilityPressed(_ sender: Any?) {
        guard sessionActive, !activePassword.isEmpty else { return }
        if timedRevealActive {
            endTimedReveal(restoreHidden: true)
            focusTypingFieldIfAllowed()
            return
        }
        if passwordVisible {
            passwordVisible = false
            hintCharacters = nil
        } else {
            if settings.training.strictMode {
                flashFeedback("Reveal is off in strict mode.", color: Palette.warning)
                return
            }
            hintCharacters = nil
            // Any user-requested hidden → visible transition is assistance,
            // including during early hidden practice before the visible goal.
            engine.recordReveal(passwordVisible: false)
            passwordVisible = true
        }
        updatePasswordDisplay()
        updateRevealButtonsState()
        refreshPracticeUI()
        focusTypingField()
    }

    @objc private func showHintMenu(_ sender: Any?) {
        guard sessionActive, !settings.training.strictMode, !passwordVisible, let button = sender as? NSButton else { return }
        let menu = NSMenu()
        for style in HintStyle.allCases {
            let item = NSMenuItem(title: style.title, action: #selector(hintChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = settings.training.hintStyle == style ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let note = NSMenuItem(title: "Hints never count as blind memory reps", action: nil, keyEquivalent: "")
        note.isEnabled = false
        menu.addItem(note)
        _ = menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func hintChosen(_ sender: Any?) {
        guard let item = sender as? NSMenuItem, let raw = item.representedObject as? String, let style = HintStyle(rawValue: raw) else { return }
        settings.training.hintStyle = style
        settings.save()
        guard sessionActive, !activePassword.isEmpty, !settings.training.strictMode, !passwordVisible else { return }
        applyHint(style)
    }

    private func applyHint(_ style: HintStyle) {
        guard !activePassword.isEmpty else { return }
        if timedRevealActive { endTimedReveal(restoreHidden: true) }

        switch style {
        case .reveal2, .reveal5:
            hintCharacters = nil
            engine.recordHint(passwordVisible: false)
            passwordVisible = true
            timedRevealActive = true
            updatePasswordDisplay()
            revealSerial &+= 1
            let serial = revealSerial
            let generation = passwordGeneration
            revealTimer?.invalidate()
            let seconds: TimeInterval = style == .reveal2 ? 2.0 : 5.0
            let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                // An old timer must never change the display of a password
                // that has since been forgotten or replaced.
                guard self.revealSerial == serial, self.passwordGeneration == generation else { return }
                self.revealTimer = nil
                self.timedRevealActive = false
                guard self.sessionActive else { return }
                self.passwordVisible = false
                self.updatePasswordDisplay()
                self.updateRevealButtonsState()
                self.refreshPracticeUI()
                self.focusTypingFieldIfAllowed()
            }
            revealTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        default:
            let count = activePassword.count
            var hint = [Character?](repeating: nil, count: count)
            func reveal(_ index: Int) {
                guard index >= 0, index < count else { return }
                hint[index] = Character(String(decoding: [activePassword[index]], as: UTF8.self))
            }
            switch style {
            case .first:
                reveal(0)
            case .last:
                reveal(count - 1)
            case .firstAndLast:
                reveal(0)
                reveal(count - 1)
            case .groupStarts:
                let size = settings.grouping > 0 ? settings.grouping : 4
                var index = 0
                while index < count {
                    reveal(index)
                    index += size
                }
            default:
                break
            }
            engine.recordHint(passwordVisible: false)
            hintCharacters = hint
            updatePasswordDisplay()
        }
        updateRevealButtonsState()
        refreshPracticeUI()
        focusTypingField()
    }

    private func endTimedReveal(restoreHidden: Bool) {
        revealSerial &+= 1
        revealTimer?.invalidate()
        revealTimer = nil
        guard timedRevealActive else { return }
        timedRevealActive = false
        if restoreHidden && sessionActive {
            passwordVisible = false
            updatePasswordDisplay()
        }
        updateRevealButtonsState()
        refreshPracticeUI()
    }

    private func handleEscape() {
        if confirmOverlay != nil && !confirmOverlay.isHidden {
            cancelReplacePressed(nil)
            return
        }
        if customEntryOverlay != nil && !customEntryOverlay.isHidden {
            cancelCustomPasswordEntry(nil)
            return
        }
        if timedRevealActive {
            endTimedReveal(restoreHidden: true)
            focusTypingField()
            return
        }
        if hintCharacters != nil {
            hintCharacters = nil
            updatePasswordDisplay()
            return
        }
        if sessionActive && passwordVisible {
            passwordVisible = false
            updatePasswordDisplay()
            updateRevealButtonsState()
            refreshPracticeUI()
        }
    }

    // MARK: Privacy cover

    private func showPrivacyCover() {
        privacyCover?.isHidden = false
        // Keep the cover above confirmation and password-entry overlays too.
        if let cover = privacyCover, let root = root {
            root.addSubview(cover, positioned: .above, relativeTo: nil)
        }
    }

    private func hidePrivacyCover() {
        if privacyCover != nil, !privacyCover.isHidden {
            privacyCover.isHidden = true
        }
        lastActivity = Date()
    }

    // MARK: Replacement confirmation overlay

    private func showConfirmOverlay() {
        guard confirmOverlay != nil else { return }
        if timedRevealActive { endTimedReveal(restoreHidden: true) }
        confirmOverlay.isHidden = false
        root.addSubview(confirmOverlay, positioned: .above, relativeTo: nil)
        leaveTypingFocus()
    }

    private func hideConfirmOverlay() {
        confirmOverlay?.isHidden = true
        pendingReplacement = false
        pendingReplacementIsCustom = false
    }

    @objc private func replacePressed(_ sender: Any?) {
        let replaceWithCustom = pendingReplacementIsCustom
        hideConfirmOverlay()
        if replaceWithCustom {
            installCustomPassword()
        } else {
            performGeneration(focus: true)
        }
    }

    @objc private func cancelReplacePressed(_ sender: Any?) {
        hideConfirmOverlay()
        if customEntryOverlay != nil && !customEntryOverlay.isHidden {
            window.makeFirstResponder(customPasswordField)
        } else {
            focusTypingField()
        }
    }

    // MARK: Custom password entry

    @objc private func showOwnPasswordEntry(_ sender: Any?) {
        guard customEntryOverlay != nil else { return }
        if timedRevealActive { endTimedReveal(restoreHidden: true) }
        customPasswordField.stringValue = ""
        customPasswordMessageLabel.stringValue = ""
        customEntryOverlay.isHidden = false
        root.addSubview(customEntryOverlay, positioned: .above, relativeTo: nil)
        window.makeFirstResponder(customPasswordField)
        lastActivity = Date()
    }

    private func hideCustomPasswordEntry(focusTyping: Bool) {
        customPasswordField?.stringValue = ""
        customPasswordMessageLabel?.stringValue = ""
        customEntryOverlay?.isHidden = true
        if focusTyping {
            focusTypingField()
        }
    }

    @objc private func cancelCustomPasswordEntry(_ sender: Any?) {
        hideConfirmOverlay()
        hideCustomPasswordEntry(focusTyping: true)
    }

    @objc private func customPasswordSubmitted(_ sender: Any?) {
        let text = customPasswordField.stringValue
        if let message = CustomPassword.validationMessage(for: text) {
            customPasswordMessageLabel.stringValue = message
            window.makeFirstResponder(customPasswordField)
            return
        }
        let practicedOrCopied = sessionActive && (engine.totalAttempts > 0 || passwordCopied)
        if practicedOrCopied && settings.training.confirmBeforeReplacing {
            pendingReplacement = true
            pendingReplacementIsCustom = true
            showConfirmOverlay()
            return
        }
        installCustomPassword()
    }

    private func installCustomPassword() {
        let text = customPasswordField.stringValue
        if let message = CustomPassword.validationMessage(for: text) {
            customPasswordMessageLabel.stringValue = message
            window.makeFirstResponder(customPasswordField)
            return
        }
        let bytes = CustomPassword.bytes(for: text)
        installActivePassword(bytes: bytes, policy: nil, focus: true)
    }

    // MARK: Clipboard

    private func clearOwnedClipboard() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        clipboardDeadline = nil
        clipboardCopiedAt = nil
        if let owned = clipboardChangeCount {
            let pasteboard = NSPasteboard.general
            if pasteboard.changeCount == owned {
                pasteboard.clearContents()
            }
        }
        clipboardChangeCount = nil
        clearClipboardButton?.isEnabled = false
        clipboardLabel?.stringValue = "No password on the clipboard."
    }

    private func startClipboardTimer() {
        clipboardTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.updateClipboardTick()
        }
        clipboardTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateClipboardTick() {
        guard let owned = clipboardChangeCount, let deadline = clipboardDeadline else { return }
        let pasteboard = NSPasteboard.general
        if pasteboard.changeCount != owned {
            // Another app owns the clipboard now. Leave it alone.
            clipboardTimer?.invalidate()
            clipboardTimer = nil
            clipboardChangeCount = nil
            clipboardDeadline = nil
            clipboardCopiedAt = nil
            passwordCopied = false
            clearClipboardButton?.isEnabled = false
            clipboardLabel?.stringValue = "Clipboard was changed by another app; left untouched."
            return
        }
        let remaining = deadline.timeIntervalSinceNow
        if remaining <= 0 {
            pasteboard.clearContents()
            clipboardTimer?.invalidate()
            clipboardTimer = nil
            clipboardChangeCount = nil
            clipboardDeadline = nil
            clipboardCopiedAt = nil
            passwordCopied = false
            clearClipboardButton?.isEnabled = false
            clipboardLabel?.stringValue = "Clipboard cleared."
            return
        }
        let seconds = max(1, Int(ceil(remaining)))
        clipboardLabel?.stringValue = "Clipboard clears in \(seconds)s."
    }

    @objc private func copyPressed(_ sender: Any?) {
        copyActivePassword()
    }

    private func copyActivePassword() {
        guard sessionActive, !activePassword.isEmpty else { return }
        let secret = String(decoding: activePassword, as: UTF8.self)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.prepareForNewContents(with: [.currentHostOnly])
        pasteboard.setString(secret, forType: .string)
        clipboardChangeCount = pasteboard.changeCount
        passwordCopied = true
        let copiedAt = Date()
        clipboardCopiedAt = copiedAt
        clipboardDeadline = copiedAt.addingTimeInterval(TimeInterval(settings.clipboardTimeout))
        copyButton.title = "✓ Copied"
        copyFeedbackToken &+= 1
        let token = copyFeedbackToken
        // Run-loop timer (common modes) so the title also reverts while a menu
        // is open, and it can be cancelled by bumping the token.
        let resetTimer = Timer(timeInterval: 1.6, repeats: false) { [weak self] _ in
            guard let self = self, self.copyFeedbackToken == token else { return }
            self.copyButton.title = "Copy password"
        }
        RunLoop.main.add(resetTimer, forMode: .common)
        clearClipboardButton.isEnabled = true
        startClipboardTimer()
        updateClipboardTick()
    }

    @objc private func clearClipboardPressed(_ sender: Any?) {
        guard clipboardChangeCount != nil else { return }
        let pasteboard = NSPasteboard.general
        if let owned = clipboardChangeCount, pasteboard.changeCount == owned {
            pasteboard.clearContents()
            clipboardLabel?.stringValue = "Clipboard cleared."
        } else {
            clipboardLabel?.stringValue = "Clipboard was changed by another app; left untouched."
        }
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        clipboardChangeCount = nil
        clipboardDeadline = nil
        clipboardCopiedAt = nil
        passwordCopied = false
        clearClipboardButton.isEnabled = false
    }

    private func applyClipboardTimeout() {
        syncSettingsControls()
        if let copiedAt = clipboardCopiedAt, clipboardChangeCount != nil {
            clipboardDeadline = copiedAt.addingTimeInterval(TimeInterval(settings.clipboardTimeout))
            updateClipboardTick()
        }
    }

    @objc private func clipboardTimeoutChanged(_ sender: Any?) {
        guard let popup = sender as? NSPopUpButton else { return }
        let options = AppSettings.clipboardOptions
        settings.clipboardTimeout = options[max(0, min(options.count - 1, popup.indexOfSelectedItem))]
        settings.save()
        applyClipboardTimeout()
    }

    // MARK: Inactivity auto-hide

    private func startInactivityTimer() {
        inactivityTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.inactivityTick()
        }
        inactivityTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func inactivityTick() {
        guard settings.autoHideSeconds > 0, sessionActive, passwordVisible else { return }
        guard Date().timeIntervalSince(lastActivity) >= TimeInterval(settings.autoHideSeconds) else { return }
        if timedRevealActive {
            timedRevealActive = false
            revealSerial &+= 1
            revealTimer?.invalidate()
            revealTimer = nil
        }
        passwordVisible = false
        hintCharacters = nil
        updatePasswordDisplay()
        updateRevealButtonsState()
        refreshPracticeUI()
    }

    private func cancelAllTimers() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        revealTimer?.invalidate()
        revealTimer = nil
        inactivityTimer?.invalidate()
        inactivityTimer = nil
    }

    // MARK: Typing practice

    private func configureTypingCallbacks() {
        let tv = typingContainer.textView
        tv.onChange = { [weak self] in self?.typedTextChanged() }
        tv.onInsert = { [weak self] in self?.autoSubmitIfReady() }
        tv.onSubmit = { [weak self] in self?.submitAttempt() }
        tv.onEscape = { [weak self] in self?.handleEscape() }
        tv.onBlockedInput = { [weak self] message in
            self?.flashFeedback(message, color: Palette.warning)
            self?.focusTypingField()
        }
        tv.onBackspaceDenied = { [weak self] in
            self?.flashFeedback("Backspace is off for this practice.", color: Palette.warning)
        }
        tv.onFlagsChanged = { [weak self] in self?.updateCapsLockWarning() }
        tv.onFocusChange = { [weak self] focused in self?.typingContainer.setFocused(focused) }
    }

    private func updateCapsLockWarning() {
        let on = NSEvent.modifierFlags.contains(.capsLock) && sessionActive
        capsLockLabel?.isHidden = !on
    }

    private func typedTextChanged() {
        autoSubmitted = false
        let text = typingContainer.textView.realText
        typingContainer.placeholderLabel.isHidden = !text.isEmpty || !sessionActive
        updateTypedCount()
    }

    /// Auto-submit only on an insertion that lands exactly on the target
    /// length. Deletions and overlength edits never create attempts.
    private func autoSubmitIfReady() {
        guard sessionActive, !completionVisible, !activePassword.isEmpty else { return }
        guard engine.options.effectiveAutoSubmit else { return }
        guard typingContainer.textView.realText.count == activePassword.count else { return }
        submitAttempt(auto: true)
    }

    private func updateTypedCount() {
        guard charCountLabel != nil else { return }
        let typed = typingContainer.textView.realText.count
        let total = sessionActive ? activePassword.count : 0
        charCountLabel.stringValue = "\(typed) / \(total) characters"
    }

    private func flashFeedback(_ message: String, color: NSColor) {
        feedbackLabel?.stringValue = message
        feedbackLabel?.textColor = color
    }

    private func clearFeedback() {
        feedbackLabel?.stringValue = ""
        feedbackLabel?.textColor = Palette.muted
    }

    private func refreshPracticeUI() {
        guard phaseLabel != nil else { return }
        finishButton?.isHidden = !engine.options.unlimitedPractice
        checkButton?.isEnabled = sessionActive && !completionVisible
        typingContainer.textView.allowBackspace = engine.options.effectiveAllowBackspace

        repsLabel.stringValue = "\(engine.totalEarned) / \(engine.totalGoal)"
        let phaseAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .bold),
            .kern: 1.2
        ]
        if passwordVisible {
            if engine.visibleCorrect < engine.visibleGoal {
                var attrs = phaseAttrs
                attrs[.foregroundColor] = Palette.accent
                phaseLabel.attributedStringValue = NSAttributedString(string: "TYPE IT AGAIN", attributes: attrs)
                instructionLabel.stringValue = "Type your password exactly as shown."
            } else {
                var attrs = phaseAttrs
                attrs[.foregroundColor] = Palette.warning
                phaseLabel.attributedStringValue = NSAttributedString(string: "PASSWORD VISIBLE", attributes: attrs)
                instructionLabel.stringValue = "Press Hide (⌘⇧H) when you're ready to practice from memory."
            }
        } else {
            var attrs = phaseAttrs
            attrs[.foregroundColor] = Palette.accent
            phaseLabel.attributedStringValue = NSAttributedString(string: "FROM MEMORY", attributes: attrs)
            instructionLabel.stringValue = "Type your password from memory."
        }

        let targetProgress = CGFloat(engine.progress)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            practiceProgressBar.progress = targetProgress
        } else {
            practiceProgressBar.animator().progress = targetProgress
        }
        progressPercentLabel.stringValue = "\(engine.progressPercent)%"
        correctStatLabel.stringValue = "\(engine.totalCorrect)"
        mistakesStatLabel.stringValue = "\(engine.totalMistakes)"
        accuracyStatLabel.stringValue = "\(engine.accuracyPercent)%"
        remainingStatLabel.stringValue = "\(engine.remaining)"

        if !sessionActive {
            typingContainer.placeholderLabel.stringValue = "Generate a password first."
            clearFeedback()
        } else {
            typingContainer.placeholderLabel.stringValue = "Type your password…"
        }
        updateCapsLockWarning()
    }

    private func mistakeMessage(typed: [UInt8], target: [UInt8], showMistakes: Bool) -> String {
        guard showMistakes else { return "Not quite. Try again." }
        if typed.count < target.count {
            let difference = target.count - typed.count
            return "Your password is \(difference) character\(difference == 1 ? "" : "s") too short."
        }
        if typed.count > target.count {
            let difference = typed.count - target.count
            return "Your password is \(difference) character\(difference == 1 ? "" : "s") too long."
        }
        var index = 0
        while index < target.count && typed[index] == target[index] { index += 1 }
        return "Incorrect character at position \(min(index + 1, target.count))."
    }

    private func shakeTypingField() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        guard let layer = typingContainer.layer else { return }
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        animation.values = [0, -7, 7, -5, 5, -3, 3, 0]
        animation.duration = 0.32
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "passdrill.shake")
    }

    private func animateSuccessFeedback() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        feedbackLabel.alphaValue = 0.25
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            feedbackLabel.animator().alphaValue = 1.0
        }
    }

    private func playSuccessSound() {
        guard let sound = NSSound(named: "Tink") else { return }
        sound.volume = 0.35
        sound.play()
    }

    @objc private func checkPressed(_ sender: Any?) {
        submitAttempt()
    }

    private func submitAttempt(auto: Bool = false) {
        guard sessionActive, !activePassword.isEmpty else { return }
        if completionVisible { return }
        if confirmOverlay != nil && !confirmOverlay.isHidden { return }
        if customEntryOverlay != nil && !customEntryOverlay.isHidden { return }
        if let cover = privacyCover, !cover.isHidden { return }
        if !auto && autoSubmitted { return }

        let tv = typingContainer.textView
        // Making an attempt during a timed reveal ends the reveal; the attempt
        // is treated as hinted, never as blind memory.
        if timedRevealActive {
            endTimedReveal(restoreHidden: true)
        }
        let currentlyVisible = passwordVisible
        if currentlyVisible && engine.visibleCorrect >= engine.visibleGoal {
            hintCharacters = nil
            updatePasswordDisplay()
            flashFeedback("Hide the password (⌘⇧H) to continue from memory.", color: Palette.warning)
            focusTypingField()
            return
        }

        let typed = Array(tv.realText.utf8)
        if typed.isEmpty {
            flashFeedback("Type your password first.", color: Palette.muted)
            focusTypingField()
            return
        }

        let target = activePassword
        let isCorrect = typed == target
        hintCharacters = nil

        let outcome = engine.attempt(correct: isCorrect, passwordVisible: currentlyVisible)

        switch outcome {
        case .correct(let completed):
            if completed {
                handleCompletion()
                return
            }
            tv.setText("")
            typingContainer.placeholderLabel.isHidden = false
            if currentlyVisible {
                if engine.visibleCorrect >= engine.visibleGoal {
                    if engine.options.hideAfterVisible {
                        passwordVisible = false
                        timedRevealActive = false
                        updatePasswordDisplay()
                        flashFeedback("✓ Correct! Visible repetitions complete — now type it from memory.", color: Palette.success)
                    } else {
                        flashFeedback("✓ Correct! Press Hide (⌘⇧H) when you're ready to practice from memory.", color: Palette.success)
                    }
                } else {
                    flashFeedback("✓ Correct! Keep going.", color: Palette.success)
                }
            } else if engine.options.unlimitedPractice && engine.remaining == 0 {
                flashFeedback("✓ Correct! Goal reached — press Finish when you're done.", color: Palette.success)
            } else {
                let remaining = engine.remaining
                flashFeedback("✓ Correct! \(remaining) remaining.", color: Palette.success)
            }
            if engine.options.sound { playSuccessSound() }
            if engine.options.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            animateSuccessFeedback()
        case .hintedCorrect:
            tv.setText("")
            typingContainer.placeholderLabel.isHidden = false
            flashFeedback("Correct — but that attempt used a hint or reveal, so it doesn't count. Type it from memory.", color: Palette.warning)
        case .incorrect:
            let message = mistakeMessage(typed: typed, target: target, showMistakes: engine.options.showMistakes)
            // Without backspace (strict mode or Allow backspace off), keeping a
            // wrong entry would leave the append-only field unusable.
            if !engine.options.effectiveAllowBackspace {
                tv.setText("")
                typingContainer.placeholderLabel.isHidden = false
            }
            flashFeedback(message, color: Palette.error)
            if engine.options.showMistakes { shakeTypingField() }
            if engine.options.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
        }

        autoSubmitted = auto
        updatePasswordDisplay()
        syncInputPermissions()
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
        focusTypingField()
    }

    // MARK: Restart / finish / forget / completion

    @objc private func restartPracticePressed(_ sender: Any?) {
        guard sessionActive, !activePassword.isEmpty else { return }
        if timedRevealActive { endTimedReveal(restoreHidden: true) }
        revealSerial &+= 1
        revealTimer?.invalidate()
        revealTimer = nil
        timedRevealActive = false
        hintCharacters = nil
        engine.options = settings.training
        engine.updateGoals(currentGoals())
        engine.start()
        completionVisible = false
        autoSubmitted = false
        hideConfirmOverlay()
        passwordCard.isHidden = false
        practiceCard.isHidden = false
        completionCard.isHidden = true
        passwordVisible = visibleGoal > 0
        typingContainer.textView.clearSilently()
        typingContainer.placeholderLabel.isHidden = false
        clearFeedback()
        updatePasswordDisplay()
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
        lastActivity = Date()
        focusTypingField()
    }

    private func statsText(correct: Int, accuracy: Int, mistakes: Int) -> String {
        let reps = "\(correct) correct repetition\(correct == 1 ? "" : "s")"
        let mistakesText = "\(mistakes) mistake\(mistakes == 1 ? "" : "s")"
        return "\(reps)\n\(accuracy)% accuracy\n\(mistakesText)"
    }

    private func handleCompletion() {
        let correct = engine.totalCorrect
        let accuracy = engine.accuracyPercent
        let mistakes = engine.totalMistakes
        autoSubmitted = false
        if engine.options.sound { playSuccessSound() }
        if engine.options.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }

        let shouldAsk = settings.training.askBeforeForgetting || !settings.training.autoForgetOnCompletion
        if shouldAsk {
            // Keep the secret only so "Keep practicing" can resume. The
            // completion screen itself must never contain the password.
            leaveTypingFocus()
            revealSerial &+= 1
            revealTimer?.invalidate()
            revealTimer = nil
            timedRevealActive = false
            hintCharacters = nil
            passwordVisible = false
            typingContainer.textView.clearSilently()
            typingContainer.placeholderLabel.isHidden = false
            clearOwnedClipboard()
            passwordField.attributedStringValue = NSAttributedString(string: "—", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular),
                .foregroundColor: Palette.subtle
            ])
            passwordLengthLabel.stringValue = ""
            completionVisible = true
            passwordCard.isHidden = true
            practiceCard.isHidden = true
            completionCard.isHidden = false
            completionIconLabel.stringValue = "✓"
            completionIconLabel.textColor = Palette.success
            completionTitleLabel.stringValue = "You've got it."
            completionStatsLabel.stringValue = statsText(correct: correct, accuracy: accuracy, mistakes: mistakes)
            completionStatsLabel.isHidden = false
            completionRemovedLabel.isHidden = true
            completionPromptLabel.stringValue = "Are you ready to forget this password?"
            completionPromptLabel.isHidden = false
            generateAnotherButton.isHidden = true
            keepPracticingButton.isHidden = false
            forgetCompletedButton.isHidden = false
            updateRevealButtonsState()
            refreshPracticeUI()
            updateTypedCount()
            return
        }

        // Auto-forget: the password is removed before the completion screen shows.
        scrubSecrets()
        sessionActive = false
        passwordVisible = false
        passwordCopied = false
        timedRevealActive = false
        pendingReplacement = false
        hideConfirmOverlay()
        leaveTypingFocus()
        completionVisible = true
        passwordCard.isHidden = true
        practiceCard.isHidden = true
        completionCard.isHidden = false
        completionIconLabel.stringValue = "✓"
        completionIconLabel.textColor = Palette.success
        completionTitleLabel.stringValue = "You've got it."
        completionStatsLabel.stringValue = statsText(correct: correct, accuracy: accuracy, mistakes: mistakes)
        completionStatsLabel.isHidden = false
        completionRemovedLabel.stringValue = "Password removed from Passdrill."
        completionRemovedLabel.isHidden = false
        completionPromptLabel.isHidden = true
        generateAnotherButton.isHidden = false
        keepPracticingButton.isHidden = true
        forgetCompletedButton.isHidden = true
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
    }

    @objc private func keepPracticingPressed(_ sender: Any?) {
        guard sessionActive, !activePassword.isEmpty else { return }
        engine.options = settings.training
        engine.updateGoals(currentGoals())
        engine.start()
        completionVisible = false
        autoSubmitted = false
        passwordCard.isHidden = false
        practiceCard.isHidden = false
        completionCard.isHidden = true
        passwordVisible = false
        hintCharacters = nil
        typingContainer.textView.clearSilently()
        typingContainer.placeholderLabel.isHidden = false
        clearFeedback()
        updatePasswordDisplay()
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
        lastActivity = Date()
        focusTypingField()
    }

    @objc private func forgetCompletedPressed(_ sender: Any?) {
        guard sessionActive else { return }
        let correct = engine.totalCorrect
        let accuracy = engine.accuracyPercent
        let mistakes = engine.totalMistakes
        scrubSecrets()
        sessionActive = false
        passwordVisible = false
        passwordCopied = false
        timedRevealActive = false
        pendingReplacement = false
        hideConfirmOverlay()
        leaveTypingFocus()
        completionVisible = true
        passwordCard.isHidden = true
        practiceCard.isHidden = true
        completionCard.isHidden = false
        completionIconLabel.stringValue = "✓"
        completionIconLabel.textColor = Palette.success
        completionTitleLabel.stringValue = "You've got it."
        completionStatsLabel.stringValue = statsText(correct: correct, accuracy: accuracy, mistakes: mistakes)
        completionStatsLabel.isHidden = false
        completionRemovedLabel.stringValue = "Password removed from Passdrill."
        completionRemovedLabel.isHidden = false
        completionPromptLabel.isHidden = true
        generateAnotherButton.isHidden = false
        keepPracticingButton.isHidden = true
        forgetCompletedButton.isHidden = true
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
    }

    private func showForgottenCard() {
        completionVisible = true
        passwordCard.isHidden = true
        practiceCard.isHidden = true
        completionCard.isHidden = false
        completionIconLabel.stringValue = "✓"
        completionIconLabel.textColor = Palette.success
        completionTitleLabel.stringValue = "Password forgotten."
        completionStatsLabel.stringValue = ""
        completionStatsLabel.isHidden = true
        completionRemovedLabel.stringValue = "Password removed from Passdrill."
        completionRemovedLabel.isHidden = false
        completionPromptLabel.isHidden = true
        generateAnotherButton.isHidden = false
        keepPracticingButton.isHidden = true
        forgetCompletedButton.isHidden = true
    }

    private func forgetActivePassword() {
        scrubSecrets()
        sessionActive = false
        passwordVisible = false
        passwordCopied = false
        timedRevealActive = false
        pendingReplacement = false
        hideConfirmOverlay()
        leaveTypingFocus()
        showForgottenCard()
        updateRevealButtonsState()
        refreshPracticeUI()
        updateTypedCount()
    }

    @objc private func forgetPressed(_ sender: Any?) {
        guard sessionActive || !activePassword.isEmpty || completionVisible else { return }
        if !completionVisible {
            forgetActivePassword()
        } else if sessionActive {
            // Completion card in "ask" mode: Forget erases the secret and shows the final card.
            forgetCompletedPressed(sender)
        }
    }

    @objc private func finishPressed(_ sender: Any?) {
        guard sessionActive else { return }
        forgetActivePassword()
    }

}

func makeSpacer(height: CGFloat) -> NSView {
    let view = NSView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.heightAnchor.constraint(equalToConstant: height).isActive = true
    return view
}

// MARK: - Automated UI self-test (runs only when PASS_DRILL_UITEST=1)
//
// This drives the real AppDelegate, real controls and real timers
// programmatically. It never prints passwords or typed attempts — only
// PASS/FAIL/NOTE lines and a summary.

final class MockDraggingInfo: NSObject, NSDraggingInfo {
    let pb = NSPasteboard(name: NSPasteboard.Name("passdrill.uitest.drag"))
    override init() {
        super.init()
        pb.clearContents()
        pb.setString("DRAGGED", forType: .string)
    }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggingLocation: NSPoint { NSPoint(x: 30, y: 10) }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pb }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var numberOfValidItemsForDrop: Int = 1
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination: Bool = false
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

extension PassdrillApp {

    fileprivate func uiPump(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    fileprivate func uiSecretString() -> String {
        String(decoding: activePassword, as: UTF8.self)
    }

    fileprivate func uiType(_ text: String) {
        typingContainer.textView.insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }

    fileprivate func uiClearTyping() {
        typingContainer.textView.setText("")
    }

    fileprivate func uiSubmitViaReturn() {
        typingContainer.textView.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }

    /// Clears the input, types `text` and presses Return.
    fileprivate func uiAttempt(_ text: String) {
        uiClearTyping()
        uiType(text)
        uiSubmitViaReturn()
    }

    /// Configures the generator directly through its editable policy and syncs
    /// every control from it, just like a user editing the controls would.
    fileprivate func uiConfigureGenerator(length: Int, lower: Bool, upper: Bool, digits: Bool, symbols: Bool, numbersOnly: Bool = false, easy: Bool = false, avoidRepeated: Bool = false) {
        currentPolicy = PasswordPolicy()
        currentPolicy.length = length
        currentPolicy.lowercase = lower
        currentPolicy.uppercase = upper
        currentPolicy.digits = digits
        currentPolicy.symbols = symbols
        currentPolicy.numbersOnly = numbersOnly
        currentPolicy.easyTyping = easy
        currentPolicy.avoidRepeatedCharacters = avoidRepeated
        policyEdited()
    }

    fileprivate func uiApplyLowercasePolicy(length: Int) {
        uiConfigureGenerator(length: length, lower: true, upper: false, digits: false, symbols: false)
    }

    fileprivate func uiSelectDifficulty(_ preset: TrainingDifficulty) {
        guard let index = TrainingDifficulty.allCases.firstIndex(of: preset) else { return }
        difficultyPicker.selectItem(at: index)
        difficultyChanged(difficultyPicker)
    }

    fileprivate func uiSetOption(_ key: String, _ on: Bool) {
        guard let check = optionChecks[key] else { return }
        check.state = on ? .on : .off
        optionToggled(check)
    }

    fileprivate func uiResetTrainingOptions() {
        settings.training = TrainingOptions()
        engine.options = settings.training
        syncOptionChecks()
        syncInputPermissions()
        updateRevealButtonsState()
        refreshPracticeUI()
    }

    fileprivate func uiCompleteDifficulty(_ preset: TrainingDifficulty, expectVisible: Int, expectMemory: Int) -> Bool {
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        uiSelectDifficulty(preset)
        guard visibleGoal == expectVisible, memoryGoal == expectMemory else { return false }
        performGeneration(focus: false)
        guard sessionActive, activePassword.count == 6 else { return false }
        let pw = uiSecretString()
        let total = expectVisible + expectMemory
        var earned = 0
        for step in 0..<total {
            if !sessionActive { return false }
            if step == expectVisible {
                if passwordVisible { return false }               // auto-hidden after visible reps
                if engine.totalEarned != expectVisible { return false }
            }
            uiAttempt(pw)
            earned += 1
            if step == total - 1 {
                if !completionVisible { return false }
            } else {
                if completionVisible { return false }
                if engine.totalEarned != earned { return false }
                if step + 1 == expectVisible && passwordVisible { return false }
                if step + 1 < expectVisible && !passwordVisible { return false }
            }
        }
        return completionTitleLabel.stringValue == "You've got it."
            && completionStatsLabel.stringValue.contains("\(total) correct repetitions")
            && completionRemovedLabel.stringValue == "Password removed from Passdrill."
            && activePassword.isEmpty
            && !sessionActive
            && passwordCard.isHidden
            && practiceCard.isHidden
            && !completionCard.isHidden
    }

    @objc fileprivate func uiRunSelfTest() {
        var passed = 0
        var failed = 0

        func check(_ name: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                passed += 1
                print("UITEST PASS  \(name)")
            } else {
                failed += 1
                print("UITEST FAIL  \(name)")
            }
        }
        func note(_ text: String) { print("UITEST NOTE  \(text)") }
        func menuItem(_ title: String) -> NSMenuItem? {
            guard let main = NSApp.mainMenu else { return nil }
            return main.items.compactMap({ $0.submenu }).flatMap({ $0.items }).first(where: { $0.title == title })
        }
        func sendMenu(_ title: String) -> Bool {
            guard let item = menuItem(title), let action = item.action else { return false }
            return NSApp.sendAction(action, to: item.target, from: item)
        }

        // Isolate the harness from the user's real preferences, window frame
        // and frame-autosave state. Everything is restored verbatim at exit.
        suppressPreferenceSaves = true
        let defaults = UserDefaults.standard
        let bundleID = Bundle.main.bundleIdentifier ?? "com.sollama123.passdrill"
        let savedPreferenceDomain = defaults.persistentDomain(forName: bundleID)
        let savedSettings = settings
        let savedPolicy = currentPolicy
        let savedWindowFrame = window.frame
        // Disable frame autosave before any harness resize and start from a
        // clean preference domain; the original domain is restored at exit.
        window.setFrameAutosaveName("")
        defaults.removePersistentDomain(forName: bundleID)

        // Preserve the user's pasteboard across the clipboard tests.
        let savedClipboardItems = NSPasteboard.general.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        } ?? []

        // Deterministic baseline: no pre-existing user preference can change a test.
        settings = AppSettings()
        currentPolicy = PasswordPolicy()
        engine = TrainingEngine(goals: currentGoals(), options: settings.training)
        applyGoalsMirror()
        normalWindowFrame = nil
        window.setContentSize(NSSize(width: 1050, height: 790))
        window.center()
        syncOptionChecks()
        syncTrainingControls()
        syncGeneratorControlsFromPolicy()
        syncSettingsControls()
        applyWindowLevel()
        updateKeyboardOnlyMode()
        updateAdvancedVisibility()
        updateTrainingOptionsVisibility()
        updateRevealButtonsState()
        performGeneration(focus: false)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        hidePrivacyCover()
        focusTypingField()

        let tv = typingContainer.textView
        let pb = NSPasteboard.general
        uiPump(0.2)

        // ---------------------------------------------------------------
        // Launch, window, first responder
        // ---------------------------------------------------------------
        check("launch: window and root content exist", window != nil && root != nil && window.contentView === root)
        check("launch: minimum content size is 820×620", window.contentMinSize == NSSize(width: 820, height: 620))
        check("launch: a fresh password is generated (nothing restored)", sessionActive && activePassword.count == currentPolicy.length && activePassword.count >= 6 && activePassword.count <= 64)
        check("launch: password and practice cards are shown, completion hidden", !passwordCard.isHidden && !practiceCard.isHidden && completionCard.isHidden)
        check("launch: generator controls stay editable during practice", presetPicker.isEnabled && generateButton.isEnabled && rerollButton.isEnabled && lengthSlider.isEnabled && lengthField.isEnabled)
        check("launch: typing input is first responder", window.firstResponder === tv)
        check("launch: privacy cover is hidden while active", privacyCover.isHidden)
        note("initial window content size: \(Int(root.frame.width))×\(Int(root.frame.height))")

        // Keep the 60-second inactivity timer from racing the long scripted run.
        let originalAutoHide = settings.autoHideSeconds
        settings.autoHideSeconds = 0

        // ---------------------------------------------------------------
        // Dedicated typing input: keys, paste, drag & drop, context menu
        // ---------------------------------------------------------------
        tv.clearSilently()
        if let ev = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0) {
            tv.keyDown(with: ev)
        }
        check("input: a typed character reaches the typing view", tv.realText == "a")
        tv.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        check("input: backspace removes the last character", tv.realText.isEmpty)
        tv.clearSilently()

        pb.clearContents(); pb.setString("PASTED-TEXT", forType: .string)
        tv.paste(nil)
        check("input: paste(nil) is rejected (no text inserted)", tv.realText.isEmpty)
        tv.pasteAsPlainText(nil)
        check("input: pasteAsPlainText is rejected", tv.realText.isEmpty)
        let acceptsSelection = tv.readSelection(from: pb, type: .string)
        check("input: pasteboard read for drag/drop is rejected", acceptsSelection == false && tv.realText.isEmpty)
        let mockDrag = MockDraggingInfo()
        check("input: drag and drop is rejected", tv.draggingEntered(mockDrag).isEmpty && tv.draggingUpdated(mockDrag).isEmpty && tv.prepareForDragOperation(mockDrag) == false && tv.performDragOperation(mockDrag) == false && tv.realText.isEmpty)
        tv.copy(nil); tv.cut(nil); tv.delete(nil); tv.selectAll(nil)
        check("input: copy, cut, delete and select-all are inert", tv.realText.isEmpty)
        if let rightClick = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) {
            check("input: right-click context menu is disabled", tv.menu(for: rightClick) == nil)
        }
        check("input: keyboard input is not routed through a field editor", tv.isFieldEditor == false && type(of: tv) == TypingTextView.self)

        // ---------------------------------------------------------------
        // Generator: lengths, presets, categories, validation
        // ---------------------------------------------------------------
        var lengthsOK = true
        for length in 6...64 {
            applyLength(length)
            if currentPolicy.length != length || lengthField.stringValue != "\(length)" || Int(lengthSlider.doubleValue.rounded()) != length {
                lengthsOK = false
                note("length controls out of sync at \(length)")
                break
            }
            let expectedPreset = LengthPreset.index(forLength: length)
            if presetPicker.indexOfSelectedItem != expectedPreset { lengthsOK = false; note("preset not synced at \(length)"); break }
            performGeneration(focus: false)
            if activePassword.count != length || !sessionActive { lengthsOK = false; note("generated length mismatch at \(length)"); break }
        }
        check("generator: 6...64 lengths generate exactly that length via synced controls", lengthsOK)

        // Preset selection itself
        presetPicker.selectItem(at: 0) // Very weak — 6
        presetChanged(presetPicker)
        check("generator: preset picker sets length 6", currentPolicy.length == 6 && lengthField.stringValue == "6")
        lengthMinusButton.performClick(nil)
        check("generator: minus button clamps at 6", currentPolicy.length == 6)
        lengthPlusButton.performClick(nil)
        check("generator: plus button steps up to 7", currentPolicy.length == 7)
        applyLength(64)
        lengthPlusButton.performClick(nil)
        check("generator: plus button clamps at 64", currentPolicy.length == 64)
        lengthField.stringValue = "40"
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: lengthField))
        check("generator: numeric length field syncs slider and policy", currentPolicy.length == 40 && Int(lengthSlider.doubleValue.rounded()) == 40)
        lengthField.stringValue = "1"
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: lengthField))
        commitLengthField()
        check("generator: out-of-range length clamps to 6 on commit", currentPolicy.length == 6 && lengthField.stringValue == "6")

        // 1. 6 lowercase
        uiConfigureGenerator(length: 6, lower: true, upper: false, digits: false, symbols: false)
        performGeneration(focus: false)
        check("gen 1: 6 lowercase letters", activePassword.count == 6 && activePassword.allSatisfy { $0 >= 97 && $0 <= 122 })
        // 2. 6 uppercase
        uiConfigureGenerator(length: 6, lower: false, upper: true, digits: false, symbols: false)
        performGeneration(focus: false)
        check("gen 2: 6 uppercase letters", activePassword.count == 6 && activePassword.allSatisfy { $0 >= 65 && $0 <= 90 })
        // 3. 6 numeric PIN
        uiConfigureGenerator(length: 6, lower: true, upper: true, digits: true, symbols: true, numbersOnly: true)
        performGeneration(focus: false)
        check("gen 3: 6-digit numeric PIN", activePassword.count == 6 && activePassword.allSatisfy { $0 >= 48 && $0 <= 57 })
        // 4. 6 symbols
        uiConfigureGenerator(length: 6, lower: false, upper: false, digits: false, symbols: true)
        performGeneration(focus: false)
        check("gen 4: 6 symbols", activePassword.count == 6 && activePassword.allSatisfy { !PasswordPolicy.isAlphanumeric($0) })
        // 5. every category at 6
        uiConfigureGenerator(length: 6, lower: true, upper: true, digits: true, symbols: true)
        var allCategories = true
        for _ in 0..<25 {
            performGeneration(focus: false)
            let hasLower = activePassword.contains { $0 >= 97 && $0 <= 122 }
            let hasUpper = activePassword.contains { $0 >= 65 && $0 <= 90 }
            let hasDigit = activePassword.contains { $0 >= 48 && $0 <= 57 }
            let hasSymbol = activePassword.contains { !PasswordPolicy.isAlphanumeric($0) }
            if !(hasLower && hasUpper && hasDigit && hasSymbol) || activePassword.count != 6 { allCategories = false; break }
        }
        check("gen 5: 6 chars with all four categories includes each category", allCategories && currentPolicy.validationMessage == nil)
        // 8. disabled categories never appear
        uiConfigureGenerator(length: 24, lower: true, upper: false, digits: false, symbols: false)
        var disabledOK = true
        for _ in 0..<10 {
            performGeneration(focus: false)
            if !activePassword.allSatisfy({ $0 >= 97 && $0 <= 122 }) { disabledOK = false; break }
        }
        check("gen 8: disabled categories never appear", disabledOK)

        // 10. excluded characters
        uiConfigureGenerator(length: 24, lower: true, upper: true, digits: true, symbols: true)
        excludedField.stringValue = "$%&/0Oo1lI|"
        excludedCommitted(excludedField)
        check("gen 10a: exclusions are valid and do not break validation", currentPolicy.validationMessage == nil)
        var exclusionsOK = true
        let excludedSet = Set("$%&/0Oo1lI|".utf8)
        for _ in 0..<15 {
            performGeneration(focus: false)
            if activePassword.contains(where: { excludedSet.contains($0) }) || activePassword.count != 24 { exclusionsOK = false; break }
        }
        check("gen 10b: excluded characters never appear", exclusionsOK)
        excludedField.stringValue = ""
        excludedCommitted(excludedField)

        // 11. custom symbols
        uiConfigureGenerator(length: 12, lower: false, upper: false, digits: false, symbols: true)
        symbolPresetPicker.selectItem(at: SymbolPreset.allCases.firstIndex(of: .custom) ?? 5)
        symbolPresetChanged(symbolPresetPicker)
        customSymbolsField.stringValue = "!@#"
        customSymbolsCommitted(customSymbolsField)
        check("gen 11a: custom symbols enable the editable field", !customSymbolsRow.isHidden && customSymbolsField.isEnabled && currentPolicy.symbolPreset == .custom)
        var customOK = true
        for _ in 0..<5 {
            performGeneration(focus: false)
            if !activePassword.allSatisfy({ [33, 64, 35].contains($0) }) || activePassword.count != 12 { customOK = false; break }
        }
        check("gen 11b: custom symbols are used exclusively", customOK)
        let preservedBeforeInvalid = activePassword
        customSymbolsField.stringValue = "abc!$"
        customSymbolsCommitted(customSymbolsField)
        check("gen 11c: letters in custom symbols are rejected, not ignored", currentPolicy.validationMessage != nil && generatorMessageLabel.stringValue.contains("letters or numbers") && !generateButton.isEnabled && !rerollButton.isEnabled)
        performGeneration(focus: false)
        check("gen 11d: invalid custom symbols preserve the active password", activePassword == preservedBeforeInvalid && sessionActive)
        customSymbolsField.stringValue = "   "
        customSymbolsCommitted(customSymbolsField)
        check("gen 11e: whitespace in custom symbols is rejected", currentPolicy.validationMessage != nil && !generateButton.isEnabled)
        customSymbolsField.stringValue = ""
        customSymbolsCommitted(customSymbolsField)
        check("gen 11f: empty custom symbol alphabet is rejected clearly", currentPolicy.validationMessage != nil && generatorMessageLabel.stringValue.contains("empty") && !generateButton.isEnabled)
        customSymbolsField.stringValue = PasswordPolicy().customSymbols
        symbolPresetPicker.selectItem(at: SymbolPreset.allCases.firstIndex(of: .standard) ?? 0)
        symbolPresetChanged(symbolPresetPicker)
        check("gen 11g: returning to Standard clears the custom error", currentPolicy.validationMessage == nil && generateButton.isEnabled)
        // 1.1.2: unrelated generator checkboxes must not reset a chosen symbol preset.
        uiConfigureGenerator(length: 12, lower: true, upper: true, digits: true, symbols: true)
        symbolPresetPicker.selectItem(at: SymbolPreset.allCases.firstIndex(of: .simple) ?? 3)
        symbolPresetChanged(symbolPresetPicker)
        avoidRepeatedCheck.state = .on
        generatorCheckChanged(avoidRepeatedCheck)
        let simpleSurvives = currentPolicy.symbolPreset == .simple && symbolPresetPicker.indexOfSelectedItem == (SymbolPreset.allCases.firstIndex(of: .simple) ?? 3) && currentPolicy.activeSymbolSource == "!@#$"
        avoidRepeatedCheck.state = .off
        generatorCheckChanged(avoidRepeatedCheck)
        customSymbolsCheck.state = .on
        generatorCheckChanged(customSymbolsCheck)
        let checkboxSelectsCustom = currentPolicy.symbolPreset == .custom && customSymbolsCheck.state == .on
        customSymbolsCheck.state = .off
        generatorCheckChanged(customSymbolsCheck)
        let checkboxReturnsStandard = currentPolicy.symbolPreset == .standard && customSymbolsCheck.state == .off
        check("gen 11h: unrelated checkbox changes preserve the selected symbol preset", simpleSurvives)
        check("gen 11i: custom-symbol checkbox selects Custom and returns to Standard when cleared", checkboxSelectsCustom && checkboxReturnsStandard)

        // 12. no-repeat settings
        uiConfigureGenerator(length: 20, lower: true, upper: false, digits: true, symbols: false, avoidRepeated: true)
        var repeatOK = true
        for _ in 0..<8 {
            performGeneration(focus: false)
            if Set(activePassword).count != activePassword.count || activePassword.count != 20 { repeatOK = false; break }
        }
        check("gen 12a: avoid repeated characters yields 20 unique chars", repeatOK && currentPolicy.avoidRepeatedCharacters)
        uiConfigureGenerator(length: 20, lower: false, upper: false, digits: true, symbols: false, numbersOnly: true, avoidRepeated: true)
        let digitsBeforeImpossible = activePassword
        check("gen 12b: 20 unique digits with no repeats is rejected, not attempted", currentPolicy.validationMessage != nil && generatorMessageLabel.stringValue.contains("Not enough unique characters") && !generateButton.isEnabled && !rerollButton.isEnabled)
        performGeneration(focus: false)
        check("gen 12c: impossible config preserves the current password", activePassword == digitsBeforeImpossible && sessionActive)
        // consecutive identical avoidance
        uiConfigureGenerator(length: 40, lower: true, upper: false, digits: false, symbols: false, avoidRepeated: false)
        avoidConsecutiveCheck.state = .on
        generatorCheckChanged(avoidConsecutiveCheck)
        var consecutiveOK = true
        for _ in 0..<6 {
            performGeneration(focus: false)
            for i in 1..<activePassword.count where activePassword[i] == activePassword[i - 1] { consecutiveOK = false; break }
            if activePassword.count != 40 { consecutiveOK = false }
            if !consecutiveOK { break }
        }
        check("gen 12d: avoid consecutive identical characters is honoured", consecutiveOK && currentPolicy.avoidConsecutiveRepeats)

        // all categories off
        uiConfigureGenerator(length: 16, lower: true, upper: true, digits: true, symbols: true)
        lowercaseCheck.state = .off; uppercaseCheck.state = .off; digitsCheck.state = .off; symbolsCheck.state = .off
        generatorCheckChanged(symbolsCheck)
        let beforeAllOff = activePassword
        check("gen 13a: all categories off disables every generation control with the required message", currentPolicy.validationMessage == "Choose at least one character type." && generatorMessageLabel.stringValue == "Choose at least one character type." && !generateButton.isEnabled && !rerollButton.isEnabled && !cardRerollButton.isEnabled && !generateAnotherButton.isEnabled && activePassword == beforeAllOff)
        performGeneration(focus: false)
        check("gen 13b: Generate is a no-op while invalid", activePassword == beforeAllOff && sessionActive)

        // 15/16. edit settings during practice; generate without Forget
        uiConfigureGenerator(length: 16, lower: true, upper: true, digits: true, symbols: true)
        performGeneration(focus: false)
        let activeBeforeEdit = activePassword
        uiConfigureGenerator(length: 28, lower: true, upper: false, digits: true, symbols: false)
        check("gen 15: editing generator settings never changes the active password", activePassword == activeBeforeEdit && sessionActive && presetPicker.isEnabled && generateButton.isEnabled)
        uiSetOption("confirmBeforeReplacing", false)
        let activeBeforeGenerate = activePassword
        generatePressed(nil)
        check("gen 16: Generate replaces the password without pressing Forget", activePassword.count == 28 && activePassword != activeBeforeGenerate && sessionActive && engine.totalAttempts == 0 && passwordVisible)
        uiSetOption("confirmBeforeReplacing", true)
        // fresh values
        performGeneration(focus: false)
        let freshA = activePassword
        performGeneration(focus: false)
        let freshB = activePassword
        check("gen 14: repeated generation produces fresh values", freshA != freshB && freshA.count == freshB.count)

        // ---------------------------------------------------------------
        // Training: difficulties, custom reps, feedback, options
        // ---------------------------------------------------------------
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        uiSelectDifficulty(.quick)
        check("training: Quick preset sets 2 visible / 3 memory / 5 total", visibleGoal == 2 && memoryGoal == 3 && totalGoal == 5 && goalsSummaryLabel.stringValue.contains("2 correct while visible") && goalsSummaryLabel.stringValue.contains("5 total"))
        performGeneration(focus: false)
        check("training: new session starts visible at 0 earned", passwordVisible && engine.totalEarned == 0 && repsLabel.stringValue == "0 / 5" && phaseLabel.stringValue == "TYPE IT AGAIN")
        let pwQuick = uiSecretString()
        uiAttempt(pwQuick)
        check("training 18a: correct visible attempt earns one rep and keeps going", engine.visibleCorrect == 1 && engine.totalEarned == 1 && engine.totalAttempts == 1 && !completionVisible && feedbackLabel.stringValue.contains("Correct"))
        uiAttempt(pwQuick)
        check("training 18b: after the visible goal the password auto-hides", engine.visibleCorrect == 2 && !passwordVisible && !completionVisible && phaseLabel.stringValue == "FROM MEMORY" && repsLabel.stringValue == "2 / 5")
        uiAttempt(pwQuick)
        uiAttempt(pwQuick)
        check("training 18c: memory reps count while hidden", engine.memoryCorrect == 2 && engine.totalEarned == 4 && !completionVisible && progressPercentLabel.stringValue == "80%")
        uiAttempt(pwQuick)
        check("training 18d: Quick completes after 5 correct attempts and removes the password", completionVisible && !sessionActive && activePassword.isEmpty && completionTitleLabel.stringValue == "You've got it." && completionStatsLabel.stringValue.contains("5 correct repetitions") && completionStatsLabel.stringValue.contains("100% accuracy") && completionStatsLabel.stringValue.contains("0 mistakes") && completionRemovedLabel.stringValue == "Password removed from Passdrill." && !completionCard.isHidden && passwordCard.isHidden && practiceCard.isHidden)

        check("training 19: Normal difficulty completes correctly (3/7/10)", uiCompleteDifficulty(.normal, expectVisible: 3, expectMemory: 7))
        check("training 20: Focused difficulty completes correctly (5/10/15)", uiCompleteDifficulty(.focused, expectVisible: 5, expectMemory: 10))
        check("training 21: Intensive difficulty completes correctly (5/20/25)", uiCompleteDifficulty(.intensive, expectVisible: 5, expectMemory: 20))
        check("training 22: Extreme difficulty completes correctly (10/40/50)", uiCompleteDifficulty(.extreme, expectVisible: 10, expectMemory: 40))

        // 23. custom repetitions & clamps
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        uiSelectDifficulty(.custom)
        check("training 23a: Custom difficulty shows repetition steppers", !customGoalsStack.isHidden && goalsSummaryLabel.isHidden)
        changeCustomVisible(-100)
        check("training 23b: visible repetitions clamp at 0", settings.customVisible == 0 && visibleGoal == 0)
        changeCustomMemory(-100)
        check("training 23c: memory repetitions clamp at 1", settings.customMemory == 1 && memoryGoal == 1)
        changeCustomVisible(1); changeCustomVisible(1); changeCustomVisible(1)
        changeCustomMemory(1); changeCustomMemory(1); changeCustomMemory(1); changeCustomMemory(1)
        check("training 23d: custom steppers sync labels and total", customVisibleValueLabel.stringValue == "3" && customMemoryValueLabel.stringValue == "5" && customTotalLabel.stringValue.contains("8") && totalGoal == 8)
        settings.customVisible = 0
        settings.customMemory = 2
        syncTrainingControls()
        performGeneration(focus: false)
        let pwZeroVisible = uiSecretString()
        check("training 23e: zero visible repetitions starts hidden from memory", !passwordVisible && phaseLabel.stringValue == "FROM MEMORY" && currentPolicy.validationMessage == nil)
        uiAttempt(pwZeroVisible)
        check("training 23f: hidden attempts earn memory reps first", engine.memoryCorrect == 1 && engine.visibleCorrect == 0 && engine.totalEarned == 1 && !completionVisible)
        uiAttempt(pwZeroVisible)
        check("training 23g: remaining slots are earned by blind attempts (no unearned reps, no dead end)", completionVisible && engine.totalGoal == 2 && activePassword.isEmpty)

        // 24. incorrect answers do not increase progress + feedback messages
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwWrong = uiSecretString()
        let wrongText = pwWrong == "zzzzzz" ? "yyyyyy" : "zzzzzz"
        uiAttempt(wrongText)
        check("training 24a: incorrect answers do not increase progress", engine.totalEarned == 0 && engine.totalAttempts == 1 && engine.totalCorrect == 0 && engine.totalMistakes == 1 && !completionVisible)
        check("training 24b: mistake feedback names the first incorrect position without revealing the password", feedbackLabel.stringValue.hasPrefix("Incorrect character at position ") && !feedbackLabel.stringValue.contains(pwWrong) && mistakesStatLabel.stringValue == "1" && accuracyStatLabel.stringValue == "0%")
        check("training 24c: non-strict attempts keep the typed text for editing", tv.realText == wrongText)
        uiAttempt("abc")
        check("training 24d: too-short feedback message is exact", feedbackLabel.stringValue == "Your password is 3 characters too short.")
        uiAttempt(pwWrong + "x")
        check("training 24e: too-long feedback message is exact", feedbackLabel.stringValue == "Your password is 1 character too long.")
        uiSetOption("showMistakes", false)
        uiAttempt("abc")
        check("training 24f: hiding mistakes suppresses position/length detail", feedbackLabel.stringValue == "Not quite. Try again.")

        // 25. consecutive reset
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 3
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwSeq = uiSecretString()
        uiAttempt(pwSeq)                 // visible 1
        uiAttempt(pwSeq)                 // memory 1
        check("training 25a: memory progress accumulates before a mistake", engine.visibleCorrect == 1 && engine.memoryCorrect == 1 && engine.totalEarned == 2)
        uiAttempt(wrongText)             // mistake resets memory combo
        check("training 25b: a mistake resets the memory combo when consecutive is required", engine.memoryCorrect == 0 && engine.visibleCorrect == 1 && engine.totalEarned == 1 && engine.totalMistakes >= 1)
        uiAttempt(pwSeq); uiAttempt(pwSeq)
        check("training 25c: memory reps must be earned again after the reset", engine.memoryCorrect == 2 && !completionVisible && engine.totalEarned == 3)
        uiAttempt(pwSeq)
        check("training 25d: completion occurs after 3 consecutive memory reps and counts every correct attempt", completionVisible && completionStatsLabel.stringValue.contains("5 correct repetitions") && activePassword.isEmpty)

        // 26. non-consecutive mode
        uiResetTrainingOptions()
        uiSetOption("resetOnMistake", false)
        check("training 26a: consecutive option can be turned off", settings.training.resetOnMistake == false && engine.options.effectiveResetOnMistake == false)
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwNon = uiSecretString()
        uiAttempt(pwNon)                 // visible 1
        uiAttempt(pwNon)                 // memory 1
        uiAttempt(wrongText)             // mistake keeps earned memory
        check("training 26b: a mistake keeps earned memory progress in non-consecutive mode", engine.memoryCorrect == 1 && engine.visibleCorrect == 1 && engine.totalEarned == 2 && !completionVisible)
        uiAttempt(pwNon)
        check("training 26c: non-consecutive mode completes after the remaining rep", completionVisible && engine.totalGoal == 3 && activePassword.isEmpty)

        // 27. hidden password attempts work (manual hide before visible reps finish)
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 1
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwHidden = uiSecretString()
        check("training 27a: password starts visible", passwordVisible && phaseLabel.stringValue == "TYPE IT AGAIN")
        toggleVisibilityPressed(nil)
        check("training 27b: the Hide button hides the password and display shows bullets", !passwordVisible && revealButton.title == "Reveal" && phaseLabel.stringValue == "FROM MEMORY" && passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "") == String(repeating: "•", count: 6))
        uiAttempt(pwHidden)
        check("training 27c: hidden attempt earns a memory rep but no unearned visible rep", engine.memoryCorrect == 1 && engine.visibleCorrect == 0 && engine.totalEarned == 1 && !completionVisible)
        uiAttempt(pwHidden)
        check("training 27d: a second hidden attempt fills the remaining slot and completes", completionVisible && engine.totalGoal == 2 && activePassword.isEmpty)

        // privacy: inactivity auto-hide hides a visible password
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        settings.autoHideSeconds = 1
        lastActivity = Date().addingTimeInterval(-5)
        inactivityTick()
        check("privacy: inactivity auto-hide removes a visible password after the timeout", sessionActive && !passwordVisible && phaseLabel.stringValue == "FROM MEMORY" && passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "") == String(repeating: "•", count: 6))
        settings.autoHideSeconds = 0

        // 28. hints and reveals never count as blind attempts
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwHint = uiSecretString()
        uiAttempt(pwHint)                           // visible 1, auto-hidden
        uiAttempt(pwHint)                           // memory 1
        check("training 28a: setup for hint test has visible 1 + memory 1", engine.visibleCorrect == 1 && engine.memoryCorrect == 1 && !passwordVisible && engine.totalEarned == 2)
        applyHint(.first)
        let hintDisplay = passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "")
        let expectedHint = String(pwHint.first ?? "•") + String(repeating: "•", count: 5)
        check("training 28b: 'Show first character' reveals only the first character", hintDisplay == expectedHint && !passwordVisible && hintCharacters != nil)
        check("training 28c: showing a hint resets the memory combo when consecutive is required", engine.memoryCorrect == 0 && engine.totalEarned == 1 && engine.consecutiveCorrect == 0)
        uiAttempt(pwHint)
        check("training 28d: a correct attempt right after a hint does not count", engine.totalEarned == 1 && engine.memoryCorrect == 0 && !completionVisible && feedbackLabel.stringValue.contains("doesn't count"))
        check("training 28e: the hint disappears after the attempt", hintCharacters == nil && passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "") == String(repeating: "•", count: 6))
        uiAttempt(pwHint)
        uiAttempt(pwHint)
        check("training 28f: two genuinely blind memory reps then complete", completionVisible && completionStatsLabel.stringValue.contains("5 correct repetitions") && activePassword.isEmpty)

        // reveal button while hidden: next attempt is not blind
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwReveal = uiSecretString()
        uiAttempt(pwReveal)                          // visible 1 → auto hidden
        check("training 28g: hidden after the visible goal", !passwordVisible && engine.visibleCorrect == 1)
        toggleVisibilityPressed(nil)                 // reveal
        check("training 28h: Reveal shows the full password and resets the memory combo", passwordVisible && revealButton.title == "Hide" && engine.memoryCorrect == 0 && engine.hintPending)
        let attemptsBeforeBlocked = engine.totalAttempts
        uiAttempt(pwReveal)                          // typing while revealed in memory phase is not counted
        check("training 28i: typing while the password is revealed in the memory phase earns nothing", engine.totalAttempts == attemptsBeforeBlocked && engine.totalEarned == 1 && !completionVisible && feedbackLabel.stringValue.contains("Hide the password"))
        toggleVisibilityPressed(nil)                 // hide again
        check("training 28j: Hide returns to the memory phase", !passwordVisible && revealButton.title == "Reveal")
        uiAttempt(pwReveal)                          // not blind → hintedCorrect
        check("training 28k: attempt after a persistent reveal does not count", engine.totalEarned == 1 && !completionVisible && feedbackLabel.stringValue.contains("doesn't count"))
        uiAttempt(pwReveal); uiAttempt(pwReveal)
        check("training 28l: practice completes after two blind memory reps", completionVisible && activePassword.isEmpty)

        // group-starts hint and timed reveal
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 8)
        performGeneration(focus: false)
        let pwGroup = uiSecretString()
        toggleVisibilityPressed(nil)                 // hidden
        applyHint(.groupStarts)
        let groupHint = passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "")
        let pChars = Array(pwGroup)
        let expectedGroup = "\(pChars[0])•••\(pChars[4])•••"
        check("training 28m: 'first character of each group' matches the display grouping", groupHint == expectedGroup)
        applyHint(.reveal2)
        check("training 28n: 'Reveal for 2 seconds' shows the complete password temporarily", passwordVisible && timedRevealActive && passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "") == pwGroup)
        uiPump(2.3)
        check("training 28o: the timed reveal hides itself automatically", !passwordVisible && !timedRevealActive && passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "") == String(repeating: "•", count: 8))
        uiAttempt(pwGroup)
        check("training 28p: an attempt after a timed reveal does not count", engine.totalEarned == 0 && !completionVisible && feedbackLabel.stringValue.contains("doesn't count"))

        // 1.1.2: a persistent Reveal during early hidden practice is still assistance.
        uiResetTrainingOptions()
        uiSelectDifficulty(.quick)
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwEarlyReveal = uiSecretString()
        toggleVisibilityPressed(nil)                 // hide immediately, before visible reps
        uiAttempt(pwEarlyReveal)                     // blind memory rep before visible goal
        check("training 28q: early hidden practice can earn a memory rep before the visible goal", engine.memoryCorrect == 1 && engine.visibleCorrect == 0 && !passwordVisible && !completionVisible)
        toggleVisibilityPressed(nil)                 // reveal while visibleCorrect < visibleGoal
        check("training 28r: early Reveal records assistance and resets the memory combo", passwordVisible && engine.hintPending && engine.memoryCorrect == 0)
        toggleVisibilityPressed(nil)                 // hide again
        uiAttempt(pwEarlyReveal)
        check("training 28s: an attempt after an early persistent reveal earns nothing", engine.totalEarned == 0 && engine.memoryCorrect == 0 && engine.visibleCorrect == 0 && !completionVisible && feedbackLabel.stringValue.contains("doesn't count"))

        // 1.1.2: opening the own-password overlay cancels a timed reveal; its timer cannot steal focus.
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 8)
        performGeneration(focus: false)
        toggleVisibilityPressed(nil)
        applyHint(.reveal2)
        check("training 28t: timed reveal is active before opening the own-password overlay", timedRevealActive && passwordVisible)
        useOwnPasswordButton.performClick(nil)
        check("training 28u: opening own-password entry ends the timed reveal and keeps secure-field focus", !timedRevealActive && !passwordVisible && !customEntryOverlay.isHidden && customPasswordField.currentEditor() === window.firstResponder)
        uiPump(2.3)
        check("training 28v: the expired reveal timer never steals focus from own-password entry", !customEntryOverlay.isHidden && customPasswordField.currentEditor() === window.firstResponder && !passwordVisible)
        cancelCustomPasswordEntry(nil)

        // 44. old reveal timers cannot restore forgotten passwords
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 8)
        performGeneration(focus: false)
        toggleVisibilityPressed(nil)
        applyHint(.reveal2)
        check("security 44a: timed reveal is active before forgetting", timedRevealActive && passwordVisible)
        forgetPressed(nil)
        check("security 44b: Forgetting during a reveal removes everything immediately", activePassword.isEmpty && !sessionActive && passwordField.attributedStringValue.string == "—" && completionVisible && tv.realText.isEmpty)
        uiPump(2.4)
        check("security 44c: the old reveal timer cannot restore the forgotten password", activePassword.isEmpty && !sessionActive && !passwordVisible && !timedRevealActive && passwordField.attributedStringValue.string == "—" && completionTitleLabel.stringValue == "Password forgotten." && !completionCard.isHidden)

        // 29. paste/drag blocked while a real session is active; backspace/strict
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwPaste = uiSecretString()
        pb.clearContents(); pb.setString(pwPaste, forType: .string)
        uiClearTyping(); uiType("ab")
        tv.paste(nil)
        check("training 29a: pasting the correct password into the typing field is blocked", tv.realText == "ab" && engine.totalAttempts == 0)
        tv.pasteAsPlainText(nil)
        check("training 29b: plain-text paste is blocked too", tv.realText == "ab" && engine.totalAttempts == 0)
        check("training 29c: drop operations are rejected mid-session", tv.draggingEntered(mockDrag).isEmpty && tv.performDragOperation(mockDrag) == false && tv.realText == "ab")
        uiClearTyping()
        uiSetOption("allowBackspace", false)
        uiType("abc")
        tv.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        check("training 29d: backspace is blocked when Allow backspace is off", tv.realText == "abc")
        uiSetOption("allowBackspace", true)
        tv.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        check("training 29e: backspace works again when allowed", tv.realText == "ab")
        uiSetOption("strictMode", true)
        check("training 29f: strict mode forces backspace off and disables hints", engine.options.effectiveAllowBackspace == false && tv.allowBackspace == false && optionChecks["allowBackspace"]?.isEnabled == false && optionChecks["resetOnMistake"]?.isEnabled == false && hintButton.isEnabled == false)
        toggleVisibilityPressed(nil)                 // hide while strict
        check("training 29g: strict mode disables Reveal while hidden", !passwordVisible && revealButton.isEnabled == false)
        pb.clearContents(); pb.setString(pwPaste, forType: .string)
        tv.paste(nil)
        tv.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        check("training 29h: strict mode still blocks paste and backspace", tv.realText == "ab")
        uiClearTyping(); uiType("abc"); uiSubmitViaReturn()
        check("training 29i: strict mode clears the input after a mistake", tv.realText.isEmpty && engine.totalEarned == 0 && engine.totalMistakes == 1)
        uiSetOption("strictMode", false)
        check("training 29j: leaving strict mode restores the option checkboxes", optionChecks["allowBackspace"]?.isEnabled == true && optionChecks["resetOnMistake"]?.isEnabled == true && tv.allowBackspace == true)

        // 1.1.2: wrong attempts clear when backspace is off (not only in strict mode).
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwNoBackspace = uiSecretString()
        let wrongNoBackspace = pwNoBackspace == "zzzzzz" ? "yyyyyy" : "zzzzzz"
        uiSetOption("allowBackspace", false)
        uiAttempt(wrongNoBackspace)
        check("training 29k: a wrong attempt clears when Allow backspace is off even outside strict mode", tv.realText.isEmpty && engine.totalMistakes == 1 && !settings.training.strictMode && !engine.options.effectiveAllowBackspace)
        uiAttempt(pwNoBackspace)
        check("training 29l: a fresh attempt is possible immediately after that cleared mistake", engine.visibleCorrect == 1 && engine.totalEarned == 1 && !completionVisible && tv.realText.isEmpty)
        uiSetOption("allowBackspace", true)

        // 30. auto-submit without double-submitting
        uiResetTrainingOptions()
        uiSetOption("autoSubmit", true)
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwAuto = uiSecretString()
        uiClearTyping()
        for character in pwAuto {
            tv.insertText(String(character), replacementRange: NSRange(location: 0, length: 0))
        }
        check("training 30a: auto-submit checks the attempt when the last character is typed", engine.totalAttempts == 1 && engine.totalCorrect == 1 && engine.visibleCorrect == 1 && !completionVisible && tv.realText.isEmpty)
        uiSubmitViaReturn()                          // Return immediately afterwards must not double-submit
        check("training 30b: Return right after auto-submit does not submit twice", engine.totalAttempts == 1 && engine.totalCorrect == 1 && engine.visibleCorrect == 1)
        for character in pwAuto {
            tv.insertText(String(character), replacementRange: NSRange(location: 0, length: 0))
        }
        check("training 30c: auto-submit continues to work for memory attempts", engine.totalAttempts == 2 && engine.memoryCorrect == 1 && !passwordVisible)
        uiSubmitViaReturn()
        check("training 30d: empty Return after a cleared correct attempt does nothing", engine.totalAttempts == 2)
        for character in pwAuto {
            tv.insertText(String(character), replacementRange: NSRange(location: 0, length: 0))
        }
        check("training 30e: final auto-submitted memory attempt completes practice", completionVisible && !sessionActive && activePassword.isEmpty && completionTitleLabel.stringValue == "You've got it." && completionStatsLabel.stringValue.contains("3 correct repetitions") && completionStatsLabel.stringValue.contains("100% accuracy"))
        // Auto-submit with a wrong entry triggers exactly one attempt
        uiResetTrainingOptions()
        uiSetOption("autoSubmit", true)
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwAuto2 = uiSecretString()
        let wrongSix = pwAuto2 == "zzzzzz" ? "yyyyyy" : "zzzzzz"
        for character in wrongSix {
            tv.insertText(String(character), replacementRange: NSRange(location: 0, length: 0))
        }
        check("training 30f: wrong auto-submitted entry counts as a single mistake", engine.totalAttempts == 1 && engine.totalMistakes == 1 && engine.totalEarned == 0 && !completionVisible)
        // 1.1.2: Return and overlength editing cannot multiply a wrong auto-submit.
        uiSubmitViaReturn()
        check("training 30g: Return immediately after a wrong auto-submit does not count twice", engine.totalAttempts == 1 && engine.totalMistakes == 1 && tv.realText == wrongSix)
        tv.insertText("X", replacementRange: NSRange(location: 0, length: 0))
        tv.insertText("Y", replacementRange: NSRange(location: 0, length: 0))
        check("training 30h: typing past the target after a wrong auto-submit does not auto-submit again", engine.totalAttempts == 1 && engine.totalMistakes == 1 && tv.realText == wrongSix + "XY")
        tv.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        tv.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        check("training 30i: deleting after a wrong auto-submit does not auto-submit again", engine.totalAttempts == 1 && engine.totalMistakes == 1 && tv.realText == wrongSix)
        for _ in 0..<6 { tv.doCommand(by: #selector(NSResponder.deleteBackward(_:))) }
        check("training 30j: clearing the wrong entry does not itself submit", engine.totalAttempts == 1 && tv.realText.isEmpty)
        for character in pwAuto2 {
            tv.insertText(String(character), replacementRange: NSRange(location: 0, length: 0))
        }
        check("training 30k: a corrected entry auto-submits exactly once", engine.totalAttempts == 2 && engine.totalCorrect == 1 && engine.totalMistakes == 1 && engine.visibleCorrect == 1 && tv.realText.isEmpty && !completionVisible)

        // typing visibility option
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        check("training: masked typed input and option defaults", tv.isMasked && optionChecks["maskTyped"]?.state == .on && optionChecks["showTyped"]?.state == .off)
        uiClearTyping(); uiType("abc")
        check("training: typed characters are masked as bullets by default", tv.string == "•••")
        uiSetOption("showTyped", true)
        check("training: Show typed characters unmasks input and unchecks Mask", !tv.isMasked && tv.string == "abc" && settings.training.maskTyped == false && optionChecks["maskTyped"]?.state == .off && optionChecks["showTyped"]?.state == .on)
        uiSetOption("maskTyped", true)
        check("training: Mask typed password masks again and unchecks Show typed", tv.isMasked && tv.string == "•••" && optionChecks["showTyped"]?.state == .off)
        uiClearTyping()
        check("training: typed character counter starts at zero", charCountLabel.stringValue == "0 / 6 characters")
        uiType("ab")
        check("training: typed character counter reflects input length", charCountLabel.stringValue == "2 / 6 characters")
        uiClearTyping()
        // 1.1.2: non-ASCII practice input is rejected explicitly instead of producing contradictory byte counts.
        uiType("abcdeé")
        check("training: non-ASCII practice input is rejected with an ASCII-only message", tv.realText == "abcde" && charCountLabel.stringValue == "5 / 6 characters" && feedbackLabel.stringValue == "Use printable ASCII characters only in the typing field.")
        uiClearTyping()
        uiAttempt("abc")
        check("training: wrong-length attempt reports the exact shortfall", feedbackLabel.stringValue == "Your password is 3 characters too short.")
        uiAttempt("abcdefg")
        check("training: wrong-length attempt reports the exact excess", feedbackLabel.stringValue == "Your password is 1 character too long.")
        check("training: wrong-length attempts never earn progress", engine.visibleCorrect == 0 && engine.totalEarned == 0 && engine.totalMistakes == 2)
        uiAttempt(uiSecretString())
        check("training: a correct attempt after mistakes earns the first visible rep", engine.visibleCorrect == 1 && engine.totalEarned == 1 && engine.totalMistakes == 2)

        // 31. restart practice preserves the password
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwRestart = uiSecretString()
        uiAttempt(pwRestart)
        check("training 31a: practice has progress before restart", engine.totalEarned == 1 && !passwordVisible && engine.totalAttempts == 1)
        restartPracticePressed(nil)
        check("training 31b: restart preserves the password and resets counters", activePassword == Array(pwRestart.utf8) && sessionActive && engine.totalEarned == 0 && engine.totalAttempts == 0 && engine.totalMistakes == 0 && passwordVisible && phaseLabel.stringValue == "TYPE IT AGAIN" && tv.realText.isEmpty && !completionVisible && completionCard.isHidden)

        // 32. unlimited practice
        uiResetTrainingOptions()
        uiSetOption("unlimitedPractice", true)
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 1
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwUnlimited = uiSecretString()
        check("training 32a: Finish button appears in unlimited practice", finishButton.isHidden == false)
        uiAttempt(pwUnlimited)
        uiAttempt(pwUnlimited)
        check("training 32b: unlimited practice does not auto-complete at the goal", !completionVisible && sessionActive && engine.remaining == 0 && engine.totalEarned == 2 && !activePassword.isEmpty && progressPercentLabel.stringValue == "100%")
        uiAttempt(pwUnlimited)
        check("training 32c: unlimited practice keeps accepting correct reps past the goal", !completionVisible && sessionActive && engine.totalCorrect == 3 && engine.remaining == 0)
        finishPressed(nil)
        check("training 32d: Finish erases the password and progress and shows the forgotten card", !sessionActive && activePassword.isEmpty && completionVisible && completionTitleLabel.stringValue == "Password forgotten." && completionRemovedLabel.stringValue.contains("Password removed") && tv.realText.isEmpty && passwordField.attributedStringValue.string == "—")

        // 33. completion stats
        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 2
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwStats = uiSecretString()
        uiAttempt("zz")                       // mistake 1
        uiAttempt(pwStats)                    // visible 1
        uiAttempt(pwStats)                    // memory 1
        uiAttempt(pwStats)                    // memory 2 → complete
        check("training 33: completion shows aggregate stats and no password", completionVisible && completionStatsLabel.stringValue.contains("3 correct repetitions") && completionStatsLabel.stringValue.contains("75% accuracy") && completionStatsLabel.stringValue.contains("1 mistake") && !completionStatsLabel.stringValue.contains(pwStats) && !completionRemovedLabel.stringValue.contains(pwStats) && activePassword.isEmpty && passwordField.attributedStringValue.string == "—" && tv.realText.isEmpty)

        // 1.1.2: goal changes credit earned reps correctly and reconcile completion.
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 6)
        uiSelectDifficulty(.focused)
        performGeneration(focus: false)
        let pwGoalChange = uiSecretString()
        for _ in 0..<5 { uiAttempt(pwGoalChange) }     // 5 visible reps, no memory reps
        check("training 36a: setup has five visible reps and no memory reps", engine.visibleCorrect == 5 && engine.memoryCorrect == 0 && !passwordVisible && !completionVisible)
        uiSelectDifficulty(.quick)                     // now 2 visible + 3 memory
        check("training 36b: lowering goals credits at most earned totals and reports the true remainder", engine.totalEarned == 2 && engine.remaining == 3 && engine.progressPercent == 40 && repsLabel.stringValue == "2 / 5" && remainingStatLabel.stringValue == "3" && progressPercentLabel.stringValue == "40%" && !completionVisible)

        uiResetTrainingOptions()
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 3
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwGoalDone = uiSecretString()
        uiAttempt(pwGoalDone)                          // visible 1
        uiAttempt(pwGoalDone)                          // memory 1
        uiAttempt(pwGoalDone)                          // memory 2
        check("training 36c: one visible and two memory reps are earned before lowering the goal", !completionVisible && engine.visibleCorrect == 1 && engine.memoryCorrect == 2)
        changeCustomMemory(-1)                         // memory goal 3 → 2 (already earned)
        check("training 36d: lowering a goal to already-earned reps completes immediately", completionVisible && !sessionActive && activePassword.isEmpty && completionTitleLabel.stringValue == "You've got it." && completionStatsLabel.stringValue.contains("3 correct repetitions") && completionRemovedLabel.stringValue == "Password removed from Passdrill.")

        uiResetTrainingOptions()
        uiSetOption("unlimitedPractice", true)
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 1
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwOffUnlimited = uiSecretString()
        uiAttempt(pwOffUnlimited)                      // visible 1
        uiAttempt(pwOffUnlimited)                      // memory 1; goal reached
        check("training 36e: unlimited practice remains active with zero remaining", !completionVisible && sessionActive && engine.remaining == 0 && engine.totalEarned == 2)
        uiSetOption("unlimitedPractice", false)
        check("training 36f: leaving unlimited practice after reaching the goal completes and forgets", completionVisible && !sessionActive && activePassword.isEmpty && completionTitleLabel.stringValue == "You've got it." && completionRemovedLabel.stringValue == "Password removed from Passdrill.")

        // ---------------------------------------------------------------
        // Clipboard
        // ---------------------------------------------------------------
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 16)
        performGeneration(focus: false)
        let pwClip = uiSecretString()
        copyPressed(nil)
        check("clipboard 34a: copy puts the password on the pasteboard", pb.string(forType: .string) == pwClip && copyButton.title == "✓ Copied" && passwordCopied && clipboardChangeCount == pb.changeCount)
        check("clipboard 34b: live countdown is shown", clipboardLabel.stringValue.hasPrefix("Clipboard clears in ") && clipboardLabel.stringValue.hasSuffix("s."))
        uiPump(0.3)
        check("clipboard 34c: countdown updates live", clipboardLabel.stringValue.hasPrefix("Clipboard clears in "))
        copyPressed(nil)
        pb.clearContents(); pb.setString("UNRELATED-CONTENT", forType: .string)
        updateClipboardTick()
        check("clipboard 36a: unrelated clipboard content is preserved and noted", pb.string(forType: .string) == "UNRELATED-CONTENT" && clipboardChangeCount == nil && clipboardLabel.stringValue.contains("left untouched"))
        copyPressed(nil)
        clipboardDeadline = Date().addingTimeInterval(-0.01)
        updateClipboardTick()
        check("clipboard 35a: owned clipboard content clears at expiry", pb.string(forType: .string) == nil && clipboardLabel.stringValue == "Clipboard cleared." && clipboardChangeCount == nil && !passwordCopied)
        copyPressed(nil)
        pb.clearContents(); pb.setString("OTHER-APP-DATA", forType: .string)
        clipboardDeadline = Date().addingTimeInterval(-0.01)
        updateClipboardTick()
        check("clipboard 35b: expiry never clears clipboard content replaced by another app", pb.string(forType: .string) == "OTHER-APP-DATA" && clipboardChangeCount == nil)
        copyPressed(nil)
        clearClipboardPressed(nil)
        check("clipboard 35c: Clear clipboard now clears only Passdrill's copy", pb.string(forType: .string) == nil && clipboardChangeCount == nil && clipboardLabel.stringValue == "Clipboard cleared.")
        copyPressed(nil)
        uiPump(1.8)
        check("clipboard 34d: Copy button reverts from ✓ Copied", copyButton.title == "Copy password")
        copyPressed(nil)
        forgetPressed(nil)
        check("clipboard 35d: Forgetting clears Passdrill's clipboard copy", pb.string(forType: .string) == nil && clipboardChangeCount == nil)
        let probeBoard = NSPasteboard(name: NSPasteboard.Name("passdrill.uitest.hostonly"))
        probeBoard.clearContents()
        probeBoard.prepareForNewContents(with: [.currentHostOnly])
        probeBoard.setString("x", forType: .string)
        check("clipboard 34e: host-only pasteboard preparation is available", probeBoard.string(forType: .string) == "x")
        probeBoard.clearContents()
        probeBoard.releaseGlobally()

        // 1.1.2: changing expiry uses the original copy time, not "now".
        performGeneration(focus: false)
        let timeout20 = AppSettings.clipboardOptions.firstIndex(of: 20) ?? 1
        let timeout10 = AppSettings.clipboardOptions.firstIndex(of: 10) ?? 0
        let timeout30 = AppSettings.clipboardOptions.firstIndex(of: 30) ?? 2
        clipboardTimeoutPicker.selectItem(at: timeout20)
        clipboardTimeoutChanged(clipboardTimeoutPicker)
        copyPressed(nil)
        clipboardCopiedAt = Date().addingTimeInterval(-15)
        clipboardTimeoutPicker.selectItem(at: timeout10)
        clipboardTimeoutChanged(clipboardTimeoutPicker)
        check("clipboard 34f: shortening expiry below the copy's elapsed age clears it immediately", pb.string(forType: .string) == nil && clipboardChangeCount == nil && clipboardLabel.stringValue == "Clipboard cleared." && !passwordCopied)
        copyPressed(nil)
        clipboardCopiedAt = Date().addingTimeInterval(-15)
        clipboardTimeoutPicker.selectItem(at: timeout30)
        clipboardTimeoutChanged(clipboardTimeoutPicker)
        let remainingAfterExtend = clipboardDeadline?.timeIntervalSinceNow ?? 0
        check("clipboard 34g: extending expiry preserves the copy's elapsed age", remainingAfterExtend > 13 && remainingAfterExtend <= 15.5 && clipboardLabel.stringValue.hasPrefix("Clipboard clears in "))
        clearClipboardPressed(nil)
        clipboardTimeoutPicker.selectItem(at: timeout20)
        clipboardTimeoutChanged(clipboardTimeoutPicker)
        forgetPressed(nil)

        // ---------------------------------------------------------------
        // Replacement flow
        // ---------------------------------------------------------------
        uiResetTrainingOptions()
        uiApplyLowercasePolicy(length: 24)
        performGeneration(focus: false)
        let pwOld = uiSecretString()
        uiSetOption("confirmBeforeReplacing", true)
        uiAttempt("zzzzzz")
        copyPressed(nil)
        let attemptsBeforeReplace = engine.totalAttempts
        generatePressed(nil)
        check("replace 45a: confirmation appears for a practiced or copied password", confirmOverlay.isHidden == false && pendingReplacement && sessionActive && activePassword.count == 24)
        cancelReplacePressed(nil)
        check("replace 45b: Cancel keeps the current password intact", confirmOverlay.isHidden && !pendingReplacement && activePassword == Array(pwOld.utf8) && engine.totalAttempts == attemptsBeforeReplace && sessionActive)
        generatePressed(nil)
        check("replace 45c: confirmation appears again", !confirmOverlay.isHidden && pendingReplacement)
        replacePressed(nil)
        let pwNew = uiSecretString()
        check("replace 45d: Replace installs a fresh password and resets practice", confirmOverlay.isHidden && !pendingReplacement && sessionActive && engine.totalAttempts == 0 && engine.totalEarned == 0 && engine.totalMistakes == 0 && passwordVisible && pwNew != pwOld && activePassword.count == 24 && phaseLabel.stringValue == "TYPE IT AGAIN" && tv.realText.isEmpty)
        check("replace 45e: replacing clears Passdrill's old clipboard copy", pb.string(forType: .string) == nil && clipboardChangeCount == nil && !passwordCopied)
        uiSetOption("confirmBeforeReplacing", false)
        uiAttempt("zzzzzz")
        generatePressed(nil)
        check("replace 45f: with confirmation off, replacement happens immediately", confirmOverlay.isHidden && engine.totalAttempts == 0 && engine.totalMistakes == 0 && sessionActive && activePassword.count == 24)
        uiSetOption("confirmBeforeReplacing", true)

        // ---------------------------------------------------------------
        // Ask-before-forgetting and Keep practicing
        // ---------------------------------------------------------------
        uiResetTrainingOptions()
        uiSetOption("askBeforeForgetting", true)
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 1
        syncTrainingControls()
        uiApplyLowercasePolicy(length: 6)
        performGeneration(focus: false)
        let pwAsk = uiSecretString()
        uiAttempt(pwAsk)
        uiAttempt(pwAsk)
        check("completion ask a: question is shown instead of removing immediately", completionVisible && sessionActive && !activePassword.isEmpty && !completionCard.isHidden && !completionPromptLabel.isHidden && completionPromptLabel.stringValue == "Are you ready to forget this password?" && !keepPracticingButton.isHidden && !forgetCompletedButton.isHidden && generateAnotherButton.isHidden && completionRemovedLabel.isHidden && passwordCard.isHidden && practiceCard.isHidden)
        check("completion ask b: the question screen never contains the password", passwordField.attributedStringValue.string == "—" && !completionStatsLabel.stringValue.contains(pwAsk) && !completionPromptLabel.stringValue.contains(pwAsk) && completionStatsLabel.stringValue.contains("2 correct repetitions"))
        keepPracticingPressed(nil)
        check("completion ask c: Keep practicing resumes with the same password hidden", sessionActive && activePassword == Array(pwAsk.utf8) && !passwordVisible && !completionVisible && completionCard.isHidden && !passwordCard.isHidden && !practiceCard.isHidden && engine.totalEarned == 0 && passwordField.attributedStringValue.string.replacingOccurrences(of: " ", with: "") == String(repeating: "•", count: 6))
        uiAttempt(pwAsk)
        uiAttempt(pwAsk)
        check("completion ask d: completing again asks again", completionVisible && !completionPromptLabel.isHidden && sessionActive)
        forgetCompletedPressed(nil)
        check("completion ask e: Forget password removes the secret and shows the final card", !sessionActive && activePassword.isEmpty && completionVisible && completionTitleLabel.stringValue == "You've got it." && completionRemovedLabel.isHidden == false && completionRemovedLabel.stringValue == "Password removed from Passdrill." && completionPromptLabel.isHidden && generateAnotherButton.isHidden == false && keepPracticingButton.isHidden && forgetCompletedButton.isHidden && completionStatsLabel.stringValue.contains("2 correct repetitions") && passwordField.attributedStringValue.string == "—" && tv.realText.isEmpty)
        uiSetOption("askBeforeForgetting", false)

        // ---------------------------------------------------------------
        // Use your own password to practice
        // ---------------------------------------------------------------
        uiResetTrainingOptions()
        uiSetOption("confirmBeforeReplacing", true)
        uiSelectDifficulty(.custom)
        settings.customVisible = 1
        settings.customMemory = 1
        syncTrainingControls()
        check("custom: own-password button is present, labelled and the entry overlay starts hidden", !useOwnPasswordButton.isHidden && useOwnPasswordButton.title == "Use my own password…" && useOwnPasswordButton.accessibilityLabel() == "Use my own password" && customEntryOverlay.isHidden && customPasswordMessageLabel.stringValue.isEmpty)
        useOwnPasswordButton.performClick(nil)
        check("custom 1: own-password button opens a cleared secure entry overlay", !customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && customPasswordMessageLabel.stringValue.isEmpty && customPasswordField.currentEditor() === window.firstResponder)
        customPasswordSubmitted(nil)
        check("custom 2: empty submission is rejected with a clear message", !customEntryOverlay.isHidden && customPasswordMessageLabel.stringValue == "Enter the password you want to practice." && !sessionActive && activePassword.isEmpty)
        customPasswordField.stringValue = "   "
        customPasswordSubmitted(nil)
        check("custom 2b: whitespace-only input is rejected too", customPasswordMessageLabel.stringValue == "Enter the password you want to practice." && !sessionActive && !customEntryOverlay.isHidden)
        customPasswordField.stringValue = "pässwörd"
        customPasswordSubmitted(nil)
        check("custom 2c: non-ASCII input is rejected with a clear message", customPasswordMessageLabel.stringValue == "Use printable ASCII characters only (letters, numbers, symbols and spaces)." && !sessionActive && !customEntryOverlay.isHidden)
        customPasswordField.stringValue = String(repeating: "a", count: 129)
        customPasswordSubmitted(nil)
        check("custom 2d: over-long input is rejected with a clear message", customPasswordMessageLabel.stringValue == "Use 128 characters or fewer." && !sessionActive && !customEntryOverlay.isHidden)
        let pwOwn = "My Own Pass 42!"
        customPasswordField.stringValue = pwOwn
        customPasswordSubmitted(nil)
        check("custom 3: own password starts practice immediately with no generator involved", customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && customPasswordMessageLabel.stringValue.isEmpty && sessionActive && !completionVisible && activePassword == Array(pwOwn.utf8) && activePolicy == nil && passwordVisible && engine.visibleGoal == 1 && engine.memoryGoal == 1 && engine.totalEarned == 0 && passwordField.attributedStringValue.string == pwOwn && passwordLengthLabel.stringValue == "15 characters" && phaseLabel.stringValue == "TYPE IT AGAIN" && window.firstResponder === tv && tv.realText.isEmpty)
        check("custom 4: own password is not copied to the clipboard", pb.string(forType: .string) == nil && !passwordCopied)
        uiAttempt(pwOwn)
        check("custom 5a: visible repetition works for an own password including spaces", engine.visibleCorrect == 1 && engine.memoryCorrect == 0 && !passwordVisible && !completionVisible && passwordField.attributedStringValue.string == String(repeating: "•", count: pwOwn.count) && feedbackLabel.stringValue.contains("now type it from memory"))
        uiAttempt(pwOwn)
        check("custom 5b: own password completes like a generated one and is forgotten", completionVisible && !sessionActive && activePassword.isEmpty && completionTitleLabel.stringValue == "You've got it." && completionStatsLabel.stringValue.contains("2 correct repetitions") && completionStatsLabel.stringValue.contains("100% accuracy") && completionRemovedLabel.stringValue == "Password removed from Passdrill." && passwordField.attributedStringValue.string == "—" && tv.realText.isEmpty)

        // Replacing a practiced password with an own password asks first
        let pwOwnA = "Own Password A1!"
        useOwnPasswordButton.performClick(nil)
        customPasswordField.stringValue = pwOwnA
        customPasswordSubmitted(nil)
        uiAttempt("wrong-entry")
        check("custom 6a: first own password is active after a wrong attempt", sessionActive && activePassword == Array(pwOwnA.utf8) && engine.totalAttempts == 1 && engine.totalMistakes == 1 && engine.totalEarned == 0)
        let pwOwnB = "Own Password B2?"
        useOwnPasswordButton.performClick(nil)
        customPasswordField.stringValue = pwOwnB
        customPasswordSubmitted(nil)
        check("custom 6b: replacing a practiced password with an own one asks for confirmation", !confirmOverlay.isHidden && pendingReplacement && pendingReplacementIsCustom && !customEntryOverlay.isHidden && activePassword == Array(pwOwnA.utf8) && customPasswordField.stringValue == pwOwnB && engine.totalAttempts == 1)
        check("custom 6c: confirmation overlay is layered above the own-password overlay", root.subviews.last === confirmOverlay)
        cancelReplacePressed(nil)
        check("custom 6d: cancelling keeps the current password and returns to the entry field", confirmOverlay.isHidden && !pendingReplacement && !pendingReplacementIsCustom && !customEntryOverlay.isHidden && activePassword == Array(pwOwnA.utf8) && customPasswordField.stringValue == pwOwnB && customPasswordField.currentEditor() === window.firstResponder)
        customPasswordSubmitted(nil)
        check("custom 6e: submitting again asks again", !confirmOverlay.isHidden && pendingReplacement && pendingReplacementIsCustom && activePassword == Array(pwOwnA.utf8))
        replacePressed(nil)
        check("custom 6f: confirming replaces the old password with the own password and clears both inputs", confirmOverlay.isHidden && customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && sessionActive && activePassword == Array(pwOwnB.utf8) && activePolicy == nil && engine.totalAttempts == 0 && engine.totalEarned == 0 && engine.totalMistakes == 0 && phaseLabel.stringValue == "TYPE IT AGAIN" && passwordVisible && passwordField.attributedStringValue.string == pwOwnB && tv.realText.isEmpty && window.firstResponder === tv)

        // An own password that has not been practiced or copied is replaced immediately
        let pwOwnC = "Third Own Password 3#"
        useOwnPasswordButton.performClick(nil)
        customPasswordField.stringValue = pwOwnC
        customPasswordSubmitted(nil)
        check("custom 7: unpracticed own password is replaced without a confirmation prompt", confirmOverlay.isHidden && customEntryOverlay.isHidden && sessionActive && activePassword == Array(pwOwnC.utf8) && activePolicy == nil && engine.totalAttempts == 0 && passwordField.attributedStringValue.string == pwOwnC && passwordLengthLabel.stringValue == "21 characters" && window.firstResponder === tv)

        // Escape cancels the entry without touching the active password
        useOwnPasswordButton.performClick(nil)
        customPasswordField.stringValue = "Discard me 9!"
        handleEscape()
        check("custom 8: Escape closes the entry, clears the typed text and keeps the active password", customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && customPasswordMessageLabel.stringValue.isEmpty && activePassword == Array(pwOwnC.utf8) && sessionActive && confirmOverlay.isHidden && window.firstResponder === tv)
        check("custom 8b: a cancelled entry never changes the password or progress", passwordField.attributedStringValue.string == pwOwnC && engine.totalAttempts == 0 && engine.totalEarned == 0)

        // Generating again after an own password uses the generator as before
        uiApplyLowercasePolicy(length: 8)
        requestGeneration()
        let pwAfterOwn = uiSecretString()
        check("custom 9: generating again after an own password produces a generated password", confirmOverlay.isHidden && sessionActive && activePassword != Array(pwOwnC.utf8) && activePassword.count == 8 && pwAfterOwn.allSatisfy { $0.isLowercase } && activePolicy != nil && passwordField.attributedStringValue.string == pwAfterOwn && passwordLengthLabel.stringValue == "8 characters" && customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty)

        // Privacy cover stays above the entry overlay when the app resigns active
        useOwnPasswordButton.performClick(nil)
        customPasswordField.stringValue = "Hidden while away 5%"
        applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification, object: NSApp))
        check("custom 10a: privacy cover is layered above the own-password overlay", !privacyCover.isHidden && root.subviews.last === privacyCover && !customEntryOverlay.isHidden && customPasswordField.stringValue == "Hidden while away 5%")
        applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification, object: NSApp))
        check("custom 10b: dismissing the cover returns to the entry overlay", privacyCover.isHidden && !customEntryOverlay.isHidden && customPasswordField.stringValue == "Hidden while away 5%")
        cancelCustomPasswordEntry(nil)
        check("custom 10c: Cancel clears the entry, hides it and restores typing focus", customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && customPasswordMessageLabel.stringValue.isEmpty && window.firstResponder === tv && sessionActive && activePassword == Array(pwAfterOwn.utf8))

        // Return/Esc are handled while editing the own-password field
        useOwnPasswordButton.performClick(nil)
        customPasswordField.stringValue = "Delegate Cancel 1!"
        let escHandled = control(customPasswordField, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:)))
        check("custom 12a: Escape in the secure field cancels and clears the entry", escHandled && customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && activePassword == Array(pwAfterOwn.utf8) && window.firstResponder === tv)
        useOwnPasswordButton.performClick(nil)
        let pwDelegated = "Delegate Entry 123!"
        customPasswordField.stringValue = pwDelegated
        let returnHandled = control(customPasswordField, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        check("custom 12b: Return in the secure field submits and starts practice", returnHandled && customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && sessionActive && activePassword == Array(pwDelegated.utf8) && passwordField.attributedStringValue.string == pwDelegated && window.firstResponder === tv)

        // ---------------------------------------------------------------
        // Display options, long password wrapping, window resizing
        // ---------------------------------------------------------------
        uiResetTrainingOptions()
        uiSetOption("confirmBeforeReplacing", false)
        uiConfigureGenerator(length: 64, lower: true, upper: true, digits: true, symbols: true)
        settings.largePasswordText = false
        settings.grouping = 0
        settings.colorCode = false
        syncSettingsControls()
        performGeneration(focus: false)
        let pw64 = uiSecretString()
        check("display: 64-char password generated with mixed categories", pw64.count == 64)
        window.setContentSize(NSSize(width: 820, height: 620))
        uiPump(0.4)
        root.layoutSubtreeIfNeeded()
        uiPump(0.1)
        check("interface 46a: window resizes down to the 820×620 minimum", root.frame.width >= 819.5 && root.frame.height >= 619.5 && root.frame.width <= 821.5)
        let displayContinuous = passwordField.attributedStringValue.string
        check("interface 48a: 64-character continuous password is shown in full", displayContinuous == pw64 && displayContinuous.count == 64 && passwordLengthLabel.stringValue == "64 characters")
        let font64 = NSFont.monospacedSystemFont(ofSize: 26, weight: .medium)
        let lineHeight64 = ceil(font64.ascender - font64.descender + 8 + 6)
        note("64-char password field at min width: \(Int(passwordField.frame.width))×\(Int(passwordField.frame.height)), line height \(Int(lineHeight64))")
        check("interface 48b: 64-character password wraps instead of truncating at minimum width", passwordField.frame.height >= lineHeight64 * 1.8 && passwordField.frame.width > 300)
        settings.grouping = 4
        updatePasswordDisplay()
        let grouped = passwordField.attributedStringValue.string
        let groupParts = grouped.components(separatedBy: " ")
        check("display: grouping by four adds visual spaces only", grouped.replacingOccurrences(of: " ", with: "") == pw64 && grouped.count == 64 + 15 && activePassword.count == 64 && groupParts.count == 16 && groupParts.allSatisfy { $0.count == 4 })
        settings.colorCode = true
        updatePasswordDisplay()
        let firstColor = passwordField.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        check("display: color coding uses category colors", firstColor == displayColor(for: activePassword[0]))
        settings.colorCode = false
        updatePasswordDisplay()
        let plainColor = passwordField.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        check("display: turning color coding off restores the plain text color", plainColor == Palette.text)
        // grouping 3, 6, continuous via the display menu action
        let group3Item = NSMenuItem(title: "Group password into sets of three", action: nil, keyEquivalent: "")
        group3Item.representedObject = "grouping:3"
        displayOptionChosen(group3Item)
        check("display: menu action sets grouping of three", settings.grouping == 3 && passwordField.attributedStringValue.string.components(separatedBy: " ").first?.count == 3)
        let group6Item = NSMenuItem(title: "Group password into sets of six", action: nil, keyEquivalent: "")
        group6Item.representedObject = "grouping:6"
        displayOptionChosen(group6Item)
        check("display: menu action sets grouping of six", settings.grouping == 6 && passwordField.attributedStringValue.string.components(separatedBy: " ").first?.count == 6)
        let continuousItem = NSMenuItem(title: "Show continuous password", action: nil, keyEquivalent: "")
        continuousItem.representedObject = "grouping:0"
        displayOptionChosen(continuousItem)
        check("display: menu action switches to continuous", settings.grouping == 0 && passwordField.attributedStringValue.string == pw64)
        let colorItem = NSMenuItem(title: "Color-code character categories", action: nil, keyEquivalent: "")
        colorItem.representedObject = "colorCode"
        displayOptionChosen(colorItem)
        check("display: menu action toggles color coding", settings.colorCode == true)
        settings.colorCode = false
        updatePasswordDisplay()

        // window resizing up + small size clamping
        window.setContentSize(NSSize(width: 600, height: 400))
        uiPump(0.3)
        check("interface 46b: window never shrinks below the minimum size", root.frame.width >= 819.5 && root.frame.height >= 619.5)
        window.setContentSize(NSSize(width: 1050, height: 790))
        uiPump(0.3)
        root.layoutSubtreeIfNeeded()
        check("interface 46c: window resizes back up to 1050×790", abs(root.frame.width - 1050) < 2 && abs(root.frame.height - 790) < 2)
        check("interface 47: key controls are accessible and labelled", (generateButton.accessibilityLabel() ?? generateButton.title).isEmpty == false && (typingContainer.textView.accessibilityLabel() ?? "").contains("Typing") && (passwordField.accessibilityLabel() ?? "").lowercased().contains("password") && (useOwnPasswordButton.accessibilityLabel() ?? "") == "Use my own password" && customPasswordField.accessibilityLabel() == "Password to practice" && presetPicker.accessibilityLabel() != nil && lengthSlider.accessibilityLabel() != nil && lengthField.accessibilityLabel() != nil && checkButton.isEnabled && checkButton.title == "Check")

        // ---------------------------------------------------------------
        // Shortcuts / menus
        // ---------------------------------------------------------------
        let expectedShortcuts: [(String, String, NSEvent.ModifierFlags)] = [
            ("Generate New Password", "n", [.command]),
            ("Reroll Password", "r", [.command]),
            ("Copy Password", "c", [.command, .shift]),
            ("Toggle Password Visibility", "h", [.command, .shift]),
            ("Restart Practice", "r", [.command, .shift]),
            ("Forget Password Now", "l", [.command]),
            ("Settings…", ",", [.command]),
            ("Reset Generator Settings", "0", [.command]),
            ("Hide Passdrill", "h", [.command]),
            ("Quit Passdrill", "q", [.command])
        ]
        var shortcutsOK = true
        for (title, key, modifiers) in expectedShortcuts {
            guard let item = menuItem(title) else { shortcutsOK = false; note("menu item missing: \(title)"); continue }
            if item.keyEquivalent != key || item.keyEquivalentModifierMask != modifiers {
                shortcutsOK = false
                note("shortcut mismatch: \(title)")
            }
        }
        check("interface 49a: requested menu shortcuts are registered (⌘N ⌘R ⌘⇧C ⌘⇧H ⌘L ⌘, ⌘0 ⌘⇧R ⌘H ⌘Q)", shortcutsOK)
        let editTitles = ["Cut", "Copy", "Paste", "Select All"]
        let editItems = (menuItem("Cut")?.menu?.items ?? []).map { $0.title }
        check("interface 49b: standard Edit menu exists for regular text fields", editTitles.allSatisfy { editItems.contains($0) })

        // ⌘0 reset generator settings through the actual menu action
        uiConfigureGenerator(length: 30, lower: true, upper: true, digits: true, symbols: true)
        check("interface 49c: menu action exists for reset generator settings", sendMenu("Reset Generator Settings"))
        check("interface 49d: ⌘0 restores generator defaults", currentPolicy.length == 16 && currentPolicy.lowercase && currentPolicy.uppercase && currentPolicy.digits && currentPolicy.symbols && currentPolicy.excludeAmbiguous && !currentPolicy.easyTyping && !currentPolicy.numbersOnly && currentPolicy.excludedCharacters.isEmpty && lengthField.stringValue == "16" && Int(lengthSlider.doubleValue.rounded()) == 16)

        // ⌘N generate, ⌘R reroll, ⌘⇧H visibility, ⌘⇧R restart, ⌘⇧C copy (confirmation off for this block)
        uiSetOption("confirmBeforeReplacing", false)
        performGeneration(focus: false)
        let pA = activePassword
        check("interface 49e: ⌘R rerolls via menu action", sendMenu("Reroll Password") && activePassword.count == 16 && activePassword != pA && sessionActive && engine.totalAttempts == 0)
        let pB = activePassword
        check("interface 49f: ⌘N generates via menu action", sendMenu("Generate New Password") && activePassword.count == 16 && activePassword != pB && sessionActive && engine.totalAttempts == 0)
        let visibleBeforeToggle = passwordVisible
        check("interface 49g: ⌘⇧H toggles visibility via menu action", sendMenu("Toggle Password Visibility") && passwordVisible != visibleBeforeToggle)
        if !passwordVisible { _ = sendMenu("Toggle Password Visibility") }
        check("interface 49h: ⌘⇧C copies via menu action", sendMenu("Copy Password") && pb.string(forType: .string) == uiSecretString() && copyButton.title == "✓ Copied")
        uiAttempt(uiSecretString())
        check("interface 49i: practice has progress before ⌘⇧R", engine.totalEarned == 1 && engine.totalAttempts == 1)
        check("interface 49j: ⌘⇧R restarts practice via menu action", sendMenu("Restart Practice") && engine.totalEarned == 0 && engine.totalAttempts == 0 && sessionActive && activePassword.count == 16)
        check("interface 49k: ⌘L forgets immediately via menu action", sendMenu("Forget Password Now") && activePassword.isEmpty && !sessionActive && completionVisible && completionTitleLabel.stringValue == "Password forgotten.")
        uiSetOption("confirmBeforeReplacing", true)

        // ⌘, opens the Settings window
        check("interface 49l: ⌘, menu action opens Settings", sendMenu("Settings…") && settingsWindow != nil)
        uiPump(0.2)

        // ---------------------------------------------------------------
        // Settings window options
        // ---------------------------------------------------------------
        performGeneration(focus: false)
        if let c = settingsControls["alwaysOnTop"] as? NSButton { c.state = .on; settingsCheckToggled(c) }
        check("settings: Always on top raises the window level", window.level == .floating && settings.alwaysOnTop)
        if let c = settingsControls["alwaysOnTop"] as? NSButton { c.state = .off; settingsCheckToggled(c) }
        check("settings: Always on top can be switched off", window.level == .normal && !settings.alwaysOnTop)
        if let c = settingsControls["keyboardOnly"] as? NSButton { c.state = .on; settingsCheckToggled(c) }
        check("settings: keyboard-only mode hides Copy, Reveal and Hint buttons", copyButton.isHidden && revealButton.isHidden && hintButton.isHidden && settings.keyboardOnly)
        if let c = settingsControls["keyboardOnly"] as? NSButton { c.state = .off; settingsCheckToggled(c) }
        check("settings: keyboard-only mode can be switched off", !copyButton.isHidden && !revealButton.isHidden && !hintButton.isHidden)
        if let c = settingsControls["largePasswordText"] as? NSButton { c.state = .on; settingsCheckToggled(c) }
        check("settings: larger password text preference applies", settings.largePasswordText == true)
        if let c = settingsControls["largePasswordText"] as? NSButton { c.state = .off; settingsCheckToggled(c) }
        let frameBeforeCompact = window.frame
        if let c = settingsControls["compactMode"] as? NSButton { c.state = .on; settingsCheckToggled(c) }
        uiPump(1.1)
        check("settings: compact mode shrinks the window", window.frame.width < frameBeforeCompact.width - 50 && window.frame.width >= 820)
        if let c = settingsControls["compactMode"] as? NSButton { c.state = .off; settingsCheckToggled(c) }
        uiPump(1.1)
        check("settings: leaving compact mode restores the window frame", abs(window.frame.width - frameBeforeCompact.width) < 6 && abs(window.frame.height - frameBeforeCompact.height) < 6)

        // ---------------------------------------------------------------
        // Reset training settings
        // ---------------------------------------------------------------
        uiSetOption("autoSubmit", true)
        uiSetOption("strictMode", true)
        uiSelectDifficulty(.extreme)
        resetTrainingSettings(nil)
        check("settings: Reset training settings restores defaults", settings.difficulty == .focused && visibleGoal == 5 && memoryGoal == 10 && settings.training == TrainingOptions() && optionChecks["strictMode"]?.state == .off && optionChecks["autoSubmit"]?.state == .off && optionChecks["allowBackspace"]?.isEnabled == true && settings.customVisible == 5 && settings.customMemory == 10)

        // ---------------------------------------------------------------
        // Window close / relaunch / UserDefaults / privacy cover
        // ---------------------------------------------------------------
        performGeneration(focus: false)
        copyPressed(nil)
        showOwnPasswordEntry(nil)
        customPasswordField.stringValue = "Leftover own secret 7!"
        windowWillClose(Notification(name: NSWindow.willCloseNotification, object: window))
        check("security 37/38: closing removes the active password, labels, input and clipboard copy", activePassword.isEmpty && !sessionActive && pb.string(forType: .string) == nil && clipboardChangeCount == nil && tv.realText.isEmpty && passwordField.attributedStringValue.string == "—" && completionCard.isHidden)
        check("custom 11: closing the window also closes and clears an in-progress own-password entry", customEntryOverlay.isHidden && customPasswordField.stringValue.isEmpty && customPasswordMessageLabel.stringValue.isEmpty && confirmOverlay.isHidden)
        let harnessEndPasteboardChangeCount = pb.changeCount

        // Relaunch audit: prefs hold only non-sensitive values
        uiApplyLowercasePolicy(length: 16)
        performGeneration(focus: false)
        let auditSecret = uiSecretString()
        let prefix = "passdrill.pref."
        var unexpectedPref = false
        var secretFound = false
        let allowedStrings = Set(TrainingDifficulty.allCases.map { $0.rawValue }).union(HintStyle.allCases.map { $0.rawValue })
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
            if let text = value as? String {
                if text == auditSecret { secretFound = true }
                if !allowedStrings.contains(text) { unexpectedPref = true; note("unexpected string preference: \(key)") }
            } else if value is NSNumber {
                // numeric/bool preferences are allowed
            } else {
                unexpectedPref = true
                note("unexpected preference type at \(key)")
            }
        }
        check("security 39/40: relaunch state holds no password; UserDefaults contains only non-sensitive preference types", !secretFound && !unexpectedPref && auditSecret.count == 16)
        let ownTexts = [pwOwn, pwOwnA, pwOwnB, pwOwnC, "Leftover own secret 7!", "Hidden while away 5%", "Delegate Cancel 1!", "Delegate Entry 123!"]
        let defaultsDump = String(describing: defaults.dictionaryRepresentation())
        check("security 39/40: own passwords never appear in UserDefaults", ownTexts.allSatisfy { !defaultsDump.contains($0) })
        let reloaded = AppSettings.load()
        check("security 39: reloading preferences never restores a password", !String(describing: reloaded).contains(auditSecret) && !String(describing: reloaded).contains(pwOwnC) && reloaded.length >= 6 && reloaded.length <= 64)
        let allowedPrefKeys: Set<String> = ["length", "lowercase", "uppercase", "digits", "symbols", "excludeAmbiguous", "excludeSimilarSymbols", "avoidRepeatedCharacters", "avoidConsecutiveRepeats", "easyTyping", "numbersOnly", "symbolPreset", "difficulty", "customVisible", "customMemory", "resetOnMistake", "allowBackspace", "autoSubmit", "hideAfterVisible", "maskTyped", "showMistakes", "sound", "haptics", "autoForgetOnCompletion", "strictMode", "unlimitedPractice", "askBeforeForgetting", "confirmBeforeReplacing", "keyboardOnly", "hintStyle", "grouping", "colorCode", "largePasswordText", "clipboardTimeout", "autoHideSeconds", "alwaysOnTop", "compactMode"]
        let prefKeys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
        var unknownKeys: [String] = []
        for key in prefKeys where !allowedPrefKeys.contains(key) { unknownKeys.append(key) }
        for key in unknownKeys { note("unexpected preference key: \(key)") }
        check("security 40: preference keys are an explicit non-sensitive allowlist", prefKeys.count >= 30 && unknownKeys.isEmpty)

        // Privacy cover
        applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification, object: NSApp))
        check("privacy: cover appears when the app resigns active", privacyCover.isHidden == false)
        applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification, object: NSApp))
        check("privacy: cover hides when the app becomes active again", privacyCover.isHidden == true)

        // ---------------------------------------------------------------
        // Cleanup: restore pasteboard only if no other app changed it, and
        // restore the exact original preference domain and window frame.
        // ---------------------------------------------------------------
        clipboardTimer?.invalidate(); clipboardTimer = nil
        clipboardChangeCount = nil; clipboardDeadline = nil; clipboardCopiedAt = nil
        if pb.changeCount == harnessEndPasteboardChangeCount {
            pb.clearContents()
            if !savedClipboardItems.isEmpty { _ = pb.writeObjects(savedClipboardItems) }
        }
        settingsWindow?.close()
        settings = savedSettings
        currentPolicy = savedPolicy
        window.setFrame(savedWindowFrame, display: false)
        if let saved = savedPreferenceDomain {
            defaults.setPersistentDomain(saved, forName: bundleID)
        } else {
            defaults.removePersistentDomain(forName: bundleID)
        }
        _ = (originalAutoHide, auditSecret, pwOld, pwNew, pwClip, pw64, pwStats, pwAsk, pwHint, pwReveal, pwGroup, pwHidden, pwNon, pwSeq, pwRestart, pwUnlimited, pwAuto, pwAuto2, pwZeroVisible, pwQuick, pwPaste)

        print("UITEST SUMMARY passed=\(passed) failed=\(failed)")
        NSApp.terminate(nil)
    }
}


#if !PASS_DRILL_NO_AUTORUN
let passdrillApplication = NSApplication.shared
let passdrillDelegate = PassdrillApp()
passdrillApplication.delegate = passdrillDelegate
passdrillApplication.setActivationPolicy(.regular)
passdrillApplication.run()
#endif
