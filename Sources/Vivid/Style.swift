import Synchronization

/// Terminal underline variant.
public enum UnderlineStyle: Sendable, Equatable, Hashable {
  case none
  case single
  case double
  case curly
  case dotted
  case dashed

  var sequence: String {
    switch self {
    case .none: ""
    case .single: "\u{1B}[4m"
    case .double: "\u{1B}[4:2m"
    case .curly: "\u{1B}[4:3m"
    case .dotted: "\u{1B}[4:4m"
    case .dashed: "\u{1B}[4:5m"
    }
  }
}

/// The set of border edges that will be drawn.
public struct BorderSides: Sendable, Equatable, Hashable {
  public var top: Bool
  public var right: Bool
  public var bottom: Bool
  public var left: Bool

  public init(top: Bool = false, right: Bool = false, bottom: Bool = false, left: Bool = false) {
    self.top = top
    self.right = right
    self.bottom = bottom
    self.left = left
  }

  /// Reports whether at least one edge is drawn.
  public var any: Bool {
    top || right || bottom || left
  }
}

/// Immutable ANSI/SGR styling and box-model layout for terminal strings.
///
/// Modifier methods return a new `Style`; nothing is mutated in place. When rendering with
/// `ColorProfile.none`, or when no colors or attributes are set, output is plain text.
public struct Style: Sendable, Equatable, Hashable {
  public var foregroundColor: Color?
  public var backgroundColor: Color?
  public var isBold: Bool
  public var isItalic: Bool
  public var isUnderline: Bool
  public var underlineVariant: UnderlineStyle
  public var underlineColorValue: Color?
  public var isDim: Bool
  public var isStrikethrough: Bool
  public var isReverse: Bool
  public var isBlink: Bool
  public var hyperlinkURL: String?
  public var paddingInsets: Insets
  public var marginInsets: Insets
  public var marginBackgroundColor: Color?
  public var widthCells: Int?
  public var heightLines: Int?
  public var maxWidthCells: Int?
  public var maxHeightLines: Int?
  public var horizontalAlignment: HorizontalAlignment
  public var verticalAlignmentValue: VerticalAlignment
  public var isInline: Bool
  public var tabWidthSpaces: Int?
  public var borderStyleValue: Border?
  public var borderForegroundColor: Color?
  public var borderBackgroundColor: Color?
  public var borderForegroundBlendColors: [Color]?
  public var borderForegroundBlendOffsetValue: Int
  public var borderTop: Bool
  public var borderRight: Bool
  public var borderBottom: Bool
  public var borderLeft: Bool
  private var textTransform: TextTransform?

  public init() {
    self.foregroundColor = nil
    self.backgroundColor = nil
    self.isBold = false
    self.isItalic = false
    self.isUnderline = false
    self.underlineVariant = .single
    self.underlineColorValue = nil
    self.isDim = false
    self.isStrikethrough = false
    self.isReverse = false
    self.isBlink = false
    self.hyperlinkURL = nil
    self.paddingInsets = .zero
    self.marginInsets = .zero
    self.marginBackgroundColor = nil
    self.widthCells = nil
    self.heightLines = nil
    self.maxWidthCells = nil
    self.maxHeightLines = nil
    self.horizontalAlignment = .left
    self.verticalAlignmentValue = .top
    self.isInline = false
    self.tabWidthSpaces = 4
    self.borderStyleValue = nil
    self.borderForegroundColor = nil
    self.borderBackgroundColor = nil
    self.borderForegroundBlendColors = nil
    self.borderForegroundBlendOffsetValue = 0
    self.borderTop = true
    self.borderRight = true
    self.borderBottom = true
    self.borderLeft = true
    self.textTransform = nil
  }

  // MARK: - Fluent Modifiers

  public func fg(_ color: Color) -> Style {
    var copy = self
    copy.foregroundColor = color
    return copy
  }

  public func foreground(_ color: Color) -> Style {
    fg(color)
  }

  public func bg(_ color: Color) -> Style {
    var copy = self
    copy.backgroundColor = color
    return copy
  }

  public func background(_ color: Color) -> Style {
    bg(color)
  }

  public func bold(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isBold = enabled
    return copy
  }

  public func italic(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isItalic = enabled
    return copy
  }

  public func underline(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isUnderline = enabled
    return copy
  }

  public func underlineStyle(_ style: UnderlineStyle) -> Style {
    var copy = self
    copy.underlineVariant = style
    copy.isUnderline = style != .none
    return copy
  }

  public func underlineColor(_ color: Color?) -> Style {
    var copy = self
    copy.underlineColorValue = color
    return copy
  }

  public func dim(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isDim = enabled
    return copy
  }

  public func strikethrough(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isStrikethrough = enabled
    return copy
  }

  public func reverse(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isReverse = enabled
    return copy
  }

  public func blink(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isBlink = enabled
    return copy
  }

