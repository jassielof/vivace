/// Positions `text` inside a rectangle of `width` by `height` cells, filling unused cells with `fill`.
public func place(
  width targetWidth: Int,
  height targetHeight: Int,
  horizontal: HorizontalAlignment,
  vertical: VerticalAlignment,
  _ text: String,
  fill: Character = " "
) -> String {
  let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  let textHeight = lines.count
  let visibleHeight = min(targetHeight, textHeight)
  let top: Int =
    switch vertical {
    case .top: 0
    case .center: (targetHeight - visibleHeight) / 2
    case .bottom: targetHeight - visibleHeight
    }

  let fillString = String(fill)
  var out: [String] = []
  out.reserveCapacity(targetHeight)

  for lineIndex in 0..<targetHeight {
    if lineIndex >= top && lineIndex < top + visibleHeight {
      let line = lines[lineIndex - top]
      let measuredWidth = width(line)
      let lineWidth = min(targetWidth, measuredWidth)
      let left: Int =
        switch horizontal {
        case .left: 0
        case .center: (targetWidth - lineWidth) / 2
        case .right: targetWidth - lineWidth
        }

      var row = ""
      if left > 0 { row.append(String(repeating: fillString, count: left)) }
      if measuredWidth > targetWidth {
        row.append(cutANSI(line, cells: targetWidth))
      } else {
        row.append(line)
      }
      let right = targetWidth - left - lineWidth
      if right > 0 { row.append(String(repeating: fillString, count: right)) }
      out.append(row)
    } else {
      out.append(String(repeating: fillString, count: targetWidth))
    }
  }

  return out.joined(separator: "\n")
}

/// Positions `text` horizontally in `width` cells.
public func placeHorizontal(
  width targetWidth: Int,
  horizontal: HorizontalAlignment,
  _ text: String,
  fill: Character = " "
) -> String {
  place(
    width: targetWidth,
    height: height(text),
    horizontal: horizontal,
    vertical: .top,
    text,
    fill: fill
  )
}

/// Positions `text` vertically in `height` lines.
public func placeVertical(
  height targetHeight: Int,
  vertical: VerticalAlignment,
  _ text: String,
  fill: Character = " "
) -> String {
  place(
    width: width(text),
    height: targetHeight,
    horizontal: .left,
    vertical: vertical,
    text,
    fill: fill
  )
}
