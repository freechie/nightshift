import AppKit
import CNightshift

enum MenuLayout {
  static let width: CGFloat = 300
  static let margin: CGFloat = 14
  static let content: CGFloat = 272
}

// Text on an accent fill: white, or near-black when the accent is light.
func textOnAccent() -> NSColor {
  guard let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) else {
    return .white
  }
  var r: CGFloat = 0
  var g: CGFloat = 0
  var b: CGFloat = 0
  var a: CGFloat = 0
  accent.getRed(&r, green: &g, blue: &b, alpha: &a)
  let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
  return luma > 0.7 ? NSColor(white: 0, alpha: 0.85) : .white
}

func barFillColor(_ tint: BarTint) -> NSColor {
  switch tint {
  case .accent:
    .controlAccentColor
  case .primary(let primary):
    primary.systemColor
  case .custom(let red, let green, let blue):
    NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
  }
}

extension BarPrimary {
  var systemColor: NSColor {
    switch self {
    case .blue: .systemBlue
    case .purple: .systemPurple
    case .pink: .systemPink
    case .red: .systemRed
    case .orange: .systemOrange
    case .yellow: .systemYellow
    case .green: .systemGreen
    case .graphite: .systemGray
    }
  }

  var title: String {
    switch self {
    case .blue: "Blue"
    case .purple: "Purple"
    case .pink: "Pink"
    case .red: "Red"
    case .orange: "Orange"
    case .yellow: "Yellow"
    case .green: "Green"
    case .graphite: "Graphite"
    }
  }
}

func barTintTitle(_ tint: BarTint) -> String {
  switch tint {
  case .accent: "macOS Accent"
  case .primary(let primary): primary.title
  case .custom: "Custom"
  }
}

func menuBarImage(for tint: BarTint) -> NSImage? {
  let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
    .applying(NSImage.SymbolConfiguration(paletteColors: [barFillColor(tint)]))
  guard let glyph = NSImage(systemSymbolName: "sun.horizon", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) else { return nil }
  let image = NSImage(size: glyph.size, flipped: false) { rect in
    glyph.draw(in: rect)
    return true
  }
  image.accessibilityDescription = "Nightshift"
  image.isTemplate = false
  return image
}

// Hand-drawn track for macOS before 26. Tick marks would drop the accent fill,
// so the bar and knob ride up inside a taller slider and the ticks sit below.
// macOS 26 and later use the system slider instead, which has the liquid-glass knob.
final class AccentSliderCell: NSSliderCell {
  static let tickRoom: CGFloat = 8
  var fillColor: NSColor = .controlAccentColor

  override func barRect(flipped: Bool) -> NSRect {
    raised(super.barRect(flipped: flipped), flipped: flipped)
  }

  override func knobRect(flipped: Bool) -> NSRect {
    raised(super.knobRect(flipped: flipped), flipped: flipped)
  }

  private func raised(_ rect: NSRect, flipped: Bool) -> NSRect {
    guard !isVertical, sliderType == .linear else { return rect }
    let lift = AccentSliderCell.tickRoom / 2
    return rect.offsetBy(dx: 0, dy: flipped ? -lift : lift)
  }

  override func drawBar(inside rect: NSRect, flipped: Bool) {
    if isVertical || sliderType != .linear {
      super.drawBar(inside: rect, flipped: flipped)
      return
    }
    let thickness = min(6, controlView?.bounds.height ?? 6)
    let track = NSRect(
      x: rect.minX,
      y: rect.midY - thickness / 2,
      width: rect.width,
      height: thickness
    )
    let radius = thickness / 2
    let trackPath = NSBezierPath(roundedRect: track, xRadius: radius, yRadius: radius)
    NSColor.quaternaryLabelColor.setFill()
    trackPath.fill()

    let knob = knobRect(flipped: flipped)
    let end = max(track.minX, min(knob.midX, track.maxX))
    var filled = track
    filled.size.width = end - track.minX
    if filled.width > 0 {
      let fill: NSColor = isEnabled ? fillColor : .tertiaryLabelColor
      NSGraphicsContext.saveGraphicsState()
      trackPath.addClip()
      fill.setFill()
      filled.fill()
      NSGraphicsContext.restoreGraphicsState()
    }

    let rim = NSBezierPath(
      roundedRect: track.insetBy(dx: 0.5, dy: 0.5),
      xRadius: max(0, radius - 0.5),
      yRadius: max(0, radius - 0.5)
    )
    rim.lineWidth = 1
    NSColor.white.withAlphaComponent(0.14).setStroke()
    rim.stroke()

    // Ticks under the bar at the knob travel ends and mid. Knob center travels
    // knob.width / 2 in from each end, so fractions 0 / 0.5 / 1 line up with
    // min / mid / max even on a 1...100 range. Drawn a little below the track.
    let span = maxValue - minValue
    guard span > 0 else { return }
    let travelMinX = rect.minX + knob.width / 2
    let travelWidth = rect.width - knob.width
    // Slight gap under the track so ticks sit below the bar, not flush on it.
    let gap: CGFloat = 2
    let attached = flipped ? track.maxY + gap : track.minY - gap
    let tickLen: CGFloat = 2.5
    let fractions: [CGFloat] = [0, 0.5, 1]
    NSColor.tertiaryLabelColor.setStroke()
    for fraction in fractions {
      let x = (travelMinX + fraction * travelWidth).rounded() + 0.5
      let tick = NSBezierPath()
      tick.move(to: NSPoint(x: x, y: attached))
      tick.line(to: NSPoint(x: x, y: flipped ? attached + tickLen : attached - tickLen))
      tick.lineWidth = 1.5
      tick.lineCapStyle = .round
      tick.stroke()
    }
  }
}