  public func hyperlink(_ url: String?) -> Style {
    var copy = self
    copy.hyperlinkURL = url
    return copy
  }

  public func padding(_ amount: Int) -> Style {
    var copy = self
    copy.paddingInsets = .all(amount)
    return copy
  }

  public func padding(_ insets: Insets) -> Style {
    var copy = self
    copy.paddingInsets = insets
    return copy
  }

  public func margin(_ amount: Int) -> Style {
    var copy = self
    copy.marginInsets = .all(amount)
    return copy
  }

  public func margin(_ insets: Insets) -> Style {
    var copy = self
    copy.marginInsets = insets
    return copy
  }

  public func marginBackground(_ color: Color?) -> Style {
    var copy = self
    copy.marginBackgroundColor = color
    return copy
  }

  public func width(_ cells: Int?) -> Style {
    var copy = self
    copy.widthCells = cells
    return copy
  }

  public func height(_ lines: Int?) -> Style {
    var copy = self
    copy.heightLines = lines
    return copy
  }

  public func maxWidth(_ cells: Int?) -> Style {
    var copy = self
    copy.maxWidthCells = cells
    return copy
  }

  public func maxHeight(_ lines: Int?) -> Style {
    var copy = self
    copy.maxHeightLines = lines
    return copy
  }

  public func alignment(_ value: HorizontalAlignment) -> Style {
    var copy = self
    copy.horizontalAlignment = value
    return copy
  }

  public func verticalAlignment(_ value: VerticalAlignment) -> Style {
    var copy = self
    copy.verticalAlignmentValue = value
    return copy
  }

  public func inline(_ enabled: Bool = true) -> Style {
    var copy = self
    copy.isInline = enabled
    return copy
  }

  public func tabWidth(_ spaces: Int?) -> Style {
    var copy = self
    copy.tabWidthSpaces = spaces
    return copy
  }

  public func border(_ value: Border?) -> Style {
    var copy = self
    copy.borderStyleValue = value
    copy.borderTop = true
    copy.borderRight = true
    copy.borderBottom = true
    copy.borderLeft = true
    return copy
  }

  public func borderEdges(top: Bool, right: Bool, bottom: Bool, left: Bool) -> Style {
    var copy = self
    copy.borderTop = top
    copy.borderRight = right
    copy.borderBottom = bottom
    copy.borderLeft = left
    return copy
  }

  public func borderTop(_ enabled: Bool) -> Style {
    var copy = self
    copy.borderTop = enabled
    return copy
  }

  public func borderRight(_ enabled: Bool) -> Style {
    var copy = self
    copy.borderRight = enabled
    return copy
  }

  public func borderBottom(_ enabled: Bool) -> Style {
    var copy = self
    copy.borderBottom = enabled
    return copy
  }

  public func borderLeft(_ enabled: Bool) -> Style {
    var copy = self
    copy.borderLeft = enabled
    return copy
  }

  public func borderForeground(_ color: Color?) -> Style {
    var copy = self
    copy.borderForegroundColor = color
    return copy
  }

  public func borderForegroundBlend(_ stops: [Color], offset: Int = 0) -> Style {
    var copy = self
    copy.borderForegroundBlendColors = stops.isEmpty ? nil : stops
    copy.borderForegroundBlendOffsetValue = offset
    return copy
  }

  public func borderBackground(_ color: Color?) -> Style {
    var copy = self
    copy.borderBackgroundColor = color
    return copy
  }

  /// Applies a text transformation prior to styling and box layout.
  public func transform(_ fn: @escaping @Sendable (String) -> String) -> Style {
    var copy = self
    copy.textTransform = TextTransform(fn)
    return copy
  }

  // MARK: - Rendering

  /// Renders `text` with this style and returns the resulting string.
  public func render(_ text: String, profile: ColorProfile = Terminal.colorProfile()) -> String {
    let transformed = textTransform?.apply(text) ?? text
    if needsBox(for: transformed) {
      return Frame.render(style: self, text: transformed, profile: profile)
    }

    var out = ""
    renderUntransformed(transformed, to: &out, profile: profile)
    return out
  }

  /// Writes `text` to `output` with this style applied to every line.
  public func render(
    _ text: String,
    to output: inout some TextOutputStream,
    profile: ColorProfile = Terminal.colorProfile()
  ) {
    let transformed = textTransform?.apply(text) ?? text
    renderUntransformed(transformed, to: &output, profile: profile)
  }

