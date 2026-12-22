/// Box-model rendering pipeline for `Style`:
/// word wrap -> per-line styling -> padding -> vertical alignment -> horizontal alignment -> border -> margin -> truncation.
enum Frame {
  private struct Line {
    var text: String
    var cells: Int

    static let blank = Line(text: "", cells: 0)

    func wrapping(prefix: String, suffix: String, extraCells: Int) -> Line {
      Line(text: prefix + text + suffix, cells: cells + extraCells)
    }
  }

  private enum Edge {
    case top
    case bottom
  }

  static func render(style: Style, text: String, profile: ColorProfile) -> String {
    var lines = contentLines(style: style, text: text)
    styleContent(style: style, profile: profile, lines: &lines)

    if !style.isInline {
      applyPadding(style: style, profile: profile, lines: &lines)
      alignVertically(style: style, lines: &lines)
    }

    alignHorizontally(style: style, profile: profile, lines: &lines)

    if !style.isInline {
      applyBorder(style: style, profile: profile, lines: &lines)
      applyMargin(style: style, profile: profile, lines: &lines)
    }

    truncate(style: style, lines: &lines)

    return lines.map(\.text).joined(separator: "\n")
  }

  private static func contentLines(style: Style, text: String) -> [Line] {
    var prepared = expandTabs(text, tabWidth: style.tabWidthSpaces)
    prepared = prepared.replacingOccurrences(of: "\r\n", with: "\n")

    if style.isInline {
      prepared = prepared.replacingOccurrences(of: "\n", with: "")
    } else if let wrapAt = style.contentWidth {
      let options = WrapOptions(
        indent: 0,
        preserveURLs: false,
        preservePaths: false,
        preserveBackticks: false
      )
      if let wrapped = try? wrapANSI(prepared, width: wrapAt, options: options) {
        prepared = wrapped
      }
    }

    return prepared.split(separator: "\n", omittingEmptySubsequences: false).map { segment in
      let line = String(segment)
      return Line(text: line, cells: ansiDisplayWidth(line))
    }
  }

  private static func expandTabs(_ text: String, tabWidth: Int?) -> String {
    guard let tabWidth else { return text }
    return text.replacingOccurrences(of: "\t", with: String(repeating: " ", count: tabWidth))
  }

  private static func styleContent(style: Style, profile: ColorProfile, lines: inout [Line]) {
    for index in lines.indices {
      lines[index].text = styled(style: style, text: lines[index].text, profile: profile)
    }
  }

  private static func applyPadding(style: Style, profile: ColorProfile, lines: inout [Line]) {
    let whitespace = style.whitespaceStyle
    let pad = style.paddingInsets
    let left = fill(style: whitespace, count: pad.left, profile: profile)
    let right = fill(style: whitespace, count: pad.right, profile: profile)

    for index in lines.indices {
      lines[index] = lines[index].wrapping(
        prefix: left,
        suffix: right,
        extraCells: pad.left + pad.right
      )
    }

    addBlankLines(to: &lines, above: pad.top, below: pad.bottom)
  }

  private static func alignVertically(style: Style, lines: inout [Line]) {
    guard let height = style.heightLines else { return }
    let target = max(0, height - style.verticalBorderSize)
    guard lines.count < target else { return }

    let missing = target - lines.count
    let above: Int =
      switch style.verticalAlignmentValue {
      case .top: 0
      case .center: missing / 2
      case .bottom: missing
      }

    addBlankLines(to: &lines, above: above, below: missing - above)
  }

  private static func addBlankLines(to lines: inout [Line], above: Int, below: Int) {
    guard above + below > 0 else { return }
    var out: [Line] = []
    out.reserveCapacity(lines.count + above + below)
    out.append(contentsOf: repeatElement(.blank, count: above))
    out.append(contentsOf: lines)
    out.append(contentsOf: repeatElement(.blank, count: below))
    lines = out
  }

