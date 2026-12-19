import Cocoa

// MARK: - Palette (Passdrill's own, independent of any other app)

enum Palette {
    static let background = NSColor(srgbRed: 17 / 255, green: 17 / 255, blue: 21 / 255, alpha: 1)
    static let card = NSColor(srgbRed: 28 / 255, green: 28 / 255, blue: 35 / 255, alpha: 1)
    static let raised = NSColor(srgbRed: 37 / 255, green: 37 / 255, blue: 46 / 255, alpha: 1)
    static let border = NSColor(srgbRed: 49 / 255, green: 49 / 255, blue: 61 / 255, alpha: 1)
    static let text = NSColor(srgbRed: 241 / 255, green: 240 / 255, blue: 247 / 255, alpha: 1)
    static let muted = NSColor(srgbRed: 158 / 255, green: 157 / 255, blue: 174 / 255, alpha: 1)
    static let subtle = NSColor(srgbRed: 112 / 255, green: 112 / 255, blue: 128 / 255, alpha: 1)
    static let accent = NSColor(srgbRed: 184 / 255, green: 165 / 255, blue: 1, alpha: 1)
    static let accentDim = NSColor(srgbRed: 184 / 255, green: 165 / 255, blue: 1, alpha: 0.22)
    static let success = NSColor(srgbRed: 130 / 255, green: 224 / 255, blue: 172 / 255, alpha: 1)
    static let error = NSColor(srgbRed: 1, green: 139 / 255, blue: 147 / 255, alpha: 1)
    static let warning = NSColor(srgbRed: 1, green: 184 / 255, blue: 107 / 255, alpha: 1)
    static let uppercase = NSColor(srgbRed: 190 / 255, green: 168 / 255, blue: 1, alpha: 1)
    static let number = NSColor(srgbRed: 125 / 255, green: 184 / 255, blue: 1, alpha: 1)
    static let symbol = NSColor(srgbRed: 1, green: 176 / 255, blue: 104 / 255, alpha: 1)
    static let lowercase = NSColor(srgbRed: 241 / 255, green: 240 / 255, blue: 247 / 255, alpha: 1)

    static func strength(_ level: StrengthLevel) -> NSColor {
        switch level {
        case .veryWeak: return NSColor(srgbRed: 1, green: 107 / 255, blue: 107 / 255, alpha: 1)
        case .weak: return NSColor(srgbRed: 1, green: 159 / 255, blue: 67 / 255, alpha: 1)
        case .fair: return NSColor(srgbRed: 1, green: 209 / 255, blue: 102 / 255, alpha: 1)
        case .good: return NSColor(srgbRed: 167 / 255, green: 227 / 255, blue: 124 / 255, alpha: 1)
        case .strong: return NSColor(srgbRed: 111 / 255, green: 220 / 255, blue: 140 / 255, alpha: 1)
        case .veryStrong: return NSColor(srgbRed: 63 / 255, green: 212 / 255, blue: 196 / 255, alpha: 1)
        case .excellent: return NSColor(srgbRed: 180 / 255, green: 140 / 255, blue: 1, alpha: 1)
        case .exceptional: return NSColor(srgbRed: 215 / 255, green: 164 / 255, blue: 1, alpha: 1)
        }
    }
}

// MARK: - Small reusable views

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Rounded, animated progress bar drawn by hand so the accent stays lavender.
final class ProgressBarView: NSView {
    @objc dynamic var progress: CGFloat = 0 {
        didSet {
            let clamped = min(max(progress, 0), 1)
            if clamped != progress { progress = clamped }
            needsDisplay = true
        }
    }

    override class func defaultAnimation(forKey key: String) -> Any? {
        if key == "progress" { return CABasicAnimation() }
        return super.defaultAnimation(forKey: key)
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        Palette.raised.setFill()
        track.fill()

        let width = bounds.width * min(max(progress, 0), 1)
        if width > 0.5 {
            let fillRect = NSRect(x: 0, y: 0, width: max(width, bounds.height), height: bounds.height)
            let fill = NSBezierPath(roundedRect: fillRect.intersection(bounds), xRadius: radius, yRadius: radius)
            Palette.accent.setFill()
            fill.fill()
        }
    }
}

/// Opaque privacy cover shown when switching apps or after inactivity.
final class CoverView: NSView {
    var onClick: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        Palette.background.setFill()
        bounds.fill()
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

// MARK: - Builders

func makeLabel(
    _ text: String,
    size: CGFloat = 13,
    weight: NSFont.Weight = .regular,
    color: NSColor = Palette.text,
    mono: Bool = false,
    wrap: Bool = false,
    alignment: NSTextAlignment = .left
) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: wrap ? text : text)
    field.translatesAutoresizingMaskIntoConstraints = false
    field.font = mono
        ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        : NSFont.systemFont(ofSize: size, weight: weight)
    field.textColor = color
    field.alignment = alignment
    field.isSelectable = false
    field.isEditable = false
    field.drawsBackground = false
    field.isBezeled = false
    if wrap {
        field.maximumNumberOfLines = 0
        field.lineBreakMode = .byWordWrapping
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    } else {
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    }
    return field
}

func makeButton(
    _ title: String,
    target: AnyObject?,
    action: Selector,
    primary: Bool = false,
    small: Bool = false
) -> NSButton {
    let button = NSButton(title: title, target: target, action: action)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.bezelStyle = .rounded
    button.controlSize = small ? .small : .regular
    button.font = NSFont.systemFont(ofSize: small ? 11.5 : 13, weight: primary ? .semibold : .regular)
    if primary {
        button.bezelColor = Palette.accent
        button.contentTintColor = NSColor(srgbRed: 0.09, green: 0.07, blue: 0.18, alpha: 1)
    }
    button.setContentHuggingPriority(.required, for: .horizontal)
    return button
}

func makeCheck(
    _ title: String,
    target: AnyObject?,
    action: Selector,
    state: Bool = false
) -> NSButton {
    let check = NSButton(checkboxWithTitle: title, target: target, action: action)
    check.translatesAutoresizingMaskIntoConstraints = false
    check.controlSize = .regular
    check.font = NSFont.systemFont(ofSize: 12)
    check.state = state ? .on : .off
    check.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return check
}

func makeStack(
    _ views: [NSView],
    vertical: Bool,
    spacing: CGFloat = 8,
    alignment: NSLayoutConstraint.Attribute? = nil
) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.orientation = vertical ? .vertical : .horizontal
    stack.alignment = alignment ?? (vertical ? .leading : .centerY)
    stack.spacing = spacing
    return stack
}

func makeSpacer() -> NSView {
    let view = NSView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.setContentHuggingPriority(.init(1), for: .horizontal)
    view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    return view
}

func pinWidth(_ view: NSView, to other: NSView, inset: CGFloat = 0) {
    view.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: inset),
        view.trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -inset)
    ])
}

@discardableResult
func addArranged(_ view: NSView, to stack: NSStackView, fullWidth: Bool = false) -> NSView {
    stack.addArrangedSubview(view)
    if fullWidth {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
    return view
}