final class ReleaseSlider: NSSlider {
  var commitsOnRelease = false
  private var releasing = false
  private var snapped = false
  private static let mid = 50

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    useSystemTrack()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    useSystemTrack()
  }

  override var minValue: Double {
    didSet { syncNeutral() }
  }

  // Tick marks would leave the track untinted. Primary prominence keeps the accent fill.
  private func useSystemTrack() {
    if #available(macOS 26.0, *) {
      numberOfTickMarks = 3
      tickMarkPosition = .below
      allowsTickMarkValuesOnly = false
      tintProminence = .primary
      syncNeutral()
    } else {
      cell = AccentSliderCell()
    }
    applyBarFill()
  }

  var barFill: NSColor = .controlAccentColor {
    didSet { applyBarFill() }
  }

  override var isEnabled: Bool {
    didSet { applyBarFill() }
  }

  // A disabled bar stays gray. An enabled bar uses the Settings color.
  private func applyBarFill() {
    if #available(macOS 26.0, *) {
      trackFillColor = isEnabled ? barFill : .tertiaryLabelColor
    } else if let accent = cell as? AccentSliderCell {
      accent.fillColor = barFill
    }
    needsDisplay = true
  }

  private func syncNeutral() {
    if #available(macOS 26.0, *) {
      neutralValue = minValue
    }
  }

  override var intrinsicContentSize: NSSize {
    var size = super.intrinsicContentSize
    if #available(macOS 26.0, *) {
      return size
    }
    if !isVertical {
      size.height += AccentSliderCell.tickRoom
    }
    return size
  }

  // Live warmth while the bead is held needs commitsOnRelease = false so every
  // continuous action applies. Release-only sliders (Ramp Max) keep the gate.
  var shouldCommit: Bool {
    if commitsOnRelease {
      return releasing || NSApp.currentEvent?.type == .keyDown
    }
    return true
  }

  // Release (mouse up or the post-tracking send) or an arrow key: apply in full.
  // Anything else is a live drag tick.
  var isSettling: Bool {
    if releasing { return true }
    let type = NSApp.currentEvent?.type
    return type == .leftMouseUp || type == .keyDown
  }

  // Magnet with hysteresis while dragging: catch the thumb near mid, hold it
  // at mid until the pointer pulls clearly away (shouldStaySnapped). AppKit
  // sets the raw pointer value before each action, so integerValue is raw here.
  // Continuous commit (Color temperature) applies each action; release-only
  // sliders fire once on mouse up. Arrow keys step freely so they can leave mid.
  func snapToMid() -> Int {
    let mid = ReleaseSlider.mid
    if NSApp.currentEvent?.type == .keyDown {
      snapped = false
      return integerValue
    }
    if !releasing {
      snapped = shouldStaySnapped(raw: integerValue, snapped: snapped, mid: mid)
    }
    if snapped, integerValue != mid {
      integerValue = mid
    }
    return integerValue
  }

  override func mouseDown(with event: NSEvent) {
    snapped = false
    super.mouseDown(with: event)
    defer { snapped = false }
    releasing = true
    sendAction(action, to: target)
    releasing = false
  }
}

final class MenuHairline: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
  }

  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    let color = dark ? NSColor(white: 1, alpha: 0.1) : NSColor(white: 0, alpha: 0.1)
    layer?.backgroundColor = color.cgColor
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

final class ProBadge: NSView {
  private let label = NSTextField(labelWithString: "PRO")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false
    label.font = .systemFont(ofSize: 9.5, weight: .bold)
    label.textColor = textOnAccent()
    label.translatesAutoresizingMaskIntoConstraints = false
    toolTip = "Unlock the ramp with Pro"
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      heightAnchor.constraint(equalToConstant: 15),
    ])
    setContentHuggingPriority(.required, for: .horizontal)
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
  }

  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    layer?.backgroundColor = NSColor.controlAccentColor.cgColor
    layer?.cornerRadius = bounds.height / 2
    label.textColor = textOnAccent()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func layout() {
    super.layout()
    needsDisplay = true
  }
}

// Appearance rows. The stock button tracks until mouseUp, and that loop does
// not send the action while a menu is tracking.
final class MenuActionButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    sendAction(action, to: target)
  }
}

// hitTest receives a point in the superview. A check against bounds misses any
// row that is not at the origin, and the menu then has nothing to click.
// mouseDown runs the action itself. A button's tracking loop waits for
// mouseUp inside menu tracking and never sends it.
@MainActor
class MenuHitControl: NSControl {
  private var deliveredDown = false

  override func hitTest(_ point: NSPoint) -> NSView? {
    isMousePoint(point, in: frame) ? self : nil
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override var acceptsFirstResponder: Bool { false }

  override var isOpaque: Bool { false }

  override func mouseDown(with event: NSEvent) {
    deliveredDown = true
    menuClick()
  }

  // A sticky menu click can arrive as mouseUp when mouseDown went to the menu.
  override func mouseUp(with event: NSEvent) {
    if deliveredDown {
      deliveredDown = false
      return
    }
    menuClick()
  }

  func menuClick() {}
}

@MainActor
final class SectionHeader: MenuHitControl {
  let titleField: NSTextField
  private let chevron = NSImageView()
  var onToggle: @MainActor () -> Void = {}
  private(set) var isCollapsed = false

