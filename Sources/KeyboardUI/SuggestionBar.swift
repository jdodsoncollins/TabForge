import UIKit
import KeyboardCore

/// The strip above the keys that offers words, corrections and results. It
/// shows what the keyboard computed on the device for the text at the cursor
/// and keeps none of it.
@MainActor
final class SuggestionBar: UIView {
    struct Item: Equatable {
        var title: String
        /// Spoken by VoiceOver; the title alone is often a single word.
        var spoken: String
        /// Drawn in the accent color: the entry a plain Space would produce, or an action.
        var emphasized = false
        /// A hold does something as well, described in `holdHint`.
        var holdHint: String?
    }

    static let height: CGFloat = 40
    /// Taps this soon after a key press are ignored. A finger leaving the top
    /// row often grazes the bar, and a suggestion must never replace a letter.
    var touchGuard: TimeInterval = 0.25
    var onSelect: ((Int) -> Void)?
    var onHold: ((Int) -> Void)?
    /// The Dictate button at the leading edge. Hidden unless the keyboard shows it.
    let dictateButton = UIButton(type: .system)
    /// Tools and settings, shown where the layout has no toolbar.
    let menuButton = UIButton(type: .system)
    private(set) var items: [Item] = []
    private var chips: [UIButton] = []
    private var dividers: [UIView] = []
    private var lastKeyTouch: CFTimeInterval = 0
    private var palette: KeyboardPalette = .resolve(.standard)

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "keyboard.suggestions"
        isMultipleTouchEnabled = false
        dictateButton.setImage(UIImage(systemName: "mic", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        dictateButton.accessibilityLabel = "Dictate"
        dictateButton.accessibilityIdentifier = "keyboard.suggestions.dictate"
        dictateButton.isHidden = true
        addSubview(dictateButton)
        menuButton.setImage(UIImage(systemName: "gearshape", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        menuButton.accessibilityLabel = "Tools and settings"
        menuButton.accessibilityIdentifier = "keyboard.suggestions.settings"
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.isHidden = true
        addSubview(menuButton)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Called on every key press so a grazing touch cannot pick a suggestion.
    func noteKeyTouch() { lastKeyTouch = CACurrentMediaTime() }

    func apply(_ palette: KeyboardPalette) {
        self.palette = palette
        dictateButton.tintColor = palette.text
        menuButton.tintColor = palette.text
        for divider in dividers { divider.backgroundColor = palette.secondary.withAlphaComponent(0.35) }
        restyle()
    }

    func show(_ newItems: [Item]) {
        guard newItems != items else { return }
        items = newItems
        while chips.count < items.count {
            let chip = UIButton(type: .custom)
            let index = chips.count
            chip.titleLabel?.adjustsFontSizeToFitWidth = true
            chip.titleLabel?.minimumScaleFactor = 0.6
            chip.titleLabel?.lineBreakMode = .byTruncatingMiddle
            chip.accessibilityIdentifier = "keyboard.suggestion.\(index)"
            chip.addAction(UIAction { [weak self] _ in self?.select(index) }, for: .touchUpInside)
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.minimumPressDuration = 0.45
            chip.addGestureRecognizer(hold)
            chip.tag = index
            addSubview(chip); chips.append(chip)
            let divider = UIView()
            divider.isUserInteractionEnabled = false
            divider.backgroundColor = palette.secondary.withAlphaComponent(0.35)
            addSubview(divider); dividers.append(divider)
        }
        restyle()
        setNeedsLayout()
    }

    private func restyle() {
        let bold = traitCollection.legibilityWeight == .bold
        for (index, chip) in chips.enumerated() {
            guard items.indices.contains(index) else { chip.isHidden = true; continue }
            let item = items[index]
            chip.isHidden = false
            chip.setTitle(item.title, for: .normal)
            chip.setTitleColor(item.emphasized ? palette.accent : palette.text, for: .normal)
            chip.setTitleColor(palette.secondary, for: .highlighted)
            let base = UIFont.systemFont(ofSize: 16, weight: bold || item.emphasized ? .semibold : .regular)
            chip.titleLabel?.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: base, maximumPointSize: 20, compatibleWith: traitCollection)
            chip.accessibilityLabel = item.spoken
            chip.accessibilityHint = item.holdHint
            chip.accessibilityCustomActions = item.holdHint.map { hint in
                [UIAccessibilityCustomAction(name: hint) { [weak self] _ in self?.onHold?(index); return self != nil }]
            }
        }
    }

    private func select(_ index: Int) {
        guard items.indices.contains(index) else { return }
        // VoiceOver activations have no stray finger to guard against.
        if !UIAccessibility.isVoiceOverRunning, CACurrentMediaTime() - lastKeyTouch < touchGuard { return }
        onSelect?(index)
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let index = gesture.view?.tag, items.indices.contains(index),
              items[index].holdHint != nil else { return }
        // The hold replaces the tap that would follow on release.
        (gesture.view as? UIButton)?.cancelTracking(with: nil)
        onHold?(index)
    }

    /// The controls VoiceOver visits, in reading order.
    var visibleControls: [UIView] {
        ([dictateButton] + chips.filter { !$0.isHidden } + [menuButton]).filter { !$0.isHidden }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side: CGFloat = 40
        var content = bounds
        if !dictateButton.isHidden {
            dictateButton.frame = CGRect(x: 0, y: 0, width: side, height: bounds.height)
            content.origin.x += side; content.size.width -= side
        }
        if !menuButton.isHidden {
            menuButton.frame = CGRect(x: bounds.width - side, y: 0, width: side, height: bounds.height)
            content.size.width -= side
        }
        let count = items.count
        for (index, chip) in chips.enumerated() {
            let divider = dividers[index]
            guard index < count, count > 0 else { chip.isHidden = true; divider.isHidden = true; continue }
            let width = content.width / CGFloat(count)
            chip.frame = CGRect(x: content.minX + CGFloat(index) * width, y: 0, width: width, height: bounds.height).integral
            divider.isHidden = index == 0
            divider.frame = CGRect(x: chip.frame.minX, y: bounds.height * 0.28, width: 1 / max(1, traitCollection.displayScale), height: bounds.height * 0.44)
        }
    }
}
