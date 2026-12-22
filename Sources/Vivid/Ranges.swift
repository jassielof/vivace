/// A half-open visible-cell interval and its style.
public struct StyleRange: Sendable, Equatable {
  public let start: Int
  public let end: Int
  public let style: Style

  public init(start: Int, end: Int, style: Style) {
    self.start = start
    self.end = end
    self.style = style
  }
}

/// Applies non-overlapping visible-cell ranges to ANSI-free text.
public func styleRanges(
  _ input: String,
  ranges: [StyleRange],
  profile: ColorProfile
) throws(VividError) -> String {
  let bytes = Array(input.utf8)
  var out = ""
  var byteIndex = 0
  var cells = 0

  while byteIndex < bytes.count {
    if ANSI.sequenceLength(bytes, from: byteIndex) != 0 {
      throw .inputContainsANSI
    }

    let unit = displayUnitAt(bytes, index: byteIndex)
    let next = cells + unit.displayWidth

    let selected = ranges.first { cells >= $0.start && next <= $0.end }?.style
    let chunk = String(decoding: bytes[byteIndex..<(byteIndex + unit.length)], as: UTF8.self)
    if let style = selected {
      style.render(chunk, to: &out, profile: profile)
    } else {
      out.append(chunk)
    }

    byteIndex += unit.length
    cells = next
  }

  return out
}
