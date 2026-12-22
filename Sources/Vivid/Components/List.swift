/// Marker style for rendered lists.
public enum ListStyle: Sendable, Equatable, Hashable {
  case bullet
  case dash
  case asterisk
  case arabic
  case alphabet
  case roman
}

/// Configuration for list rendering.
public struct ListOptions: Sendable {
  public var style: ListStyle
  public var indent: String
  public var markerSeparator: String
  public var markerStyle: Style
  public var itemStyle: Style
  public var colorProfile: ColorProfile
  public var alignMarkers: Bool
  public var itemStyleProvider: (@Sendable (Int) -> Style)?
  public var markerProvider: (@Sendable (Int) throws -> String)?

  public init(
    style: ListStyle = .bullet,
    indent: String = "  ",
    markerSeparator: String = " ",
    markerStyle: Style = Style(),
    itemStyle: Style = Style(),
    colorProfile: ColorProfile = .none,
    alignMarkers: Bool = true,
    itemStyleProvider: (@Sendable (Int) -> Style)? = nil,
    markerProvider: (@Sendable (Int) throws -> String)? = nil
  ) {
    self.style = style
    self.indent = indent
    self.markerSeparator = markerSeparator
    self.markerStyle = markerStyle
    self.itemStyle = itemStyle
    self.colorProfile = colorProfile
    self.alignMarkers = alignMarkers
    self.itemStyleProvider = itemStyleProvider
    self.markerProvider = markerProvider
  }
}

/// A list item with optional nested children and visibility flag.
public struct ListItem: Sendable, Equatable {
  public var text: String
  public var children: [ListItem]
  public var isHidden: Bool

  public init(_ text: String, children: [ListItem] = [], isHidden: Bool = false) {
    self.text = text
    self.children = children
    self.isHidden = isHidden
  }

  public func hidden(_ hidden: Bool = true) -> ListItem {
    var copy = self
    copy.isHidden = hidden
    return copy
  }
}

/// Renders a flat list of strings to a string.
public func renderList(_ items: [String], options: ListOptions = ListOptions()) -> String {
  var out = ""
  renderList(items, to: &out, options: options)
  return out
}

/// Renders a flat list of strings to `output`.
public func renderList(
  _ items: [String],
  to output: inout some TextOutputStream,
  options: ListOptions = ListOptions()
) {
  let markerWidth = markerColumnWidth(
    style: options.style,
    siblingCount: items.count,
    shouldAlign: options.alignMarkers
  )
  for (index, text) in items.enumerated() {
    if index > 0 {
      output.write("\n")
    }
    renderEntry(
      text: text,
      children: [],
      index: index,
      depth: 0,
      markerWidth: markerWidth,
      to: &output,
      options: options
    )
  }
}

/// Renders a hierarchical list of `ListItem` values to a string.
public func renderListItems(_ items: [ListItem], options: ListOptions = ListOptions()) -> String {
  var out = ""
  renderListItems(items, to: &out, options: options)
  return out
}

/// Renders a hierarchical list of `ListItem` values to `output`.
public func renderListItems(
  _ items: [ListItem],
  to output: inout some TextOutputStream,
  options: ListOptions = ListOptions()
) {
  renderItems(items, depth: 0, to: &output, options: options)
}

/// Returns the formatted marker for `style` at zero-based `index`.
public func listMarker(for style: ListStyle, index: Int) -> String {
  switch style {
  case .bullet: "•"
  case .dash: "-"
  case .asterisk: "*"
  case .arabic: "\(index + 1)."
  case .alphabet: alphabetMarker(index: index)
  case .roman: "\(romanNumeral(index + 1))."
  }
}

private func renderItems(
  _ items: [ListItem],
  depth: Int,
  to output: inout some TextOutputStream,
  options: ListOptions
) {
  let visibleCount = items.reduce(0) { $0 + ($1.isHidden ? 0 : 1) }
  let markerWidth = markerColumnWidth(
    style: options.style,
    siblingCount: visibleCount,
    shouldAlign: options.alignMarkers
  )

  var visibleIndex = 0
  for entry in items where !entry.isHidden {
    if visibleIndex > 0 {
      output.write("\n")
    }
    renderEntry(
      text: entry.text,
      children: entry.children,
      index: visibleIndex,
      depth: depth,
      markerWidth: markerWidth,
      to: &output,
      options: options
    )
    visibleIndex += 1
  }
}