  private static func alignHorizontally(style: Style, profile: ColorProfile, lines: inout [Line]) {
    let target = max(widest(lines), style.blockWidth ?? 0)
    let whitespace = style.whitespaceStyle

    for index in lines.indices {
      let missing = max(0, target - lines[index].cells)
      let before: Int =
        switch style.horizontalAlignment {
        case .left: 0
        case .center: missing / 2
        case .right: missing
        }

      lines[index] = lines[index].wrapping(
        prefix: fill(style: whitespace, count: before, profile: profile),
        suffix: fill(style: whitespace, count: missing - before, profile: profile),
        extraCells: missing
      )
    }
  }

  private static func applyBorder(style: Style, profile: ColorProfile, lines: inout [Line]) {
    guard let border = style.borderStyleValue else { return }
    let sides = style.borderSides
    guard sides.any else { return }

    let left = sides.left ? glyph(border.left) : ""
    let right = sides.right ? glyph(border.right) : ""
    let edgeStyle = style.borderGlyphStyle
    let leftStyled = styled(style: edgeStyle, text: left, profile: profile)
    let rightStyled = styled(style: edgeStyle, text: right, profile: profile)
    let sideCells = utf8DisplayWidth(left) + utf8DisplayWidth(right)
    let total = widest(lines) + sideCells

    let blend: BorderBlend? =
      if let stops = style.borderForegroundBlendColors,
        !stops.isEmpty,
        profile != .none,
        profile != .ascii
      {
        makeBorderBlend(
          totalWidth: total,
          bodyHeight: lines.count,
          stops: stops,
          offset: style.borderForegroundBlendOffsetValue
        )
      } else {
        nil
      }

    for index in lines.indices {
      let leftPrefix: String
      let rightSuffix: String
      if let blend {
        leftPrefix =
          sides.left
          ? styledBorderGlyph(
            left,
            fg: blend.left[index],
            bg: style.borderBackgroundColor,
            profile: profile
          )
          : ""
        rightSuffix =
          sides.right
          ? styledBorderGlyph(
            right,
            fg: blend.right[index],
            bg: style.borderBackgroundColor,
            profile: profile
          )
          : ""
      } else {
        leftPrefix = leftStyled
        rightSuffix = rightStyled
      }

      lines[index] = lines[index].wrapping(
        prefix: leftPrefix,
        suffix: rightSuffix,
        extraCells: sideCells
      )
    }

    var out: [Line] = []
    out.reserveCapacity(lines.count + 2)
    if sides.top {
      let topText = horizontalEdge(
        style: style,
        profile: profile,
        edge: .top,
        total: total,
        blendColors: blend?.top
      )
      out.append(Line(text: topText, cells: total))
    }
    out.append(contentsOf: lines)
    if sides.bottom {
      let bottomText = horizontalEdge(
        style: style,
        profile: profile,
        edge: .bottom,
        total: total,
        blendColors: blend?.bottom
      )
      out.append(Line(text: bottomText, cells: total))
    }
    lines = out
  }

  private struct BorderBlend {
    let top: [Color]
    let right: [Color]
    let bottom: [Color]
    let left: [Color]
  }

  private static func makeBorderBlend(
    totalWidth: Int,
    bodyHeight: Int,
    stops: [Color],
    offset: Int
  ) -> BorderBlend {
    let perimeter = max(1, (bodyHeight + totalWidth) * 2)
    var gradient = (try? blend1D(steps: perimeter, stops: stops)) ?? stops
    if gradient.isEmpty {
      gradient = [.none]
    }

    let n = gradient.count
    var shift = (-offset) % n
    if shift < 0 { shift += n }
    if shift != 0 {
      gradient = Array(gradient[shift...]) + Array(gradient[..<shift])
    }

    var cursor = 0
    func slice(_ count: Int) -> [Color] {
      guard count > 0 else { return [] }
      let end = min(cursor + count, gradient.count)
      var result = Array(gradient[cursor..<end])
      cursor = end
      while result.count < count {
        result.append(gradient[result.count % gradient.count])
      }
      return result
    }

    let top = slice(totalWidth)
    let right = slice(bodyHeight)
    let bottom = slice(totalWidth).reversed()
    let left = slice(bodyHeight).reversed()
    return BorderBlend(top: top, right: right, bottom: Array(bottom), left: Array(left))
  }