  init(title: String, badge: NSView?, value: NSTextField? = nil) {
    titleField = NSTextField(labelWithString: title)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    titleField.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    titleField.textColor = .labelColor
    titleField.lineBreakMode = .byTruncatingTail
    titleField.setContentHuggingPriority(.defaultLow, for: .horizontal)
    titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    var symbol = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
    let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
    symbol = symbol?.withSymbolConfiguration(config)
    symbol?.isTemplate = true
    chevron.image = symbol
    chevron.contentTintColor = .secondaryLabelColor
    chevron.imageScaling = .scaleProportionallyDown
    chevron.frame = NSRect(x: 0, y: 0, width: 12, height: 12)
    let box = NSView()
    box.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(chevron)
    box.widthAnchor.constraint(equalToConstant: 12).isActive = true
    box.heightAnchor.constraint(equalToConstant: 12).isActive = true

    let spacer = NSView()
    spacer.translatesAutoresizingMaskIntoConstraints = false
    spacer.setContentHuggingPriority(.init(1), for: .horizontal)
    spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)

    var views: [NSView] = [titleField]
    if let badge {
      views.append(badge)
    }
    views.append(spacer)
    if let value {
      value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
      value.alignment = .right
      value.setContentHuggingPriority(.required, for: .horizontal)
      views.append(value)
    }
    views.append(box)
    let row = NSStackView(views: views)
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 6
    row.detachesHiddenViews = true
    row.translatesAutoresizingMaskIntoConstraints = false
    if badge != nil {
      row.setCustomSpacing(8, after: titleField)
    }
    addSubview(row)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: MenuLayout.content),
      row.leadingAnchor.constraint(equalTo: leadingAnchor),
      row.trailingAnchor.constraint(equalTo: trailingAnchor),
      row.topAnchor.constraint(equalTo: topAnchor),
      row.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setCollapsed(false)
  }

  required init?(coder: NSCoder) {
    titleField = NSTextField(labelWithString: "")
    super.init(coder: coder)
  }

  func setCollapsed(_ collapsed: Bool) {
    isCollapsed = collapsed
    chevron.frameCenterRotation = collapsed ? 0 : -90
    setAccessibilityLabel("\(titleField.stringValue), \(collapsed ? "collapsed" : "expanded")")
  }

  override func menuClick() {
    onToggle()
  }

  override func accessibilityPerformPress() -> Bool {
    onToggle()
    return true
  }
}

// Clips a section body and animates its height. isHidden would drop the view
// immediately, and a timer on the default mode does not fire while the menu is
// tracking, so the height change runs on the common run loop.
@MainActor
final class DisclosureBody: NSView {
  let content: NSStackView
  private var heightConstraint: NSLayoutConstraint!
  private var pump: Timer?
  private var animatingFrom: CGFloat = 0
  private var animatingTo: CGFloat = 0
  private var animatingStart: TimeInterval = 0
  private var relayout: (@MainActor () -> Void)?
  private(set) var isCollapsed = false

  init(content: NSStackView) {
    self.content = content
    super.init(frame: .zero)
    install()
  }

  required init?(coder: NSCoder) {
    content = NSStackView()
    super.init(coder: coder)
    install()
  }

  func setCollapsed(_ collapsed: Bool, animated: Bool, relayout: @escaping @MainActor () -> Void) {
    if pump != nil, isCollapsed == collapsed {
      return
    }
    pump?.invalidate()
    pump = nil
    isCollapsed = collapsed
    content.setAccessibilityHidden(collapsed)
    self.relayout = relayout
    let target: CGFloat = collapsed ? 0 : measuredHeight()
    let delta = abs(heightConstraint.constant - target)
    guard animated, window != nil, delta > 0.5 else {
      heightConstraint.constant = target
      return
    }
    animatingFrom = heightConstraint.constant
    animatingTo = target
    animatingStart = Date().timeIntervalSinceReferenceDate
    let timer = Timer(
      timeInterval: 1.0 / 60.0,
      target: self,
      selector: #selector(stepAnimation(_:)),
      userInfo: nil,
      repeats: true
    )
    pump = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard window == nil else { return }
    pump?.invalidate()
    pump = nil
  }

  @objc private func stepAnimation(_ timer: Timer) {
    let elapsed = Date().timeIntervalSinceReferenceDate - animatingStart
    let t = min(1, elapsed / 0.28)
    let eased = t * t * (3 - 2 * t)
    heightConstraint.constant = animatingFrom + (animatingTo - animatingFrom) * eased
    relayout?()
    guard t >= 1 else { return }
    timer.invalidate()
    pump = nil
  }

  private func install() {
    translatesAutoresizingMaskIntoConstraints = false
    clipsToBounds = true
    content.translatesAutoresizingMaskIntoConstraints = false
    addSubview(content)
    heightConstraint = heightAnchor.constraint(equalToConstant: 0)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: MenuLayout.content),
      content.leadingAnchor.constraint(equalTo: leadingAnchor),
      content.trailingAnchor.constraint(equalTo: trailingAnchor),
      content.topAnchor.constraint(equalTo: topAnchor),
      heightConstraint,
    ])
  }

  // An open section hugs its content. A collapse already in progress is left
  // alone, so a nested disclosure can grow without reopening the section.
  func fitToContent() {
    guard !isCollapsed, pump == nil else { return }
    let target = measuredHeight()
    guard abs(heightConstraint.constant - target) > 0.5 else { return }
    heightConstraint.constant = target
  }

  private func measuredHeight() -> CGFloat {
    content.layoutSubtreeIfNeeded()
    return max(0, content.fittingSize.height)
  }
}

@MainActor
final class SymbolWell: NSView {
  private let imageView = NSImageView()

  init(symbol: String) {
    super.init(frame: .zero)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false
    imageView.translatesAutoresizingMaskIntoConstraints = false
    imageView.imageScaling = .scaleProportionallyDown
    imageView.setAccessibilityElement(false)
    addSubview(imageView)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 22),
      heightAnchor.constraint(equalToConstant: 22),
      imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
      imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
      imageView.widthAnchor.constraint(equalToConstant: 14),
      imageView.heightAnchor.constraint(equalToConstant: 14),
    ])
    setSymbol(symbol)
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
  }

  func setSymbol(_ name: String) {
    let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(config)
    image?.isTemplate = true
    imageView.image = image
    imageView.contentTintColor = .labelColor
  }

  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    super.updateLayer()
    layer?.cornerRadius = 11
    layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
  }
}

