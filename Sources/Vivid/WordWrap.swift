/// Controls word-wrapping behavior for terminal prose.
public struct WrapOptions: Sendable, Equatable {
  /// Spaces inserted before continuation lines. Must be smaller than `width`.
  public var indent: Int
  /// Keep `http://`, `https://`, and similar spans on one line.
  public var preserveURLs: Bool
  /// Keep file paths (`./foo`, `/abs`, `C:\foo`, `~/x`) on one line.
  public var preservePaths: Bool
  /// Keep backtick-quoted spans on one line.
  public var preserveBackticks: Bool
  /// Close and re-open active SGR and OSC 8 sequences across wrapped line breaks.
  public var preserveANSIStatePerLine: Bool

  /// Defaults tuned for readable help and documentation prose.
  public static let prose = WrapOptions()

  public init(
    indent: Int = 0,
    preserveURLs: Bool = true,
    preservePaths: Bool = true,
    preserveBackticks: Bool = true,
    preserveANSIStatePerLine: Bool = false
  ) {
    self.indent = indent
    self.preserveURLs = preserveURLs
    self.preservePaths = preservePaths
    self.preserveBackticks = preserveBackticks
    self.preserveANSIStatePerLine = preserveANSIStatePerLine
  }
}

/// Wraps plain text to `width` cells, indenting continuation lines.
public func wrap(_ text: String, width: Int, indent: Int = 0) throws(VividError) -> String {
  try wrap(text, width: width, options: WrapOptions(indent: indent))
}

/// Wraps plain text to `width` cells with the supplied options.
public func wrap(_ text: String, width: Int, options: WrapOptions) throws(VividError) -> String {
  try wrapText(mode: .plain, text: text, width: width, options: options)
}

/// Wraps styled text to `width` cells, ignoring ANSI escape sequences when measuring.
public func wrapANSI(_ text: String, width: Int, indent: Int = 0) throws(VividError) -> String {
  try wrapANSI(text, width: width, options: WrapOptions(indent: indent))
}

/// Wraps styled text to `width` cells with the supplied options.
public func wrapANSI(_ text: String, width: Int, options: WrapOptions) throws(VividError) -> String
{
  try wrapText(mode: .ansi, text: text, width: width, options: options)
}

private enum WrapMode {
  case plain
  case ansi
}

private struct WrapToken {
  let bytes: ArraySlice<UInt8>
  let preserve: Bool
}

private func wrapText(
  mode: WrapMode,
  text: String,
  width: Int,
  options: WrapOptions
) throws(VividError) -> String {
  if width == 0 {
    return text
  }
  if options.indent >= width {
    throw .indentExceedsWidth
  }

  var out: [UInt8] = []
  let rawLines = text.split(separator: "\n", omittingEmptySubsequences: false)
  for (index, line) in rawLines.enumerated() {
    if index > 0 {
      out.append(UInt8(ascii: "\n"))
    }
    var wrapper = Wrapper(
      mode: mode,
      width: width,
      indent: options.indent
    )
    wrapper.wrapLine(Array(line.utf8), options: options, into: &out)
  }

  let result = String(decoding: out, as: UTF8.self)
  if mode == .ansi && options.preserveANSIStatePerLine && result.utf8.contains(0x1B) {
    return normalizeANSILines(result).joined(separator: "\n")
  }
  return result
}

private struct Wrapper {
  let mode: WrapMode
  let width: Int
  let indent: Int
  var column: Int = 0

  mutating func wrapLine(_ line: [UInt8], options: WrapOptions, into out: inout [UInt8]) {
    column = 0
    var pos = 0
    while let token = nextToken(line, pos: &pos, options: options) {
      place(token, into: &out)
    }
  }

