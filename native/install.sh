#!/bin/bash
set -euo pipefail

APP_NAME="Passdrill"
APP_DIR="$HOME/Applications/Passdrill.app"
WORK="$(mktemp -d)"

trap 'rm -rf "$WORK"' EXIT

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Apple Command Line Tools are required."
  echo "Run: xcode-select --install"
  exit 1
fi

mkdir -p "$HOME/Applications"
mkdir -p "$WORK/Passdrill.app/Contents/MacOS"
mkdir -p "$WORK/Passdrill.app/Contents/Resources"

cat > "$WORK/Passdrill.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
 "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>Passdrill</string>

  <key>CFBundleDisplayName</key>
  <string>Passdrill</string>

  <key>CFBundleExecutable</key>
  <string>Passdrill</string>

  <key>CFBundleIdentifier</key>
  <string>com.sollama123.passdrill</string>

  <key>CFBundlePackageType</key>
  <string>APPL</string>

  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>

  <key>CFBundleVersion</key>
  <string>1</string>

  <key>LSMinimumSystemVersion</key>
  <string>12.0</string>

  <key>NSHighResolutionCapable</key>
  <true/>

  <key>LSApplicationCategoryType</key>
  <string>public.app-category.productivity</string>

  <key>NSPrincipalClass</key>
  <string>NSApplication</string>

  <key>NSHumanReadableCopyright</key>
  <string>Passdrill</string>
</dict>
</plist>
PLIST

cat > "$WORK/main.swift" <<'SWIFT'
import Cocoa
import Security

// MARK: - Colors

extension NSColor {
    static func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(r) / 255,
            green: CGFloat(g) / 255,
            blue: CGFloat(b) / 255,
            alpha: 1
        )
    }
}

enum Colors {
    static let background = NSColor.rgb(17, 17, 21)
    static let card = NSColor.rgb(28, 28, 35)
    static let border = NSColor.rgb(49, 49, 61)
    static let text = NSColor.rgb(241, 240, 247)
    static let muted = NSColor.rgb(158, 157, 174)
    static let accent = NSColor.rgb(184, 165, 255)
    static let success = NSColor.rgb(130, 224, 172)
    static let error = NSColor.rgb(255, 139, 147)
}

// MARK: - Password generation

struct PasswordPolicy {
    let title: String
    let length: Int
    let uppercase: Bool
    let digits: Bool
    let symbols: Bool

    static let options = [
        PasswordPolicy(
            title: "Not very strong · 10 characters",
            length: 10,
            uppercase: false,
            digits: true,
            symbols: false
        ),
        PasswordPolicy(
            title: "Good · 14 characters",
            length: 14,
            uppercase: true,
            digits: true,
            symbols: false
        ),
        PasswordPolicy(
            title: "Very good · 18 characters",
            length: 18,
            uppercase: true,
            digits: true,
            symbols: true
        ),
        PasswordPolicy(
            title: "Super strong · 24 characters",
            length: 24,
            uppercase: true,
            digits: true,
            symbols: true
        ),
        PasswordPolicy(
            title: "Maximum · 32 characters",
            length: 32,
            uppercase: true,
            digits: true,
            symbols: true
        )
    ]

    var characterGroups: [[UInt8]] {
        var groups: [[UInt8]] = [
            Array("abcdefghijkmnpqrstuvwxyz".utf8)
        ]

        if uppercase {
            groups.append(
                Array("ABCDEFGHJKLMNPQRSTUVWXYZ".utf8)
            )
        }

        if digits {
            groups.append(Array("23456789".utf8))
        }

        if symbols {
            groups.append(
                Array("!@#$%&*+-=?_~".utf8)
            )
        }

        return groups
    }

    var entropy: Int {
        let groups = characterGroups
        let total = groups.reduce(0) { $0 + $1.count }

        var possibilities = 0.0

        for mask in 0..<(1 << groups.count) {
            var excluded = 0
            var count = 0

            for i in 0..<groups.count {
                if (mask & (1 << i)) != 0 {
                    excluded += groups[i].count
                    count += 1
                }
            }

            let term = pow(
                Double(total - excluded),
                Double(length)
            )

            possibilities += count % 2 == 0 ? term : -term
        }

        return Int(log2(possibilities).rounded(.down))
    }
}

