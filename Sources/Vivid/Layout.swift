/// Horizontal placement used by `joinVertical(_:_:)`.
public enum HorizontalAlignment: Sendable, Equatable, Hashable {
  case left
  case center
  case right
}

/// Vertical placement used by `joinHorizontal(_:_:)`.
public enum VerticalAlignment: Sendable, Equatable, Hashable {
  case top
  case center
  case bottom
}

/// Terminal-cell dimensions of a text block.
public struct Dimensions: Sendable, Equatable, Hashable {
  public let width: Int
  public let height: Int

  public init(width: Int, height: Int) {
    self.width = width
    self.height = height
  }
}

/// Terminal cell width of the widest line in `text`, ignoring ANSI escape sequences.
public func width(_ text: String) -> Int {
  ansiDisplayWidth(text)
}

/// Number of terminal lines in `text`. An empty string occupies one line.
public func height(_ text: String) -> Int {
  var count = 1
  for byte in text.utf8 where byte == UInt8(ascii: "\n") {
    count += 1
  }
  return count
}

/// Terminal cell dimensions of `text`, ignoring ANSI escape sequences for width.
public func size(_ text: String) -> Dimensions {
  Dimensions(width: width(text), height: height(text))
}

/// Horizontally combines multi-line blocks, aligning each block vertically.
public func joinHorizontal(_ alignment: VerticalAlignment, _ blocks: [String]) -> String {
  guard !blocks.isEmpty else { return "" }

  let splitBlocks = blocks.map(normalizeANSILines)
  let blockHeights = splitBlocks.map(\.count)
  let blockWidths = blocks.map(width)
  let maxHeight = blockHeights.max() ?? 0

  var out = ""
  for lineIndex in 0..<maxHeight {
    for blockIndex in 0..<blocks.count {
      let blockHeight = blockHeights[blockIndex]
      let blockWidth = blockWidths[blockIndex]
      let topPadding = verticalPadding(alignment, extra: maxHeight - blockHeight)
      if lineIndex < topPadding || lineIndex >= topPadding + blockHeight {
        out.append(String(repeating: " ", count: blockWidth))
        continue
      }

      let line = splitBlocks[blockIndex][lineIndex - topPadding]
      out.append(line)
      let missing = max(0, blockWidth - width(line))
      if missing > 0 {
        out.append(String(repeating: " ", count: missing))
      }
    }
    if lineIndex + 1 < maxHeight {
      out.append("\n")
    }
  }

  return out
}

/// Vertically combines blocks, aligning each line horizontally to the widest block.
public func joinVertical(_ alignment: HorizontalAlignment, _ blocks: [String]) -> String {
  guard !blocks.isEmpty else { return "" }

  let maxWidth = blocks.map(width).max() ?? 0
  var lines: [String] = []
  for block in blocks {
    for line in block.split(separator: "\n", omittingEmptySubsequences: false) {
      let lineStr = String(line)
      let missing = max(0, maxWidth - width(lineStr))
      let left = horizontalLeftPadding(alignment, extra: missing)
      let right = missing - left
      var composed = ""
      if left > 0 { composed.append(String(repeating: " ", count: left)) }
      composed.append(lineStr)
      if right > 0 { composed.append(String(repeating: " ", count: right)) }
      lines.append(composed)
    }
  }

  return lines.joined(separator: "\n")
}

private func verticalPadding(_ alignment: VerticalAlignment, extra: Int) -> Int {
  switch alignment {
  case .top: 0
  case .center: extra / 2
  case .bottom: extra
  }
}

private func horizontalLeftPadding(_ alignment: HorizontalAlignment, extra: Int) -> Int {
  switch alignment {
  case .left: 0
  case .center: extra / 2
  case .right: extra
  }
}