private func renderEntry(
  text: String,
  children: [ListItem],
  index: Int,
  depth: Int,
  markerWidth: Int,
  to output: inout some TextOutputStream,
  options: ListOptions
) {
  let marker: String
  if let provider = options.markerProvider, let custom = try? provider(index) {
    marker = custom
  } else {
    marker = listMarker(for: options.style, index: index)
  }

  writeDepthIndent(to: &output, options: options, depth: depth)
  writeMarker(marker, markerWidth: markerWidth, to: &output, options: options)
  output.write(options.markerSeparator)
  writeMultilineText(
    text,
    depth: depth,
    markerWidth: markerWidth,
    index: index,
    to: &output,
    options: options
  )

  if !children.isEmpty {
    output.write("\n")
    renderItems(children, depth: depth + 1, to: &output, options: options)
  }
}

private func writeDepthIndent(
  to output: inout some TextOutputStream,
  options: ListOptions,
  depth: Int
) {
  if depth > 0 {
    output.write(String(repeating: options.indent, count: depth))
  }
}

private func writeMarker(
  _ marker: String,
  markerWidth: Int,
  to output: inout some TextOutputStream,
  options: ListOptions
) {
  let visible = ansiDisplayWidth(marker)
  if options.alignMarkers && visible < markerWidth {
    output.write(String(repeating: " ", count: markerWidth - visible))
  }
  options.markerStyle.render(marker, to: &output, profile: options.colorProfile)
}

private func writeMultilineText(
  _ text: String,
  depth: Int,
  markerWidth: Int,
  index: Int,
  to output: inout some TextOutputStream,
  options: ListOptions
) {
  let sepWidth = ansiDisplayWidth(options.markerSeparator)
  let style = options.itemStyleProvider?(index) ?? options.itemStyle
  var first = true

  for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    if !first {
      output.write("\n")
      writeDepthIndent(to: &output, options: options, depth: depth)
      if markerWidth + sepWidth > 0 {
        output.write(String(repeating: " ", count: markerWidth + sepWidth))
      }
    }
    first = false
    style.render(String(line), to: &output, profile: options.colorProfile)
  }
}

private func markerColumnWidth(style: ListStyle, siblingCount: Int, shouldAlign: Bool) -> Int {
  guard shouldAlign, siblingCount > 0 else { return 0 }
  var widest = 0
  for index in 0..<siblingCount {
    widest = max(widest, markerWidth(style: style, index: index))
  }
  return widest
}

private func markerWidth(style: ListStyle, index: Int) -> Int {
  switch style {
  case .bullet, .dash, .asterisk: 1
  case .arabic: decimalDigits(index + 1) + 1
  case .alphabet: alphabetLetterCount(index) + 1
  case .roman: romanNumeral(index + 1).count + 1
  }
}

private func alphabetMarker(index: Int) -> String {
  var letters: [Character] = []
  var n = index
  while true {
    let code = UInt8(ascii: "A") + UInt8(n % 26)
    letters.append(Character(UnicodeScalar(code)))
    if n < 26 { break }
    n = n / 26 - 1
  }
  return String(letters.reversed()) + "."
}

private func romanNumeral(_ number: Int) -> String {
  let symbols: [(value: Int, text: String)] = [
    (1000, "M"), (900, "CM"), (500, "D"), (400, "CD"),
    (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
    (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I"),
  ]
  var n = number
  var out = ""
  for symbol in symbols {
    while n >= symbol.value {
      out.append(symbol.text)
      n -= symbol.value
    }
  }
  return out
}

private func alphabetLetterCount(_ index: Int) -> Int {
  var n = index
  var count = 1
  while n >= 26 {
    count += 1
    n = n / 26 - 1
  }
  return count
}

private func decimalDigits(_ number: Int) -> Int {
  var n = number
  var digits = 1
  while n >= 10 {
    digits += 1
    n /= 10
  }
  return digits
}