enum RandomFailure: Error {
    case unavailable
}

enum PasswordGenerator {
    static func randomIndex(_ upper: Int) throws -> Int {
        let limit = (256 / upper) * upper

        while true {
            var byte: UInt8 = 0

            let status = SecRandomCopyBytes(
                kSecRandomDefault,
                1,
                &byte
            )

            guard status == errSecSuccess else {
                throw RandomFailure.unavailable
            }

            if Int(byte) < limit {
                return Int(byte) % upper
            }
        }
    }

    static func generate(
        _ policy: PasswordPolicy
    ) throws -> [UInt8] {
        let groups = policy.characterGroups
        let alphabet = groups.flatMap { $0 }

        while true {
            var result = [UInt8]()
            result.reserveCapacity(policy.length)

            for _ in 0..<policy.length {
                let index = try randomIndex(alphabet.count)
                result.append(alphabet[index])
            }

            let valid = groups.allSatisfy { group in
                result.contains { group.contains($0) }
            }

            if valid {
                return result
            }

            for i in result.indices {
                result[i] = 0
            }
        }
    }
}

// MARK: - Main application

final class PassdrillApp:
    NSObject,
    NSApplicationDelegate,
    NSTextFieldDelegate,
    NSWindowDelegate {

    private var window: NSWindow!
    private var root: NSView!

    private var password = [UInt8]()

    private var visibleCorrect = 0
    private var memoryCorrect = 0

    private var passwordVisible = true
    private var sessionActive = false

    private var clipboardChangeCount: Int?
    private var clipboardTimer: Timer?

    private var previousTypedLength = 0
    private var pastedDuringAttempt = false

    private var strengthPicker: NSPopUpButton!

    private var generateButton: NSButton!
    private var copyButton: NSButton!
    private var revealButton: NSButton!
    private var forgetButton: NSButton!
    private var submitButton: NSButton!

    private var passwordLabel: NSTextField!
    private var strengthLabel: NSTextField!
    private var instructionLabel: NSTextField!
    private var feedbackLabel: NSTextField!
    private var progressLabel: NSTextField!
    private var clipboardLabel: NSTextField!
    private var phaseLabel: NSTextField!

    private var typingField: NSSecureTextField!

    private var progressDots: [NSView] = []
    private var privacyCover: NSView!

    private let visibleGoal = 2
    private let memoryGoal = 3

    private let width: CGFloat = 760
    private let height: CGFloat = 650

    // MARK: - Startup

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {
        NSApp.appearance = NSAppearance(named: .darkAqua)

        createMenu()
        createWindow()
        createInterface()

        resetInterface()

        window.center()
        window.makeKeyAndOrderFront(nil)

        NSApp.activate(ignoringOtherApps: true)
    }

    private func createMenu() {
        let menu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()

        appMenu.addItem(
            withTitle: "About Passdrill",
            action: #selector(
                NSApplication.orderFrontStandardAboutPanel(_:)
            ),
            keyEquivalent: ""
        )

        appMenu.addItem(.separator())

        let forget = NSMenuItem(
            title: "Forget Password Now",
            action: #selector(forgetNow),
            keyEquivalent: "l"
        )

        forget.target = self
        appMenu.addItem(forget)

        appMenu.addItem(.separator())

        appMenu.addItem(
            withTitle: "Quit Passdrill",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        appItem.submenu = appMenu
        menu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")

        editMenu.addItem(
            withTitle: "Select All",
            action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a"
        )

        editItem.submenu = editMenu
        menu.addItem(editItem)

        NSApp.mainMenu = menu
    }

    private func createWindow() {
        window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: width,
                height: height
            ),
            styleMask: [
                .titled,
                .closable,
                .miniaturizable
            ],
            backing: .buffered,
            defer: false
        )

        window.title = "Passdrill"
        window.backgroundColor = Colors.background
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self

        root = NSView(
            frame: NSRect(
                x: 0,
                y: 0,
                width: width,
                height: height
            )
        )

        root.wantsLayer = true
        root.layer?.backgroundColor =
            Colors.background.cgColor

        window.contentView = root
    }

    // MARK: - Interface helpers

    private func frame(
        _ x: CGFloat,
        _ top: CGFloat,
        _ w: CGFloat,
        _ h: CGFloat
    ) -> NSRect {
        NSRect(
            x: x,
            y: height - top - h,
            width: w,
            height: h
        )
    }

    @discardableResult
    private func label(
        _ text: String,
        _ x: CGFloat,
        _ top: CGFloat,
        _ w: CGFloat,
        _ h: CGFloat,
        size: CGFloat = 14,
        weight: NSFont.Weight = .regular,
        color: NSColor = Colors.text,
        centered: Bool = false,
        mono: Bool = false
    ) -> NSTextField {
        let field = NSTextField(labelWithString: text)

        field.frame = frame(x, top, w, h)

        field.font = mono
            ? NSFont.monospacedSystemFont(
                ofSize: size,
                weight: weight
            )
            : NSFont.systemFont(
                ofSize: size,
                weight: weight
            )

        field.textColor = color
        field.alignment = centered ? .center : .left
        field.lineBreakMode = .byTruncatingTail

        field.isSelectable = false
        field.isEditable = false

        root.addSubview(field)

        return field
    }

    @discardableResult
    private func button(
        _ title: String,
        _ x: CGFloat,
        _ top: CGFloat,
        _ w: CGFloat,
        _ h: CGFloat,
        action: Selector,
        primary: Bool = false
    ) -> NSButton {
        let result = NSButton(
            title: title,
            target: self,
            action: action
        )

        result.frame = frame(x, top, w, h)
        result.bezelStyle = .rounded
        result.controlSize = .large
        result.font = .systemFont(
            ofSize: 14,
            weight: .medium
        )

        if primary {
            result.bezelColor = Colors.accent
        }

        root.addSubview(result)

        return result
    }

    @discardableResult
    private func card(
        _ x: CGFloat,
        _ top: CGFloat,
        _ w: CGFloat,
        _ h: CGFloat
    ) -> NSView {
        let view = NSView(
            frame: frame(x, top, w, h)
        )

        view.wantsLayer = true

        view.layer?.backgroundColor = Colors.card.cgColor
        view.layer?.cornerRadius = 18
        view.layer?.borderWidth = 1
        view.layer?.borderColor = Colors.border.cgColor

        root.addSubview(view)

        return view
    }

    // MARK: - Interface creation

    private func createInterface() {
        label(
            "Passdrill",
            40, 28, 350, 43,
            size: 32,
            weight: .bold
        )

        label(
            "Generate it. Type it. Remember it.",
            42, 74, 450, 24,
            size: 15,
            color: Colors.muted
        )

        label(
            "●  OFFLINE",
            557, 42, 161, 25,
            size: 13,
            weight: .semibold,
            color: Colors.success,
            centered: true
        )

        card(40, 113, 680, 202)

        label(
            "PASSWORD STRENGTH",
            60, 132, 300, 19,
            size: 11,
            weight: .semibold,
            color: Colors.muted
        )

        strengthPicker = NSPopUpButton(
            frame: frame(58, 157, 315, 36),
            pullsDown: false
        )

        strengthPicker.controlSize = .large

        for option in PasswordPolicy.options {
            strengthPicker.addItem(
                withTitle: option.title
            )
        }

        strengthPicker.selectItem(at: 2)
        strengthPicker.target = self
        strengthPicker.action = #selector(strengthChanged)

        root.addSubview(strengthPicker)

        generateButton = button(
            "Generate password",
            489, 154, 213, 40,
            action: #selector(generatePressed),
            primary: true
        )

        strengthLabel = label(
            "",
            61, 197, 630, 20,
            size: 12,
            color: Colors.muted
        )

        passwordLabel = label(
            "Your password will appear here",
            55, 223, 650, 34,
            size: 22,
            weight: .medium,
            color: Colors.accent,
            centered: true,
            mono: true
        )

        copyButton = button(
            "Copy password",
            57, 264, 160, 36,
            action: #selector(copyPassword)
        )

        revealButton = button(
            "Hide",
            220, 264, 105, 36,
            action: #selector(toggleReveal)
        )

        clipboardLabel = label(
            "",
            343, 272, 350, 22,
            size: 12,
            color: Colors.muted
        )

        card(40, 330, 680, 235)

        phaseLabel = label(
            "TYPING PRACTICE",
            60, 349, 400, 20,
            size: 11,
            weight: .semibold,
            color: Colors.muted
        )

        progressLabel = label(
            "0 / 5",
            560, 347, 130, 23,
            size: 14,
            weight: .semibold,
            color: Colors.accent,
            centered: true
        )

        instructionLabel = label(
            "",
            60, 377, 640, 29,
            size: 18,
            weight: .medium
        )

        typingField = NSSecureTextField(
            frame: frame(60, 417, 493, 46)
        )

        typingField.font = NSFont.monospacedSystemFont(
            ofSize: 21,
            weight: .medium
        )

        typingField.placeholderString = "Type your password…"
        typingField.alignment = .center
        typingField.focusRingType = .exterior
        typingField.delegate = self
        typingField.target = self
        typingField.action = #selector(submitAttempt)

        root.addSubview(typingField)

        submitButton = button(
            "Check ↵",
            561, 418, 142, 43,
            action: #selector(submitAttempt),
            primary: true
        )

        feedbackLabel = label(
            "",
            61, 477, 636, 24,
            size: 14,
            color: Colors.muted
        )

        for index in 0..<5 {
            let dot = NSView(
                frame: frame(
                    61 + CGFloat(index) * 126,
                    519,
                    112,
                    7
                )
            )

            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3.5
            dot.layer?.backgroundColor =
                Colors.border.cgColor

            root.addSubview(dot)

            progressDots.append(dot)
        }

        label(
            "2 correct with help  ·  3 from memory  ·  Then automatically forgotten",
            61, 536, 637, 20,
            size: 12,
            color: Colors.muted
        )

        forgetButton = button(
            "Forget now",
            40, 581, 145, 38,
            action: #selector(forgetNow)
        )

        forgetButton.contentTintColor = Colors.error

        label(
            "No accounts. No saved passwords. No internet access.",
            199, 588, 510, 23,
            size: 13,
            color: Colors.muted,
            centered: true
        )

        createPrivacyCover()
    }

    private func createPrivacyCover() {
        privacyCover = NSView(frame: root.bounds)

        privacyCover.wantsLayer = true
        privacyCover.layer?.backgroundColor =
            Colors.background.cgColor

        let title = NSTextField(
            labelWithString: "Passdrill"
        )

        title.frame = NSRect(
            x: 80,
            y: 326,
            width: 600,
            height: 48
        )

        title.alignment = .center
        title.font = .systemFont(
            ofSize: 32,
            weight: .bold
        )

        title.textColor = Colors.text

        let caption = NSTextField(
            labelWithString: "Password hidden while you're away."
        )

        caption.frame = NSRect(
            x: 80,
            y: 290,
            width: 600,
            height: 26
        )

        caption.alignment = .center
        caption.textColor = Colors.muted

        privacyCover.addSubview(title)
        privacyCover.addSubview(caption)

        root.addSubview(privacyCover)

        privacyCover.isHidden = true
    }

    // MARK: - Password generation

    private var selectedPolicy: PasswordPolicy {
        let index = strengthPicker.indexOfSelectedItem

        return PasswordPolicy.options[
            max(0, min(index, PasswordPolicy.options.count - 1))
        ]
    }

    @objc private func strengthChanged() {
        let policy = selectedPolicy

        if strengthPicker.indexOfSelectedItem == 0 {
            strengthLabel.textColor = Colors.error

            strengthLabel.stringValue =
                "Approx. \(policy.entropy) bits · Weak option. Avoid for important accounts."
        } else {
            strengthLabel.textColor = Colors.muted

            let alphabet = policy.symbols
                ? "Letters, numbers and symbols"
                : "Letters and numbers"

            strengthLabel.stringValue =
                "Approx. \(policy.entropy) bits · \(alphabet) · Randomly generated"
        }
    }

    @objc private func generatePressed() {
        if sessionActive {
            let alert = NSAlert()

            alert.messageText = "Replace this password?"

            alert.informativeText =
                "The current password and all typing progress will be forgotten. This cannot be undone."

            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")

            if alert.runModal() != .alertFirstButtonReturn {
                return
            }
        }

        do {
            let generated = try PasswordGenerator.generate(
                selectedPolicy
            )

            eraseSession()

            password = generated
            sessionActive = true
            passwordVisible = true

            strengthPicker.isEnabled = false

            generateButton.title = "Generate another"

            copyButton.isEnabled = true
            revealButton.isEnabled = true
            forgetButton.isEnabled = true
            submitButton.isEnabled = true
            typingField.isEnabled = true

            feedback(
                "Type it correctly twice to hide it.",
                color: Colors.muted
            )

            updateTrainingInterface()
            focusTyping()
        } catch {
            feedback(
                "Secure random generation failed. Please try again.",
                color: Colors.error
            )
        }
    }

    // MARK: - Training

    private func updateTrainingInterface() {
        guard sessionActive else { return }

        let passed = visibleCorrect + memoryCorrect

        progressLabel.stringValue = "\(passed) / 5"

        for (index, dot) in progressDots.enumerated() {
            dot.layer?.backgroundColor = index < passed
                ? Colors.accent.cgColor
                : Colors.border.cgColor
        }

        if passwordVisible {
            passwordLabel.stringValue = String(
                decoding: password,
                as: UTF8.self
            )

            passwordLabel.textColor = Colors.accent

            revealButton.title = "Hide"

            phaseLabel.stringValue = "TYPE IT AGAIN"

            instructionLabel.stringValue =
                "Type the password exactly as shown."

            passwordLabel.font =
                NSFont.monospacedSystemFont(
                    ofSize: password.count > 24 ? 20 : 23,
                    weight: .medium
                )
        } else {
            passwordLabel.stringValue = String(
                repeating: "•",
                count: password.count
            )

            passwordLabel.textColor = Colors.muted

            revealButton.title = "Reveal"

            phaseLabel.stringValue = "FROM MEMORY"

            let remaining = memoryGoal - memoryCorrect

            if remaining == 1 {
                instructionLabel.stringValue =
                    "One more correct answer. Then it will be forgotten."
            } else {
                instructionLabel.stringValue =
                    "Type it from memory. \(remaining) more to go."
            }
        }
    }

    @objc private func toggleReveal() {
        guard sessionActive else { return }

        if passwordVisible {
            passwordVisible = false

            visibleCorrect = visibleGoal
            memoryCorrect = 0

            feedback(
                "Password hidden. Type it from memory.",
                color: Colors.muted
            )
        } else {
            passwordVisible = true

            visibleCorrect = 0
            memoryCorrect = 0

            feedback(
                "No problem. Let's repeat it again.",
                color: Colors.muted
            )
        }

        clearTyping()
        updateTrainingInterface()
        focusTyping()
    }

    @objc private func submitAttempt() {
        guard sessionActive else { return }

        let typed = typingField.stringValue

        if typed.isEmpty {
            feedback(
                "Type your password first.",
                color: Colors.muted
            )

            focusTyping()
            return
        }

        if pastedDuringAttempt {
            clearTyping()

            feedback(
                "Type it yourself. Pasted text doesn't count.",
                color: Colors.error
            )

            focusTyping()
            return
        }

        let correct = typed.utf8.elementsEqual(password)

        clearTyping()

        if correct {
            if passwordVisible {
                visibleCorrect += 1

                if visibleCorrect >= visibleGoal {
                    visibleCorrect = visibleGoal
                    memoryCorrect = 0
                    passwordVisible = false

                    feedback(
                        "Correct! Now try without looking.",
                        color: Colors.success
                    )
                } else {
                    feedback(
                        "Correct! Type it one more time.",
                        color: Colors.success
                    )
                }
            } else {
                memoryCorrect += 1

                if memoryCorrect >= memoryGoal {
                    completeTraining()
                    return
                }

                feedback(
                    "Correct! Keep going.",
                    color: Colors.success
                )
            }
        } else {
            if passwordVisible {
                visibleCorrect = 0

                feedback(
                    "Not quite. Try again.",
                    color: Colors.error
                )
            } else {
                memoryCorrect = 0

                feedback(
                    "Not quite. Try again or reveal it if needed.",
                    color: Colors.error
                )
            }
        }

        updateTrainingInterface()
        focusTyping()
    }

    private func completeTraining() {
        eraseSession()
        resetInterface()

        phaseLabel.stringValue = "COMPLETE"

        instructionLabel.stringValue =
            "You remembered it."

        passwordLabel.stringValue =
            "✓ Password forgotten"

        passwordLabel.textColor = Colors.success

        feedback(
            "Password and practice progress removed. No history saved.",
            color: Colors.success
        )

        progressLabel.stringValue = "Done"

        for dot in progressDots {
            dot.layer?.backgroundColor =
                Colors.success.cgColor
        }
    }

    private func focusTyping() {
        guard sessionActive else { return }

        window.makeFirstResponder(typingField)

        if let editor = typingField.currentEditor()
            as? NSTextView {
            editor.allowsUndo = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            editor.isAutomaticQuoteSubstitutionEnabled = false
            editor.isAutomaticDashSubstitutionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
        }
    }

    private func clearTyping() {
        typingField.stringValue = ""

        if let editor = typingField.currentEditor()
            as? NSTextView {
            editor.string = ""
            editor.undoManager?.removeAllActions()
        }

        previousTypedLength = 0
        pastedDuringAttempt = false
    }

    func controlTextDidChange(
        _ notification: Notification
    ) {
        guard sessionActive else { return }

        let length = typingField.stringValue.utf8.count

        if length > previousTypedLength + 1 {
            pastedDuringAttempt = true
        }

        previousTypedLength = length

        if length > 64 {
            clearTyping()

            feedback(
                "Please type the generated password.",
                color: Colors.error
            )
        }
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        if commandSelector == #selector(
            NSResponder.insertNewline(_:)
        ) {
            submitAttempt()
            return true
        }

        return false
    }

    private func feedback(
        _ message: String,
        color: NSColor
    ) {
        feedbackLabel.stringValue = message
        feedbackLabel.textColor = color
    }

    // MARK: - Clipboard

    @objc private func copyPassword() {
        guard sessionActive else { return }

        let pasteboard = NSPasteboard.general

        clipboardTimer?.invalidate()
        clipboardTimer = nil
        clipboardChangeCount = nil

        // Restrict this clipboard content to this Mac.
        // This prevents normal Universal Clipboard propagation.
        _ = pasteboard.prepareForNewContents(
            with: [.currentHostOnly]
        )

        let copied = pasteboard.setString(
            String(decoding: password, as: UTF8.self),
            forType: .string
        )

        guard copied else {
            clipboardLabel.stringValue =
                "Could not copy password."
            return
        }

        clipboardChangeCount = pasteboard.changeCount

        clipboardLabel.stringValue =
            "Copied · Clears in 20 seconds."

        clipboardTimer = Timer.scheduledTimer(
            withTimeInterval: 20,
            repeats: false
        ) { [weak self] _ in
            self?.clearOwnedClipboard()
        }

        // Copying a hidden password counts as receiving help.
        if !passwordVisible {
            memoryCorrect = 0

            feedback(
                "Password copied. Memory repetitions restarted.",
                color: Colors.muted
            )

            updateTrainingInterface()
        }

        focusTyping()
    }

    private func clearOwnedClipboard() {
        clipboardTimer?.invalidate()
        clipboardTimer = nil

        guard let previous = clipboardChangeCount else {
            return
        }

        let pasteboard = NSPasteboard.general

        if pasteboard.changeCount == previous {
            pasteboard.clearContents()

            clipboardLabel?.stringValue =
                "Clipboard cleared."
        } else {
            clipboardLabel?.stringValue = ""
        }

        clipboardChangeCount = nil
    }

    // MARK: - Forgetting

    @objc private func forgetNow() {
        guard sessionActive else { return }

        eraseSession()
        resetInterface()

        passwordLabel.stringValue =
            "Password forgotten"

        feedback(
            "Password and progress removed.",
            color: Colors.success
        )
    }

    private func eraseSession() {
        clearOwnedClipboard()

        clearTyping()

        passwordLabel.stringValue = ""

        for index in password.indices {
            password[index] = 0
        }

        password.removeAll(keepingCapacity: false)

        visibleCorrect = 0
        memoryCorrect = 0

        passwordVisible = false
        sessionActive = false

        previousTypedLength = 0
        pastedDuringAttempt = false
    }

    private func resetInterface() {
        strengthPicker.isEnabled = true

        generateButton.title = "Generate password"

        copyButton.isEnabled = false
        revealButton.isEnabled = false
        revealButton.title = "Hide"

        forgetButton.isEnabled = false
        typingField.isEnabled = false
        submitButton.isEnabled = false

        passwordLabel.stringValue =
            "Your password will appear here"

        passwordLabel.textColor = Colors.muted

        passwordLabel.font = NSFont.monospacedSystemFont(
            ofSize: 18,
            weight: .medium
        )

        instructionLabel.stringValue =
            "Generate a password to get started."

        phaseLabel.stringValue = "TYPING PRACTICE"
        progressLabel.stringValue = "0 / 5"

        clipboardLabel.stringValue = ""

        feedback(
            "Nothing is saved when you finish or quit.",
            color: Colors.muted
        )

        for dot in progressDots {
            dot.layer?.backgroundColor =
                Colors.border.cgColor
        }

        strengthChanged()
    }

    // MARK: - Privacy and lifecycle

    func applicationDidResignActive(
        _ notification: Notification
    ) {
        guard sessionActive else { return }

        privacyCover?.isHidden = false

        passwordLabel?.stringValue = ""
        clearTyping()
    }

    func applicationDidBecomeActive(
        _ notification: Notification
    ) {
        privacyCover?.isHidden = true

        if sessionActive {
            updateTrainingInterface()
            focusTyping()
        }
    }

    func windowWillClose(
        _ notification: Notification
    ) {
        eraseSession()
    }

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        true
    }

    func applicationWillTerminate(
        _ notification: Notification
    ) {
        if typingField != nil {
            eraseSession()
        }
    }
}