// One schedule choice. The whole row is the button. Custom can show its hours
// and a chevron; the other rows are a check, an icon, and a title.
@MainActor
final class ScheduleRow: MenuHitControl {
  var onClick: @MainActor () -> Void = {}
  private let titleField: NSTextField
  private let detailField = NSTextField(labelWithString: "")
  private let mark = NSImageView()
  private let well: SymbolWell
  private let chevron: NSImageView?
  private var selected = false

  init(title: String, symbol: String, showsChevron: Bool) {
    titleField = NSTextField(labelWithString: title)
    well = SymbolWell(symbol: symbol)
    chevron = showsChevron ? NSImageView() : nil
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    titleField.font = .systemFont(ofSize: NSFont.systemFontSize)
    titleField.lineBreakMode = .byTruncatingTail
    titleField.setContentHuggingPriority(.required, for: .horizontal)
    titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    detailField.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
    detailField.textColor = .secondaryLabelColor
    detailField.lineBreakMode = .byTruncatingTail
    detailField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let markConfig = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
    let markImage = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
      .withSymbolConfiguration(markConfig)
    markImage?.isTemplate = true
    mark.image = markImage
    mark.contentTintColor = .labelColor
    mark.imageScaling = .scaleProportionallyDown
    mark.translatesAutoresizingMaskIntoConstraints = false
    let markBox = NSView()
    markBox.translatesAutoresizingMaskIntoConstraints = false
    markBox.addSubview(mark)
    NSLayoutConstraint.activate([
      markBox.widthAnchor.constraint(equalToConstant: 16),
      markBox.heightAnchor.constraint(equalToConstant: 16),
      mark.centerXAnchor.constraint(equalTo: markBox.centerXAnchor),
      mark.centerYAnchor.constraint(equalTo: markBox.centerYAnchor),
      mark.widthAnchor.constraint(equalToConstant: 12),
      mark.heightAnchor.constraint(equalToConstant: 12),
    ])

    var views: [NSView] = [markBox, well, titleField, detailField]
    if let chevron {
      var symbol = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
      symbol = symbol?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
      symbol?.isTemplate = true
      chevron.image = symbol
      chevron.contentTintColor = .secondaryLabelColor
      chevron.frame = NSRect(x: 0, y: 0, width: 12, height: 12)
      let box = NSView()
      box.translatesAutoresizingMaskIntoConstraints = false
      box.addSubview(chevron)
      NSLayoutConstraint.activate([
        box.widthAnchor.constraint(equalToConstant: 12),
        box.heightAnchor.constraint(equalToConstant: 12),
      ])
      let spacer = NSView()
      spacer.translatesAutoresizingMaskIntoConstraints = false
      spacer.setContentHuggingPriority(.init(1), for: .horizontal)
      views.append(spacer)
      views.append(box)
    }
    let row = NSStackView(views: views)
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 8
    row.detachesHiddenViews = true
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: MenuLayout.content),
      heightAnchor.constraint(equalToConstant: 30),
      row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
      row.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    show(selected: false, detail: "", hoursOpen: false)
  }

  required init?(coder: NSCoder) {
    titleField = NSTextField(labelWithString: "")
    well = SymbolWell(symbol: "circle")
    chevron = nil
    super.init(coder: coder)
  }

  func show(selected: Bool, detail: String, hoursOpen: Bool) {
    self.selected = selected
    mark.isHidden = !selected
    let shown = detail.trimmingCharacters(in: .whitespacesAndNewlines)
    detailField.isHidden = shown.isEmpty
    detailField.stringValue = shown
    chevron?.frameCenterRotation = hoursOpen ? -90 : 0
    var label = "\(titleField.stringValue), \(selected ? "selected" : "not selected")"
    if !shown.isEmpty {
      label += ", \(shown)"
    }
    setAccessibilityLabel(label)
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard selected else { return }
    NSColor.labelColor.withAlphaComponent(0.08).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 6, yRadius: 6).fill()
  }

  override func menuClick() {
    onClick()
  }

  override func accessibilityPerformPress() -> Bool {
    onClick()
    return true
  }
}

// Renders a MenuSnapshot and emits intents. Title and warmth slider, then
// Schedule, Max, and Appearance, each of which opens and closes.
@MainActor
final class MenuPanel: NSView {
  var onIntent: @MainActor (MenuIntent) -> Void = { _ in }

  private let currentSlider = ReleaseSlider(value: 0, minValue: 0, maxValue: 100, target: nil, action: nil)
  private let currentValue = NSTextField(labelWithString: "0%")
  private let message = NSTextField(wrappingLabelWithString: "")
  private let offRow: ScheduleRow
  private let customRow: ScheduleRow
  private let sunsetRow: ScheduleRow
  private let turnOnPicker = NSDatePicker()
  private let turnOffPicker = NSDatePicker()
  private let maxSlider = ReleaseSlider(value: 50, minValue: 1, maxValue: 100, target: nil, action: nil)
  private let maxValue = NSTextField(labelWithString: "—")
  private let proBadge = ProBadge(frame: .zero)
  private let scheduleHeader: SectionHeader
  private let scheduleBody = NSStackView()
  private let scheduleDisclosure: DisclosureBody
  private let customHoursBody = NSStackView()
  private let customHoursDisclosure: DisclosureBody
  private let rampHeader: SectionHeader
  private let rampBody = NSStackView()
  private let rampDisclosure: DisclosureBody
  private let fullName = NSTextField(labelWithString: "Full at")
  private let fullPicker = NSDatePicker()
  private let appearanceHeader: SectionHeader
  private let appearanceBody = NSStackView()
  private let appearanceDisclosure: DisclosureBody
  private let darkButton = MenuActionButton(title: "", target: nil, action: nil)
  private let toneButton = MenuActionButton(title: "", target: nil, action: nil)
  private var snapshot = MenuSnapshot.unavailable
  private var rendering = false
  private var stack: NSStackView?
  private var customHoursOpen = false
  private var dragStartMax: Int?
  private var dragPeak: Int?