  private func renderUntransformed(
    _ text: String,
    to output: inout some TextOutputStream,
    profile: ColorProfile
  ) {
    if needsBox(for: text) {
      output.write(Frame.render(style: self, text: text, profile: profile))
      return
    }

    var first = true
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
      if !first {
        output.write("\n")
      }
      first = false
      writeSGR(String(line), to: &output, profile: profile)
    }
  }

  /// Writes one run of `text` wrapped in this style's SGR sequences and OSC 8 hyperlink.
  /// Layout properties are ignored here; `Frame.render` applies them around this call.
  public func writeSGR(
    _ text: String,
    to output: inout some TextOutputStream,
    profile: ColorProfile
  ) {
    guard profile != .none, hasSGR else {
      output.write(text)
      return
    }

    if let url = hyperlinkURL {
      output.write("\u{1B}]8;;\(url)\u{1B}\\")
    }

    let wroteAttributes = writeAttributes(to: &output)
    let wroteColors = writeColors(to: &output, profile: profile)

    output.write(text)
    if wroteAttributes || wroteColors {
      output.write(ANSI.reset)
    }

    if hyperlinkURL != nil {
      output.write("\u{1B}]8;;\u{1B}\\")
    }
  }

  // MARK: - Queries

  public var hasSGR: Bool {
    hyperlinkURL != nil || hasColor || hasAttribute
  }

  var hasColor: Bool {
    foregroundColor != nil || backgroundColor != nil || underlineColorValue != nil
  }

  var hasAttribute: Bool {
    isBold || isItalic || isUnderline || isDim || isStrikethrough || isReverse || isBlink
  }

  public var borderSides: BorderSides {
    guard borderStyleValue != nil else { return BorderSides() }
    return BorderSides(
      top: borderTop,
      right: borderRight,
      bottom: borderBottom,
      left: borderLeft
    )
  }

  var borderGlyphStyle: Style {
    var style = Style()
    style.foregroundColor = borderForegroundColor
    style.backgroundColor = borderBackgroundColor
    return style
  }

  var whitespaceStyle: Style {
    var style = Style()
    style.backgroundColor = backgroundColor
    style.isReverse = isReverse
    return style
  }

  public var horizontalBorderSize: Int {
    guard let border = borderStyleValue else { return 0 }
    let sides = borderSides
    let left = sides.left ? utf8DisplayWidth(borderGlyph(border.left)) : 0
    let right = sides.right ? utf8DisplayWidth(borderGlyph(border.right)) : 0
    return left + right
  }

  public var verticalBorderSize: Int {
    let sides = borderSides
    return (sides.top ? 1 : 0) + (sides.bottom ? 1 : 0)
  }

  public var blockWidth: Int? {
    guard let widthCells else { return nil }
    return max(0, widthCells - horizontalBorderSize)
  }

  public var contentWidth: Int? {
    guard let block = blockWidth else { return nil }
    let content = max(0, block - paddingInsets.horizontal)
    return content == 0 ? nil : content
  }

  private func writeAttributes(to output: inout some TextOutputStream) -> Bool {
    var wrote = false
    if isBold {
      output.write("\u{1B}[1m")
      wrote = true
    }
    if isDim {
      output.write("\u{1B}[2m")
      wrote = true
    }
    if isItalic {
      output.write("\u{1B}[3m")
      wrote = true
    }
    if isUnderline {
      let seq = underlineVariant.sequence
      output.write(seq)
      wrote = true
    }
    if isStrikethrough {
      output.write("\u{1B}[9m")
      wrote = true
    }
    if isReverse {
      output.write("\u{1B}[7m")
      wrote = true
    }
    if isBlink {
      output.write("\u{1B}[5m")
      wrote = true
    }
    return wrote
  }

  private func writeColors(to output: inout some TextOutputStream, profile: ColorProfile) -> Bool {
    var wrote = false
    if let fg = foregroundColor {
      wrote = fg.emitFg(to: &output, profile: profile) || wrote
    }
    if let bg = backgroundColor {
      wrote = bg.emitBg(to: &output, profile: profile) || wrote
    }
    if let ul = underlineColorValue {
      wrote = ul.emitUnderline(to: &output, profile: profile) || wrote
    }
    return wrote
  }

  private func needsBox(for text: String) -> Bool {
    isInline || horizontalAlignment != .left || verticalAlignmentValue != .top || hasFrame
      || maxWidthCells != nil || maxHeightLines != nil
      || (tabWidthSpaces != nil && text.contains("\t")) || text.contains("\r")
  }

  private var hasFrame: Bool {
    paddingInsets.horizontal + paddingInsets.vertical + marginInsets.horizontal
      + marginInsets.vertical != 0 || widthCells != nil || heightLines != nil
      || borderSides.any
  }

  private func borderGlyph(_ value: String) -> String {
    value.isEmpty ? " " : value
  }
}

private let nextTransformID = Mutex<UInt64>(0)

private struct TextTransform: Sendable, Equatable, Hashable {
  let id: UInt64
  let apply: @Sendable (String) -> String

  init(_ apply: @escaping @Sendable (String) -> String) {
    self.id = nextTransformID.withLock { value in
      value &+= 1
      return value
    }
    self.apply = apply
  }

  static func == (lhs: TextTransform, rhs: TextTransform) -> Bool {
    lhs.id == rhs.id
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
  }
}
