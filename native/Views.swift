import Carbon.HIToolbox
import Cocoa

/// A one-line password input that owns its own bytes. It is not a text view, so
/// there is no undo stack, spell checker, autocomplete, services menu or drag
/// and drop that could see the text. Secure Event Input is on while focused.
final class SecretInput: NSView, NSTextInputClient {
    private(set) var bytes: [UInt8] = []
    var masked = true { didSet { needsDisplay = true } }
    var allowsPaste = false
    var placeholder = "" { didSet { needsDisplay = true } }
    var onChange: (() -> Void)?
    var onSubmit: (() -> Void)?
    var onMessage: ((String) -> Void)?
    private var deadKey = "" // pending accent, e.g. ' on US International
    private var secureInput = false

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill() }

    func clear() {
        wipe(&bytes)
        deadKey = ""
        changed()
    }

    private func changed() {
        needsDisplay = true
        NSAccessibility.post(element: self, notification: .valueChanged)
        onChange?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.textBackgroundColor.setFill()
        box.fill()
        NSColor.separatorColor.setStroke()
        box.stroke()

        let empty = bytes.isEmpty && deadKey.isEmpty
        let shown = empty ? placeholder
            : (masked ? String(repeating: "•", count: bytes.count) : String(decoding: bytes, as: UTF8.self)) + deadKey
        let font = empty ? NSFont.systemFont(ofSize: 14) : NSFont.monospacedSystemFont(ofSize: 17, weight: .regular)
        let text = NSAttributedString(string: shown, attributes: [
            .font: font, .foregroundColor: empty ? NSColor.secondaryLabelColor : NSColor.labelColor
        ])
        let size = text.size()
        let room = bounds.width - 24
        NSBezierPath(rect: bounds.insetBy(dx: 10, dy: 0)).addClip()
        // Long input scrolls so the end stays in view.
        text.draw(at: NSPoint(x: 12 - max(0, size.width - room), y: (bounds.height - size.height) / 2))
    }

    // MARK: Focus

    private func setSecureInput(_ on: Bool) {
        guard on != secureInput else { return }
        secureInput = on
        if on { EnableSecureEventInput() } else { DisableSecureEventInput() }
    }

    override func becomeFirstResponder() -> Bool {
        setSecureInput(true)
        needsDisplay = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        setSecureInput(false)
        deadKey = ""
        needsDisplay = true
        return true
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }

    // MARK: Keys

    override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        deadKey = ""
        let ascii = text.utf8.filter { $0 >= 32 && $0 <= 126 }
        if ascii.count != text.utf8.count { onMessage?("Only ASCII letters, numbers, symbols and spaces can be typed.") }
        bytes.append(contentsOf: ascii.prefix(max(0, CustomPassword.maxLength + 1 - bytes.count)))
        changed()
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline(_:)): onSubmit?()
        case #selector(deleteBackward(_:)):
            if !bytes.isEmpty { bytes[bytes.count - 1] = 0; bytes.removeLast(); changed() }
        case #selector(deleteWordBackward(_:)), #selector(deleteToBeginningOfLine(_:)): clear()
        case #selector(insertTab(_:)): window?.selectNextKeyView(self)
        case #selector(insertBacktab(_:)): window?.selectPreviousKeyView(self)
        default: break
        }
    }

    @objc func paste(_ sender: Any?) {
        guard allowsPaste else {
            onMessage?("Pasting is off while you practise. Type it.")
            return
        }
        if let text = NSPasteboard.general.string(forType: .string) {
            insertText(text.trimmingCharacters(in: .newlines), replacementRange: NSRange())
        }
    }

    // MARK: NSTextInputClient (dead keys)

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        deadKey = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        needsDisplay = true
    }
    func unmarkText() { deadKey = "" }
    func hasMarkedText() -> Bool { !deadKey.isEmpty }
    func markedRange() -> NSRange { NSRange(location: deadKey.isEmpty ? NSNotFound : 0, length: (deadKey as NSString).length) }
    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        window?.convertToScreen(convert(bounds, to: nil)) ?? .zero
    }
    func characterIndex(for point: NSPoint) -> Int { 0 }

    // MARK: Accessibility: the count, never the text

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .textField }
    override func accessibilityValue() -> Any? { "\(bytes.count) characters typed" }
}

/// Draws the password in chunks. It draws pixels only, so neither VoiceOver nor
/// selection can read it; hidden chunks are never drawn at all.
final class SecretDisplay: NSView {
    private var secret: [UInt8] = []
    private var chunks: [Range<Int>] = []
    private var hiddenCount = 0
    /// Off for phrases: beside a real separator, a gap reads as a space to type.
    private(set) var gaps = true

    var accessibilityText = "" { didSet { needsDisplay = true } }

    func show(_ secret: [UInt8], chunks: [Range<Int>], hidden: Int, gaps: Bool = true) {
        wipe(&self.secret)
        self.secret = secret
        self.chunks = chunks
        self.hiddenCount = hidden
        self.gaps = gaps
        needsDisplay = true
        invalidateIntrinsicContentSize()
    }

    func clear() {
        show([], chunks: [], hidden: 0)
    }

    /// What is currently on screen, spelled out for an explicit VoiceOver request.
    var spokenVisibleText: String {
        chunks.prefix(max(0, chunks.count - hiddenCount)).flatMap { secret[$0] }.map { byte -> String in
            let c = Character(UnicodeScalar(byte))
            if c.isUppercase { return "capital \(c)" }
            return c == " " ? "space" : String(c)
        }.joined(separator: ", ")
    }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: max(76, layoutChunks(width: 512, draw: false) + 24))
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
        let height = layoutChunks(width: bounds.width, draw: false)
        _ = layoutChunks(width: bounds.width, draw: true, top: (bounds.height - height) / 2)
    }

    /// Centred lines of chunks; returns the total height.
    private func layoutChunks(width: CGFloat, draw: Bool, top: CGFloat = 0) -> CGFloat {
        let font = NSFont.monospacedSystemFont(ofSize: 22, weight: .medium)
        let cell = ("M" as NSString).size(withAttributes: [.font: font])
        let gap = gaps ? cell.width * 0.8 : 0
        let room = width - 32
        var lines: [[(Int, CGFloat)]] = [[]]
        var used: CGFloat = 0
        for (index, chunk) in chunks.enumerated() {
            let w = CGFloat(chunk.count) * cell.width
            if used > 0 && used + gap + w > room { lines.append([]); used = 0 }
            used += (used > 0 ? gap : 0) + w
            lines[lines.count - 1].append((index, w))
        }
        let lineHeight = cell.height + 8
        if draw {
            for (row, line) in lines.enumerated() {
                let total = line.reduce(0) { $0 + $1.1 } + gap * CGFloat(max(0, line.count - 1))
                var x = (width - total) / 2
                for (index, w) in line {
                    let isHidden = index >= chunks.count - hiddenCount
                    let text = isHidden ? String(repeating: "·", count: chunks[index].count)
                        : String(decoding: secret[chunks[index]], as: UTF8.self)
                    (text as NSString).draw(at: NSPoint(x: x, y: top + CGFloat(row) * lineHeight), withAttributes: [
                        .font: font,
                        .foregroundColor: isHidden ? NSColor.tertiaryLabelColor : NSColor.labelColor
                    ])
                    x += w + gap
                }
            }
        }
        return CGFloat(lines.count) * lineHeight
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
    override func accessibilityValue() -> Any? { accessibilityText }
}
