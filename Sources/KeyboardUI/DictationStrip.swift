import UIKit
import KeyboardCore

/// Shown in place of the suggestion bar while the keyboard itself listens: a
/// line that moves with how loud the speech is, a button that cancels and a
/// button that inserts what was heard. It draws loudness only, never sound
/// or words, and forgets it when listening ends.
@MainActor
final class DictationStrip: UIView {
    enum Phase: Equatable {
        /// Waiting for the microphone.
        case starting
        case listening
        /// Insert was chosen; the recognizer is finishing the last words.
        case finishing
    }

    var onCancel: (() -> Void)?
    var onFinish: (() -> Void)?
    /// Taps this soon after a key press are ignored, as in the suggestion bar:
    /// the buttons sit right above the top row.
    var touchGuard: TimeInterval = 0.25
    var phase: Phase = .starting {
        didSet { if oldValue != phase { phaseChanged(announce: true) } }
    }

    private let waveform = DictationWaveformView()
    private let cancelButton = UIButton(type: .system)
    private let finishButton = UIButton(type: .system)
    private var lastKeyTouch: CFTimeInterval = 0
    private var palette: KeyboardPalette = .resolve(.standard)

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "keyboard.dictation"
        isMultipleTouchEnabled = false
        waveform.isAccessibilityElement = true
        waveform.accessibilityLabel = "Dictation"
        waveform.accessibilityTraits = .updatesFrequently
        waveform.accessibilityIdentifier = "keyboard.dictation.level"
        addSubview(waveform)
        configure(cancelButton, symbol: "xmark", label: "Cancel dictation",
                  hint: "Stops listening and discards what was heard.", identifier: "keyboard.dictation.cancel") { [weak self] in
            self?.onCancel?()
        }
        configure(finishButton, symbol: "checkmark", label: "Insert dictation",
                  hint: "Stops listening and types what was heard.", identifier: "keyboard.dictation.done") { [weak self] in
            self?.onFinish?()
        }
        phaseChanged(announce: false)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configure(_ button: UIButton, symbol: String, label: String, hint: String,
                           identifier: String, action: @escaping @MainActor () -> Void) {
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        button.configuration = configuration
        button.accessibilityLabel = label
        button.accessibilityHint = hint
        button.accessibilityIdentifier = identifier
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            // VoiceOver activations have no stray finger to guard against.
            if !UIAccessibility.isVoiceOverRunning, CACurrentMediaTime() - self.lastKeyTouch < self.touchGuard { return }
            action()
        }, for: .touchUpInside)
        addSubview(button)
    }

    /// Called on every key press so a grazing touch cannot cancel or insert.
    func noteKeyTouch() { lastKeyTouch = CACurrentMediaTime() }

    func apply(_ palette: KeyboardPalette) {
        self.palette = palette
        waveform.color = palette.text
        for button in [cancelButton, finishButton] {
            button.configuration?.baseBackgroundColor = palette.utility
            button.configuration?.baseForegroundColor = palette.text
        }
    }

    /// One loudness reading from 0 to 1.
    func push(_ level: Float) {
        guard phase == .listening else { return }
        waveform.push(level)
    }

    /// Clears the line and waits for the microphone again.
    func reset() {
        waveform.reset()
        phase = .starting
    }

    /// The controls VoiceOver visits, in reading order.
    var controls: [UIView] { [waveform, cancelButton, finishButton] }

    private func phaseChanged(announce: Bool) {
        let value: String = switch phase {
        case .starting: "Starting the microphone"
        case .listening: "Listening"
        case .finishing: "Finishing"
        }
        waveform.accessibilityValue = value
        waveform.alpha = phase == .listening ? 1 : 0.45
        finishButton.isEnabled = phase != .finishing
        if announce, phase == .listening { UIAccessibility.post(notification: .announcement, argument: value) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(34, bounds.height - 6)
        let spacing: CGFloat = 8
        let y = (bounds.height - side) / 2
        finishButton.frame = CGRect(x: bounds.width - side - 2, y: y, width: side, height: side)
        cancelButton.frame = CGRect(x: finishButton.frame.minX - spacing - side, y: y, width: side, height: side)
        waveform.frame = CGRect(x: 4, y: 0, width: max(0, cancelButton.frame.minX - 12), height: bounds.height)
    }

    // The buttons are small to look like the system's; give them the hit area
    // of a key.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, isUserInteractionEnabled, self.point(inside: point, with: event) else { return nil }
        for button in [finishButton, cancelButton] where button.isEnabled {
            if button.frame.insetBy(dx: -4, dy: -(bounds.height - button.frame.height) / 2).contains(point) { return button }
        }
        return super.hitTest(point, with: event)
    }
}

/// Bars mirrored around the middle: the newest reading in the centre, older
/// ones moving outward and fading, like the system's own listening line.
@MainActor
private final class DictationWaveformView: UIView {
    var color: UIColor = .label { didSet { setNeedsDisplay() } }
    private var waveform = DictationWaveform(capacity: 1)
    private static let barWidth: CGFloat = 3
    private static let gap: CGFloat = 3

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var barsPerSide: Int {
        max(0, Int((bounds.width / 2 - Self.barWidth / 2) / (Self.barWidth + Self.gap)))
    }

    func push(_ level: Float) {
        if waveform.capacity != barsPerSide + 1 { waveform = DictationWaveform(capacity: barsPerSide + 1) }
        waveform.push(level)
        setNeedsDisplay()
    }

    func reset() {
        waveform.reset()
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        let side = barsPerSide
        let step = Self.barWidth + Self.gap
        let levels = waveform.levels
        let tallest = bounds.height * 0.72
        for offset in -side...side {
            let age = abs(offset)
            let level = age < levels.count ? CGFloat(levels[age]) : 0
            let height = max(Self.barWidth, tallest * level)
            let x = bounds.midX + CGFloat(offset) * step - Self.barWidth / 2
            let fade = 1 - 0.7 * CGFloat(age) / CGFloat(max(1, side))
            color.withAlphaComponent(fade).setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: bounds.midY - height / 2, width: Self.barWidth, height: height),
                         cornerRadius: Self.barWidth / 2).fill()
        }
    }
}