  mutating func place(_ token: WrapToken, into out: inout [UInt8]) {
    let tokenWidth = measure(token.bytes)
    if column > 0 {
      if column + 1 + tokenWidth <= width {
        out.append(UInt8(ascii: " "))
        out.append(contentsOf: token.bytes)
        column += 1 + tokenWidth
        return
      }
      breakLine(into: &out)
    }

    if token.preserve || tokenWidth <= width {
      out.append(contentsOf: token.bytes)
      column += tokenWidth
      return
    }

    placeChunked(Array(token.bytes), into: &out)
  }

  mutating func placeChunked(_ word: [UInt8], into out: inout [UInt8]) {
    var chunkStart = 0
    var chunkWidth = 0
    var index = 0

    while index < word.count {
      if mode == .ansi {
        let sequenceLength = ANSI.sequenceLength(word, from: index)
        if sequenceLength > 0 {
          index += sequenceLength
          continue
        }
      }

      let unit = displayUnitAt(word, index: index)
      if chunkWidth > 0 && chunkWidth + unit.displayWidth > width {
        out.append(contentsOf: word[chunkStart..<index])
        breakLine(into: &out)
        chunkStart = index
        chunkWidth = 0
      }

      index += unit.length
      chunkWidth += unit.displayWidth
    }

    out.append(contentsOf: word[chunkStart...])
    column += chunkWidth
  }

  mutating func breakLine(into out: inout [UInt8]) {
    out.append(UInt8(ascii: "\n"))
    if indent > 0 {
      out.append(contentsOf: repeatElement(UInt8(ascii: " "), count: indent))
    }
    column = indent
  }

  func measure(_ bytes: ArraySlice<UInt8>) -> Int {
    switch mode {
    case .plain:
      return utf8DisplayWidth(bytes)
    case .ansi:
      return ansiDisplayWidth(bytes)
    }
  }
}

private func nextToken(_ line: [UInt8], pos: inout Int, options: WrapOptions) -> WrapToken? {
  while pos < line.count && (line[pos] == UInt8(ascii: " ") || line[pos] == UInt8(ascii: "\t")) {
    pos += 1
  }
  guard pos < line.count else {
    return nil
  }

  let start = pos
  let preservedEnd = preservedSpanEnd(line, start: start, options: options)
  pos = preservedEnd ?? wordEnd(line, start: start)

  while pos < line.count && isStickyClosingChar(line[pos]) {
    pos += 1
  }

  return WrapToken(bytes: line[start..<pos], preserve: preservedEnd != nil)
}

private func wordEnd(_ line: [UInt8], start: Int) -> Int {
  var end = start
  while end < line.count && line[end] != UInt8(ascii: " ") && line[end] != UInt8(ascii: "\t") {
    end += 1
  }
  return end
}

private func isStickyClosingChar(_ byte: UInt8) -> Bool {
  switch byte {
  case UInt8(ascii: "."), UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: ":"),
    UInt8(ascii: "!"), UInt8(ascii: "?"), UInt8(ascii: ")"), UInt8(ascii: "]"),
    UInt8(ascii: "}"), UInt8(ascii: "'"), UInt8(ascii: "\""):
    return true
  default:
    return false
  }
}

private func preservedSpanEnd(_ line: [UInt8], start: Int, options: WrapOptions) -> Int? {
  var visibleStart = start
  while true {
    let sequenceLength = ANSI.sequenceLength(line, from: visibleStart)
    if sequenceLength == 0 {
      break
    }
    visibleStart += sequenceLength
  }

  guard let spanLength = preservedSpanLength(line[visibleStart...], options: options) else {
    return nil
  }
  return visibleStart + spanLength
}

private func preservedSpanLength(_ visible: ArraySlice<UInt8>, options: WrapOptions) -> Int? {
  if options.preserveBackticks, let first = visible.first, first == UInt8(ascii: "`") {
    return backtickSpanLength(visible)
  }
  if options.preserveURLs, let length = urlSpanLength(visible) {
    return length
  }
  if options.preservePaths {
    return pathSpanLength(visible)
  }
  return nil
}