  private static func styledBorderGlyph(
    _ glyph: String,
    fg: Color,
    bg: Color?,
    profile: ColorProfile
  ) -> String {
    guard !glyph.isEmpty else { return "" }
    var style = Style().fg(fg)
    style.backgroundColor = bg
    return styled(style: style, text: glyph, profile: profile)
  }

  private static func horizontalEdge(
    style: Style,
    profile: ColorProfile,
    edge: Edge,
    total: Int,
    blendColors: [Color]? = nil
  ) -> String {
    guard let border = style.borderStyleValue else { return "" }
    let sides = style.borderSides

    let cornerLeft =
      sides.left
      ? glyph(edge == .top ? border.topLeft : border.bottomLeft)
      : ""
    let cornerRight =
      sides.right
      ? glyph(edge == .top ? border.topRight : border.bottomRight)
      : ""
    let middle = glyph(edge == .top ? border.top : border.bottom)

    let corners = utf8DisplayWidth(cornerLeft) + utf8DisplayWidth(cornerRight)
    let repeats = max(0, total - corners) / max(1, utf8DisplayWidth(middle))

    var raw = cornerLeft
    if repeats > 0 {
      raw.append(String(repeating: middle, count: repeats))
    }
    raw.append(cornerRight)

    guard let blendColors, !blendColors.isEmpty else {
      return styled(style: style.borderGlyphStyle, text: raw, profile: profile)
    }

    var out = ""
    for (idx, character) in raw.enumerated() {
      let fg = blendColors[min(idx, blendColors.count - 1)]
      out.append(
        styledBorderGlyph(
          String(character),
          fg: fg,
          bg: style.borderBackgroundColor,
          profile: profile
        )
      )
    }
    return out
  }

  private static func applyMargin(style: Style, profile: ColorProfile, lines: inout [Line]) {
    let margin = style.marginInsets
    guard margin.horizontal + margin.vertical > 0 else { return }

    var marginStyle = Style()
    marginStyle.backgroundColor = style.marginBackgroundColor

    let left = fill(style: marginStyle, count: margin.left, profile: profile)
    let right = fill(style: marginStyle, count: margin.right, profile: profile)

    for index in lines.indices {
      lines[index] = lines[index].wrapping(
        prefix: left,
        suffix: right,
        extraCells: margin.horizontal
      )
    }

    let total = widest(lines)
    let blankRow = Line(
      text: fill(style: marginStyle, count: total, profile: profile),
      cells: total
    )

    var out: [Line] = []
    out.reserveCapacity(lines.count + margin.vertical)
    out.append(contentsOf: repeatElement(blankRow, count: margin.top))
    out.append(contentsOf: lines)
    out.append(contentsOf: repeatElement(blankRow, count: margin.bottom))
    lines = out
  }

  private static func truncate(style: Style, lines: inout [Line]) {
    if let maxWidth = style.maxWidthCells {
      for index in lines.indices where lines[index].cells > maxWidth {
        lines[index].text = cutANSI(lines[index].text, cells: maxWidth)
        lines[index].cells = maxWidth
      }
    }
    if let maxHeight = style.maxHeightLines, lines.count > maxHeight {
      lines.removeLast(lines.count - maxHeight)
    }
  }

  private static func widest(_ lines: [Line]) -> Int {
    lines.reduce(0) { max($0, $1.cells) }
  }

  private static func glyph(_ value: String) -> String {
    value.isEmpty ? " " : value
  }

  private static func fill(style: Style, count: Int, profile: ColorProfile) -> String {
    guard count > 0 else { return "" }
    return styled(style: style, text: String(repeating: " ", count: count), profile: profile)
  }

  private static func styled(style: Style, text: String, profile: ColorProfile) -> String {
    guard !text.isEmpty, style.hasSGR else { return text }
    var out = ""
    style.writeSGR(text, to: &out, profile: profile)
    return out
  }
}