  override init(frame frameRect: NSRect) {
    offRow = ScheduleRow(title: "Off", symbol: "sun.max", showsChevron: false)
    customRow = ScheduleRow(title: "Custom", symbol: "clock", showsChevron: true)
    sunsetRow = ScheduleRow(title: "Sunset to Sunrise", symbol: "sun.horizon", showsChevron: false)
    scheduleHeader = SectionHeader(title: "Schedule", badge: nil)
    rampHeader = SectionHeader(title: "Max", badge: proBadge, value: maxValue)
    appearanceHeader = SectionHeader(title: "Appearance", badge: nil)
    scheduleDisclosure = DisclosureBody(content: scheduleBody)
    customHoursDisclosure = DisclosureBody(content: customHoursBody)
    rampDisclosure = DisclosureBody(content: rampBody)
    appearanceDisclosure = DisclosureBody(content: appearanceBody)
    super.init(frame: NSRect(x: 0, y: 0, width: MenuLayout.width, height: 280))
    wire()
    assemble()
  }

  required init?(coder: NSCoder) {
    offRow = ScheduleRow(title: "Off", symbol: "sun.max", showsChevron: false)
    customRow = ScheduleRow(title: "Custom", symbol: "clock", showsChevron: true)
    sunsetRow = ScheduleRow(title: "Sunset to Sunrise", symbol: "sun.horizon", showsChevron: false)
    scheduleHeader = SectionHeader(title: "Schedule", badge: nil)
    rampHeader = SectionHeader(title: "Max", badge: proBadge, value: maxValue)
    appearanceHeader = SectionHeader(title: "Appearance", badge: nil)
    scheduleDisclosure = DisclosureBody(content: scheduleBody)
    customHoursDisclosure = DisclosureBody(content: customHoursBody)
    rampDisclosure = DisclosureBody(content: rampBody)
    appearanceDisclosure = DisclosureBody(content: appearanceBody)
    super.init(coder: coder)
  }

  func render(_ snapshot: MenuSnapshot) {
    rendering = true
    defer {
      fit()
      rendering = false
    }
    self.snapshot = snapshot
    applyHourCycle()
    let fill = barFillColor(barTint())
    currentSlider.barFill = fill
    maxSlider.barFill = fill
    showWarmth(snapshot.warmth)
    showSchedule(snapshot)
    showRamp(snapshot)
    showAppearance(snapshot)
    syncSection(scheduleHeader, body: scheduleDisclosure, collapsed: snapshot.collapsed.contains(.schedule))
    syncSection(rampHeader, body: rampDisclosure, collapsed: snapshot.collapsed.contains(.ramp))
    syncSection(appearanceHeader, body: appearanceDisclosure, collapsed: snapshot.collapsed.contains(.appearance))
  }