private func backtickSpanLength(_ visible: ArraySlice<UInt8>) -> Int? {
  let afterOpen = visible.index(after: visible.startIndex)
  guard let closeIndex = visible[afterOpen...].firstIndex(of: UInt8(ascii: "`")) else {
    return nil
  }
  return visible.distance(from: visible.startIndex, to: closeIndex) + 1
}

private let urlPrefixes: [[UInt8]] = [
  Array("http://".utf8),
  Array("https://".utf8),
  Array("ftp://".utf8),
  Array("file://".utf8),
  Array("ws://".utf8),
  Array("wss://".utf8),
  Array("mailto:".utf8),
  Array("www.".utf8),
]

private func urlSpanLength(_ bytes: ArraySlice<UInt8>) -> Int? {
  for prefix in urlPrefixes where bytes.starts(with: prefix) {
    let scanned = scanUntilWhitespace(bytes)
    return trimTrailingPunctuation(bytes.prefix(scanned))
  }
  return nil
}

private func pathSpanLength(_ bytes: ArraySlice<UInt8>) -> Int? {
  guard startsPath(bytes) else {
    return nil
  }
  let scanned = scanPathChars(bytes)
  return trimTrailingPunctuation(bytes.prefix(scanned))
}

private func startsPath(_ bytes: ArraySlice<UInt8>) -> Bool {
  guard bytes.count >= 2 else { return false }
  let i0 = bytes.startIndex
  let b0 = bytes[i0]
  let b1 = bytes[i0 + 1]

  if bytes.starts(with: [UInt8(ascii: "."), UInt8(ascii: "/")])
    || bytes.starts(with: [UInt8(ascii: "."), UInt8(ascii: "."), UInt8(ascii: "/")])
    || bytes.starts(with: [UInt8(ascii: "~"), UInt8(ascii: "/")])
    || bytes.starts(with: [UInt8(ascii: "\\"), UInt8(ascii: "\\")])
  {
    return true
  }

  if b0 == UInt8(ascii: "/") && !isASCIIWhitespace(b1) {
    return true
  }

  if bytes.count >= 3 {
    let b2 = bytes[i0 + 2]
    if isASCIIAlphabetic(b0) && b1 == UInt8(ascii: ":")
      && (b2 == UInt8(ascii: "/") || b2 == UInt8(ascii: "\\"))
    {
      return true
    }
  }

  return false
}

private func scanUntilWhitespace(_ bytes: ArraySlice<UInt8>) -> Int {
  var count = 0
  for byte in bytes {
    if isASCIIWhitespace(byte) {
      break
    }
    count += 1
  }
  return count
}

private func scanPathChars(_ bytes: ArraySlice<UInt8>) -> Int {
  var count = 0
  for byte in bytes {
    if isASCIIWhitespace(byte) {
      break
    }
    if byte == UInt8(ascii: ",") || byte == UInt8(ascii: ";") || byte == UInt8(ascii: ")")
      || byte == UInt8(ascii: "]") || byte == UInt8(ascii: "}")
    {
      break
    }
    count += 1
  }
  return count
}

private func trimTrailingPunctuation(_ span: ArraySlice<UInt8>) -> Int {
  var end = span.count
  let base = span.startIndex
  while end > 0 {
    let byte = span[base + end - 1]
    switch byte {
    case UInt8(ascii: "."), UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: ":"),
      UInt8(ascii: "!"), UInt8(ascii: "?"), UInt8(ascii: ")"), UInt8(ascii: "]"),
      UInt8(ascii: "}"):
      end -= 1
    default:
      return end
    }
  }
  return end
}

private func isASCIIWhitespace(_ byte: UInt8) -> Bool {
  byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\n")
    || byte == UInt8(ascii: "\r") || byte == 0x0B || byte == 0x0C
}

private func isASCIIAlphabetic(_ byte: UInt8) -> Bool {
  (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
    || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
}