// MARK: - Launch

let app = NSApplication.shared
let delegate = PassdrillApp()

app.setActivationPolicy(.regular)
app.delegate = delegate

app.run()
SWIFT

cat > "$WORK/Passdrill.entitlements" <<'ENTITLEMENTS'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
 "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.app-sandbox</key>
  <true/>
</dict>
</plist>
ENTITLEMENTS

echo ""
echo "Building Passdrill..."
echo ""

MACOSX_DEPLOYMENT_TARGET=12.0 \
xcrun swiftc \
  -O \
  -swift-version 5 \
  -framework Cocoa \
  -framework Security \
  "$WORK/main.swift" \
  -o "$WORK/Passdrill.app/Contents/MacOS/Passdrill"

echo "Signing Passdrill..."

codesign \
  --force \
  --sign - \
  --entitlements "$WORK/Passdrill.entitlements" \
  "$WORK/Passdrill.app"

codesign \
  --verify \
  --strict \
  "$WORK/Passdrill.app"

if [ -e "$APP_DIR" ]; then
  echo ""
  echo "An existing Passdrill app was found."
  echo "Moving it to the Trash before installing the new version."

  mkdir -p "$HOME/.Trash"

  mv "$APP_DIR" \
    "$HOME/.Trash/Passdrill-$(date +%Y%m%d-%H%M%S).app"
fi

ditto "$WORK/Passdrill.app" "$APP_DIR"

echo ""
echo "=========================================="
echo "       Passdrill installation complete"
echo "=========================================="
echo ""
echo "Installed at:"
echo "$APP_DIR"
echo ""
echo "Opening Passdrill..."
echo ""

open "$APP_DIR"