  private func wire() {
    currentSlider.target = self
    currentSlider.action = #selector(currentChanged(_:))
    currentSlider.isContinuous = true
    currentSlider.commitsOnRelease = false
    currentSlider.setAccessibilityLabel("Color temperature")

    maxSlider.target = self
    maxSlider.action = #selector(maxChanged(_:))
    maxSlider.isContinuous = true
    maxSlider.commitsOnRelease = true
    maxSlider.setAccessibilityLabel("Max")

    configureClock(fullPicker, label: "Full at", action: #selector(fullAtChanged(_:)))
    configureClock(turnOnPicker, label: "Turn On", action: #selector(customHoursChanged(_:)))
    configureClock(turnOffPicker, label: "Turn Off", action: #selector(customHoursChanged(_:)))

    darkButton.target = self
    darkButton.action = #selector(darkClicked(_:))
    toneButton.target = self
    toneButton.action = #selector(toneClicked(_:))
    styleAppearanceButton(darkButton)
    styleAppearanceButton(toneButton)

    offRow.onClick = { [weak self] in self?.choose(.off) }
    customRow.onClick = { [weak self] in self?.choose(.custom) }
    sunsetRow.onClick = { [weak self] in self?.choose(.sunsetToSunrise) }
    scheduleHeader.onToggle = { [weak self] in
      self?.onIntent(.toggle(.schedule))
    }
    rampHeader.onToggle = { [weak self] in
      self?.onIntent(.toggle(.ramp))
    }
    appearanceHeader.onToggle = { [weak self] in
      self?.onIntent(.toggle(.appearance))
    }
  }

  private func assemble() {
    let nightTitle = sectionLabel("Night Shift")
    message.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    message.textColor = .secondaryLabelColor
    message.preferredMaxLayoutWidth = MenuLayout.content
    message.maximumNumberOfLines = 3
    message.isHidden = true
    let titleRow = titleValueRow(title: nightTitle, value: currentValue)
    let currentRow = colorTemperatureRow(slider: currentSlider)

    fillStack(scheduleBody, views: [offRow, customRow, customHoursDisclosure, sunsetRow], spacing: 0)
    scheduleBody.edgeInsets = NSEdgeInsets(top: 2, left: 0, bottom: 0, right: 0)
    let turnOn = clockRow(title: "Turn On", picker: turnOnPicker)
    let turnOff = clockRow(title: "Turn Off", picker: turnOffPicker)
    fillStack(customHoursBody, views: [turnOn, turnOff], spacing: 4)
    customHoursBody.edgeInsets = NSEdgeInsets(top: 2, left: 36, bottom: 4, right: 0)
    let night = verticalStack(
      [titleRow, message, currentRow, scheduleHeader, scheduleDisclosure],
      spacing: 8
    )
    night.setCustomSpacing(10, after: currentRow)
    night.setCustomSpacing(0, after: scheduleHeader)

    maxSlider.widthAnchor.constraint(equalToConstant: MenuLayout.content).isActive = true
    fullName.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    fullName.setContentHuggingPriority(.required, for: .horizontal)
    let fullRow = NSStackView(views: [fullName, fullPicker])
    fullRow.orientation = .horizontal
    fullRow.alignment = .centerY
    fullRow.spacing = 8
    fullRow.translatesAutoresizingMaskIntoConstraints = false
    fullRow.widthAnchor.constraint(equalToConstant: MenuLayout.content).isActive = true
    fillStack(rampBody, views: [maxSlider, fullRow], spacing: 8)
    rampBody.edgeInsets = NSEdgeInsets(top: 8, left: 0, bottom: 2, right: 0)
    rampBody.setCustomSpacing(10, after: maxSlider)
    let ramp = verticalStack([rampHeader, rampDisclosure], spacing: 0)

    fillStack(appearanceBody, views: [darkButton, toneButton], spacing: 6)
    appearanceBody.edgeInsets = NSEdgeInsets(top: 4, left: 0, bottom: 0, right: 0)
    let appearance = verticalStack([appearanceHeader, appearanceDisclosure], spacing: 0)

    let hairlineA = MenuHairline(frame: .zero)
    let hairlineB = MenuHairline(frame: .zero)
    for line in [hairlineA, hairlineB] {
      line.widthAnchor.constraint(equalToConstant: MenuLayout.content).isActive = true
      line.heightAnchor.constraint(equalToConstant: 1).isActive = true
    }
    let stack = verticalStack([night, hairlineA, ramp, hairlineB, appearance], spacing: 10)
    stack.edgeInsets = NSEdgeInsets(top: 10, left: MenuLayout.margin, bottom: 4, right: MenuLayout.margin)
    self.stack = stack
    addSubview(stack)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: MenuLayout.width),
      stack.leadingAnchor.constraint(equalTo: leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor),
      stack.topAnchor.constraint(equalTo: topAnchor),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  private func showWarmth(_ reading: WarmthReading) {
    let state = sliderState(for: reading)
    currentSlider.isEnabled = state.isEnabled
    // A live drag owns the bead and the title percent until release.
    guard dragStartMax == nil else { return }
    switch reading {
    case .on(let warmth):
      currentValue.stringValue = "\(warmth.percent)%"
      message.isHidden = true
    case .off:
      currentValue.stringValue = "Off"
      message.isHidden = true
    case .unreadable, .unavailable:
      currentValue.stringValue = "—"
      message.stringValue = menuTitle(for: reading)
      message.isHidden = false
    }
    if let value = state.value, currentSlider.integerValue != value {
      currentSlider.integerValue = value
    }
  }

  private func showSchedule(_ snapshot: MenuSnapshot) {
    if snapshot.schedule != .custom {
      customHoursOpen = false
    }
    let hoursOpen = customHoursOpen && snapshot.schedule == .custom
    offRow.show(selected: snapshot.schedule == .off, detail: "", hoursOpen: false)
    customRow.show(
      selected: snapshot.schedule == .custom,
      detail: hoursDetail(snapshot.customHours),
      hoursOpen: hoursOpen
    )
    sunsetRow.show(selected: snapshot.schedule == .sunsetToSunrise, detail: "", hoursOpen: false)
    showClock(turnOnPicker, minute: snapshot.customHours?.from ?? 22 * 60)
    showClock(turnOffPicker, minute: snapshot.customHours?.to ?? 7 * 60)
    syncCustomHours(open: hoursOpen)
  }

  private func showRamp(_ snapshot: MenuSnapshot) {
    let controls = rampControls(licensed: snapshot.rampLicensed, schedule: snapshot.schedule)
    proBadge.isHidden = !controls.showsPro
    let display = maxSliderDisplay(saved: snapshot.maxPercent, warmth: snapshot.warmth)
    maxSlider.isEnabled = controls.maxEnabled
    maxSlider.alphaValue = controls.maxEnabled ? 1 : 0.4
    if dragPeak == nil {
      if maxSlider.integerValue != display.value {
        maxSlider.integerValue = display.value
      }
      maxValue.stringValue = display.text
    }
    maxValue.textColor = controls.maxEnabled ? .labelColor : .tertiaryLabelColor

    fullPicker.isEnabled = controls.fullAtEnabled
    fullPicker.alphaValue = controls.fullAtEnabled ? 1 : 0.4
    fullName.textColor = controls.fullAtEnabled ? .secondaryLabelColor : .tertiaryLabelColor
    let shown = snapshot.fullAtMinute ?? minute(of: Date())
    if minute(of: fullPicker.dateValue) != shown, let date = date(minute: shown) {
      fullPicker.dateValue = date
    }
  }

  private func showAppearance(_ snapshot: MenuSnapshot) {
    styleCheck(darkButton, title: "Dark mode", symbol: "circle.lefthalf.filled", on: snapshot.darkModeOn)
    if let tone = snapshot.trueTone {
      if toneButton.superview == nil {
        appearanceBody.addArrangedSubview(toneButton)
      }
      toneButton.isHidden = false
      styleCheck(toneButton, title: "True Tone", symbol: "lightspectrum.horizontal", on: tone)
    } else {
      toneButton.isHidden = true
      toneButton.removeFromSuperview()
    }
  }

  private func fit() {
    // The stack's fitting size includes the section insets. The panel frame
    // is what the menu item uses as its height.
    let measured = stack ?? self
    measured.layoutSubtreeIfNeeded()
    var size = measured.fittingSize
    if size.width < MenuLayout.width {
      size.width = MenuLayout.width
    }
    if size.height < 40 {
      size.height = 240
    }
    frame = NSRect(origin: .zero, size: size)
  }

  private func relayoutMenu() {
    fit()
    enclosingMenuItem?.menu?.update()
  }

  private func syncSection(_ header: SectionHeader, body: DisclosureBody, collapsed: Bool) {
    let toggled = header.isCollapsed != collapsed
    header.setCollapsed(collapsed)
    body.setCollapsed(collapsed, animated: toggled && window != nil) { [weak self] in
      self?.relayoutMenu()
    }
  }

  private func syncCustomHours(open: Bool) {
    let collapsed = !open
    let toggled = customHoursDisclosure.isCollapsed != collapsed
    customHoursDisclosure.setCollapsed(collapsed, animated: toggled && window != nil) { [weak self] in
      self?.followScheduleHeight()
    }
  }

  private func followScheduleHeight() {
    scheduleDisclosure.fitToContent()
    relayoutMenu()
  }

  private func sectionLabel(_ title: String) -> NSTextField {
    let label = NSTextField(labelWithString: title)
    label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    label.textColor = .labelColor
    return label
  }

  private func styleAppearanceButton(_ button: NSButton) {
    button.bezelStyle = .recessed
    button.isBordered = false
    button.setButtonType(.momentaryChange)
    button.imagePosition = .imageLeading
    button.alignment = .left
    button.font = .systemFont(ofSize: NSFont.systemFontSize)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.widthAnchor.constraint(equalToConstant: MenuLayout.content).isActive = true
  }

  private func styleCheck(_ button: NSButton, title: String, symbol: String, on: Bool) {
    let color: NSColor = on ? .controlAccentColor : .labelColor
    let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
    let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
      .withSymbolConfiguration(config)
    image?.isTemplate = true
    button.image = image
    button.imagePosition = .imageLeading
    button.contentTintColor = color
    button.attributedTitle = NSAttributedString(
      string: "  \(title)",
      attributes: [
        .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        .foregroundColor: color,
      ]
    )
  }

  // [Night Shift] ........ [64%]
  private func titleValueRow(title: NSTextField, value: NSTextField) -> NSStackView {
    title.setContentHuggingPriority(.defaultLow, for: .horizontal)
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    value.textColor = .secondaryLabelColor
    value.alignment = .right
    value.setContentHuggingPriority(.required, for: .horizontal)
    let row = NSStackView(views: [title, value])
    row.orientation = .horizontal
    row.alignment = .firstBaseline
    row.distribution = .fill
    row.translatesAutoresizingMaskIntoConstraints = false
    row.widthAnchor.constraint(equalToConstant: MenuLayout.content).isActive = true
    return row
  }

  // Less Warm and More Warm sit under the system slider. The icons are the
  // day sun and the sun on the horizon. The knob stays the system slider.
  private func colorTemperatureRow(slider: NSSlider) -> NSView {
    let lessIcon = symbolIcon("sun.max")
    let moreIcon = symbolIcon("sun.horizon.fill")
    lessIcon.setContentHuggingPriority(.required, for: .horizontal)
    moreIcon.setContentHuggingPriority(.required, for: .horizontal)
    slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
    slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    let track = NSStackView(views: [lessIcon, slider, moreIcon])
    track.orientation = .horizontal
    track.alignment = .centerY
    track.distribution = .fill
    track.spacing = 8
    track.translatesAutoresizingMaskIntoConstraints = false

    let less = NSTextField(labelWithString: "Less Warm")
    less.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    less.textColor = .secondaryLabelColor
    let more = NSTextField(labelWithString: "More Warm")
    more.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    more.textColor = .secondaryLabelColor
    more.alignment = .right
    let under = NSStackView(views: [less, more])
    under.orientation = .horizontal
    under.distribution = .fillEqually
    under.alignment = .firstBaseline
    under.spacing = 8
    under.translatesAutoresizingMaskIntoConstraints = false

    let column = NSView()
    column.translatesAutoresizingMaskIntoConstraints = false
    column.addSubview(track)
    column.addSubview(under)
    NSLayoutConstraint.activate([
      column.widthAnchor.constraint(equalToConstant: MenuLayout.content),
      track.leadingAnchor.constraint(equalTo: column.leadingAnchor),
      track.trailingAnchor.constraint(equalTo: column.trailingAnchor),
      track.topAnchor.constraint(equalTo: column.topAnchor),
      under.leadingAnchor.constraint(equalTo: slider.leadingAnchor),
      under.trailingAnchor.constraint(equalTo: slider.trailingAnchor),
      under.topAnchor.constraint(equalTo: track.bottomAnchor, constant: 2),
      under.bottomAnchor.constraint(equalTo: column.bottomAnchor),
    ])
    return column
  }

  private func symbolIcon(_ name: String) -> NSImageView {
    let view = NSImageView()
    let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
    let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(config)
    image?.isTemplate = true
    view.image = image
    view.contentTintColor = .secondaryLabelColor
    view.imageScaling = .scaleProportionallyDown
    view.translatesAutoresizingMaskIntoConstraints = false
    view.setAccessibilityElement(false)
    NSLayoutConstraint.activate([
      view.widthAnchor.constraint(equalToConstant: 18),
      view.heightAnchor.constraint(equalToConstant: 18),
    ])
    return view
  }

  private func clockRow(title: String, picker: NSDatePicker) -> NSStackView {
    let label = NSTextField(labelWithString: title)
    label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    label.setContentHuggingPriority(.required, for: .horizontal)
    let row = NSStackView(views: [label, picker])
    row.orientation = .horizontal
    row.alignment = .centerY
    row.spacing = 8
    row.translatesAutoresizingMaskIntoConstraints = false
    return row
  }

  private func configureClock(_ picker: NSDatePicker, label: String, action: Selector) {
    picker.datePickerStyle = .textFieldAndStepper
    picker.datePickerElements = .hourMinute
    picker.datePickerMode = .single
    picker.isBezeled = true
    picker.calendar = menuCalendar()
    picker.timeZone = .current
    picker.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    picker.target = self
    picker.action = action
    picker.setAccessibilityLabel(label)
  }

  private func applyHourCycle() {
    let locale = Locale(identifier: hourCycleIs24() ? "en_GB" : "en_US_POSIX")
    fullPicker.locale = locale
    turnOnPicker.locale = locale
    turnOffPicker.locale = locale
  }

  private func showClock(_ picker: NSDatePicker, minute value: Int) {
    guard minute(of: picker.dateValue) != value, let date = date(minute: value) else { return }
    picker.dateValue = date
  }

  private func hoursDetail(_ hours: CustomHours?) -> String {
    guard let hours else { return "" }
    let from = clockString(Int32(hours.from)) ?? ""
    let to = clockString(Int32(hours.to)) ?? ""
    guard !from.isEmpty, !to.isEmpty else { return "" }
    return "\(from) – \(to)"
  }

  private func verticalStack(_ views: [NSView], spacing: CGFloat) -> NSStackView {
    let stack = NSStackView(views: views)
    styleStack(stack, spacing: spacing)
    return stack
  }

  private func fillStack(_ stack: NSStackView, views: [NSView], spacing: CGFloat) {
    styleStack(stack, spacing: spacing)
    for view in views {
      stack.addArrangedSubview(view)
    }
  }

  private func styleStack(_ stack: NSStackView, spacing: CGFloat) {
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    stack.detachesHiddenViews = true
    stack.translatesAutoresizingMaskIntoConstraints = false
  }

  @objc private func currentChanged(_ sender: NSSlider) {
    guard let slider = sender as? ReleaseSlider else { return }
    let value = slider.snapToMid()
    currentValue.stringValue = "\(value)%"
    guard !rendering, slider.shouldCommit, let warmth = Warmth(value) else { return }
    let enabled = rampControls(licensed: snapshot.rampLicensed, schedule: snapshot.schedule).maxEnabled
    if slider.isSettling {
      let raised = raisedMax(for: value, enabled: enabled)
      dragStartMax = nil
      dragPeak = nil
      onIntent(.setWarmth(warmth))
      if let raised {
        onIntent(.setMax(raised))
      }
      return
    }
    if enabled {
      previewRaisedMax(value)
    }
    onIntent(.stageWarmth(warmth))
  }

  // The screen can follow the bead. Max is only written on release, because a
  // committed max write waits for the mouse button to come up.
  private func previewRaisedMax(_ warmth: Int) {
    if dragStartMax == nil {
      let display = maxSliderDisplay(saved: snapshot.maxPercent, warmth: snapshot.warmth)
      dragStartMax = display.value
      dragPeak = display.value
    }
    let peak = maxFollowingWarmth(max: dragPeak ?? warmth, warmth: warmth)
    guard let dragPeak, peak != dragPeak else { return }
    self.dragPeak = peak
    rendering = true
    maxSlider.integerValue = peak
    rendering = false
    maxValue.stringValue = "\(peak)%"
    maxValue.textColor = .labelColor
  }

  private func raisedMax(for warmth: Int, enabled: Bool) -> Int? {
    guard enabled else { return nil }
    let start: Int
    let peak: Int
    if let dragStartMax, let dragPeak {
      start = dragStartMax
      peak = maxFollowingWarmth(max: dragPeak, warmth: warmth)
    } else {
      let display = maxSliderDisplay(saved: snapshot.maxPercent, warmth: snapshot.warmth)
      start = display.value
      peak = maxFollowingWarmth(max: display.value, warmth: warmth)
    }
    return peak > start ? peak : nil
  }

  private func choose(_ mode: ScheduleMode) {
    guard !rendering else { return }
    if mode == .custom, snapshot.schedule == .custom {
      customHoursOpen.toggle()
      render(snapshot)
      return
    }
    customHoursOpen = mode == .custom
    onIntent(.setSchedule(mode))
  }

  @objc private func maxChanged(_ sender: NSSlider) {
    guard let slider = sender as? ReleaseSlider else { return }
    let value = slider.snapToMid()
    maxValue.stringValue = "\(value)%"
    guard !rendering, slider.shouldCommit else { return }
    let controls = rampControls(licensed: snapshot.rampLicensed, schedule: snapshot.schedule)
    guard controls.maxEnabled else { return }
    onIntent(.setMax(value))
  }

  @objc private func fullAtChanged(_ sender: NSDatePicker) {
    guard !rendering else { return }
    onIntent(.setFullAt(minute(of: sender.dateValue)))
  }

  @objc private func customHoursChanged(_ sender: NSDatePicker) {
    guard sender === turnOnPicker || sender === turnOffPicker else { return }
    commitCustomHours()
  }

  private func commitCustomHours() {
    guard !rendering else { return }
    onIntent(.setCustomHours(from: minute(of: turnOnPicker.dateValue), to: minute(of: turnOffPicker.dateValue)))
  }

  @objc private func darkClicked(_ sender: NSButton) {
    guard !rendering else { return }
    onIntent(.setDarkMode(!snapshot.darkModeOn))
  }

  @objc private func toneClicked(_ sender: NSButton) {
    guard !rendering, let tone = snapshot.trueTone else { return }
    onIntent(.setTrueTone(!tone))
  }
}
