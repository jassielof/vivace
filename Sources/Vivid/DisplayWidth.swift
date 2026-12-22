/// A single decoded UTF-8 unit (or grapheme cluster) together with its terminal-cell display width.
public struct UTF8Unit: Sendable, Equatable {
  public let length: Int
  public let displayWidth: Int

  public init(length: Int, displayWidth: Int) {
    self.length = length
    self.displayWidth = displayWidth
  }
}

private let zeroWidthJoiner: UInt32 = 0x200D
private let textVariationSelector: UInt32 = 0xFE0E
private let emojiVariationSelector: UInt32 = 0xFE0F
private let combiningEnclosingKeycap: UInt32 = 0x20E3

/// Sorted non-overlapping combining marks, format characters, Jamo fillers, and variation selectors.
private let zeroWidthRanges: [ClosedRange<UInt32>] = [
  0x0000...0x001F,
  0x007F...0x009F,
  0x00AD...0x00AD,
  0x0300...0x036F,
  0x0483...0x0489,
  0x0591...0x05BD,
  0x05BF...0x05BF,
  0x05C1...0x05C2,
  0x05C4...0x05C5,
  0x05C7...0x05C7,
  0x0610...0x061A,
  0x064B...0x065F,
  0x0670...0x0670,
  0x06D6...0x06DC,
  0x06DF...0x06E4,
  0x06E7...0x06E8,
  0x06EA...0x06ED,
  0x0711...0x0711,
  0x0730...0x074A,
  0x07A6...0x07B0,
  0x07EB...0x07F3,
  0x0E31...0x0E31,
  0x0E34...0x0E3A,
  0x0E47...0x0E4E,
  0x1160...0x11FF,
  0x1AB0...0x1AFF,
  0x1DC0...0x1DFF,
  0x200B...0x200F,
  0x202A...0x202E,
  0x2060...0x206F,
  0x20D0...0x20FF,
  0xD7B0...0xD7FF,
  0xFE00...0xFE0F,
  0xFE20...0xFE2F,
  0xFEFF...0xFEFF,
  0xE0000...0xE007F,
  0xE0100...0xE01EF,
]

/// Sorted non-overlapping East Asian Wide, Fullwidth, Hangul, and Emoji presentation blocks.
private let wideRanges: [ClosedRange<UInt32>] = [
  0x1100...0x115F,
  0x231A...0x231B,
  0x2329...0x232A,
  0x23E9...0x23F3,
  0x23F8...0x23FA,
  0x25FD...0x25FE,
  0x2614...0x2615,
  0x2648...0x2653,
  0x267F...0x267F,
  0x2693...0x2693,
  0x26A1...0x26A1,
  0x26AA...0x26AB,
  0x26BD...0x26BE,
  0x26C4...0x26C5,
  0x26CE...0x26CE,
  0x26D4...0x26D4,
  0x26EA...0x26EA,
  0x26F2...0x26F3,
  0x26F5...0x26F5,
  0x26FA...0x26FA,
  0x26FD...0x26FD,
  0x2705...0x2705,
  0x270A...0x270B,
  0x2728...0x2728,
  0x274C...0x274C,
  0x274E...0x274E,
  0x2753...0x2755,
  0x2757...0x2757,
  0x2795...0x2797,
  0x27B0...0x27B0,
  0x27BF...0x27BF,
  0x2B1B...0x2B1C,
  0x2B50...0x2B50,
  0x2B55...0x2B55,
  0x2E80...0x303E,
  0x3040...0x3247,
  0x3250...0x4DBF,
  0x4E00...0xA4C6,
  0xA960...0xA97C,
  0xAC00...0xD7A3,
  0xF900...0xFAFF,
  0xFE10...0xFE19,
  0xFE30...0xFE6B,
  0xFF01...0xFF60,
  0xFFE0...0xFFE6,
  0x1B000...0x1B16F,
  0x1F004...0x1F004,
  0x1F0CF...0x1F0CF,
  0x1F18E...0x1F18E,
  0x1F191...0x1F19A,
  0x1F1E6...0x1F1FF,
  0x1F201...0x1F251,
  0x1F300...0x1F9FF,
  0x1FA00...0x1FAFF,
  0x20000...0x3FFFD,
]

/// Returns the next grapheme-aware UTF-8 unit and its terminal-cell width at `bytes[index]`.
///
/// Malformed or truncated sequences are consumed one byte at a time and count as one cell.
public func displayUnitAt(_ bytes: [UInt8], index: Int) -> UTF8Unit {
  bytes.withUnsafeBufferPointer { buffer in
    displayUnitAt(buffer, index: index)
  }
}

/// Returns the next grapheme-aware UTF-8 unit and its terminal-cell width at `bytes[index]`.
public func displayUnitAt(_ bytes: ArraySlice<UInt8>, index: Int) -> UTF8Unit {
  let offset = index - bytes.startIndex
  guard offset >= 0 else { return UTF8Unit(length: 1, displayWidth: 1) }
  return bytes.withUnsafeBufferPointer { buffer in
    displayUnitAt(buffer, index: offset)
  }
}

/// Returns the next grapheme-aware UTF-8 unit and its terminal-cell width at `bytes[index]`.
public func displayUnitAt(_ bytes: UnsafeBufferPointer<UInt8>, index: Int) -> UTF8Unit {
  let malformed = UTF8Unit(length: 1, displayWidth: 1)
  guard index >= 0, index < bytes.count else {
    return malformed
  }

  let first = bytes[index]

  // Fast path for pure ASCII when the following byte is absent or also ASCII.
  if first < 0x80 {
    if index + 1 == bytes.count || bytes[index + 1] < 0x80 {
      return UTF8Unit(length: 1, displayWidth: (first >= 0x20 && first < 0x7F) ? 1 : 0)
    }
  }

  guard let base = decodeScalar(bytes, at: index) else {
    return malformed
  }

  let baseWidth = codepointDisplayWidth(base.codepoint)
  if baseWidth == 0 {
    return UTF8Unit(length: base.length, displayWidth: 0)
  }

  var cursor = index + base.length
  if cursor >= bytes.count {
    return UTF8Unit(length: base.length, displayWidth: baseWidth)
  }

  // Regional indicator pairs (e.g. 🇺🇸) occupy 2 cells as a single grapheme.
  if isRegionalIndicator(base.codepoint),
    let next = decodeScalar(bytes, at: cursor),
    isRegionalIndicator(next.codepoint)
  {
    cursor += next.length
    return UTF8Unit(length: cursor - index, displayWidth: 2)
  }

  var hasTextVS = false
  var hasEmojiVS = false
  var hasKeycap = false
  var hasEmojiModifier = false
  var hasZWJ = false

  while cursor < bytes.count {
    // Fast stop on plain ASCII bytes.
    if bytes[cursor] < 0x80 {
      break
    }

    guard let next = decodeScalar(bytes, at: cursor) else {
      break
    }
    let cp = next.codepoint

    if cp == textVariationSelector {
      hasTextVS = true
      cursor += next.length
      continue
    }
    if cp == emojiVariationSelector {
      hasEmojiVS = true
      cursor += next.length
      continue
    }
    if cp == combiningEnclosingKeycap {
      hasKeycap = true
      cursor += next.length
      continue
    }
    if isSkinToneModifier(cp) {
      hasEmojiModifier = true
      cursor += next.length
      continue
    }
    if cp == zeroWidthJoiner {
      let afterZWJ = cursor + next.length
      if afterZWJ < bytes.count,
        bytes[afterZWJ] != UInt8(ascii: "\n"),
        bytes[afterZWJ] != 0x1B,
        let joined = decodeScalar(bytes, at: afterZWJ)
      {
        hasZWJ = true
        cursor = afterZWJ + joined.length
        continue
      }
      cursor = afterZWJ
      continue
    }
    if isZeroWidthNonControl(cp) {
      cursor += next.length
      continue
    }
    break
  }

  let width: Int
  if hasKeycap || hasZWJ || hasEmojiModifier || hasEmojiVS {
    width = 2
  } else if hasTextVS {
    width = 1
  } else {
    width = baseWidth
  }

  return UTF8Unit(length: cursor - index, displayWidth: width)
}

/// Returns the standalone terminal-cell display width of a Unicode scalar value.
public func codepointDisplayWidth(_ cp: UInt32) -> Int {
  if cp < 0x80 {
    return (cp >= 0x20 && cp < 0x7F) ? 1 : 0
  }
  if inSortedRanges(cp, zeroWidthRanges) {
    return 0
  }
  return inSortedRanges(cp, wideRanges) ? 2 : 1
}

/// Terminal display width for UTF-8 text while ignoring ANSI escape sequences.
///
/// For multi-line text this returns the width of its widest line.
public func ansiDisplayWidth(_ text: String) -> Int {
  if let width = text.utf8.withContiguousStorageIfAvailable({ widestLine($0, skipANSI: true) }) {
    return width
  }
  let bytes = Array(text.utf8)
  return bytes.withUnsafeBufferPointer { widestLine($0, skipANSI: true) }
}

/// Terminal display width for UTF-8 text.
///
/// For multi-line text this returns the width of its widest line. ANSI sequences
/// are treated as text; use `ansiDisplayWidth(_:)` for styled strings.
public func utf8DisplayWidth(_ text: String) -> Int {
  if let width = text.utf8.withContiguousStorageIfAvailable({ widestLine($0, skipANSI: false) }) {
    return width
  }
  let bytes = Array(text.utf8)
  return bytes.withUnsafeBufferPointer { widestLine($0, skipANSI: false) }
}

/// Zero-copy display width measurement over a UTF-8 byte slice.
public func ansiDisplayWidth(_ bytes: ArraySlice<UInt8>) -> Int {
  bytes.withUnsafeBufferPointer { widestLine($0, skipANSI: true) }
}

/// Zero-copy display width measurement over a UTF-8 byte slice without skipping ANSI sequences.
public func utf8DisplayWidth(_ bytes: ArraySlice<UInt8>) -> Int {
  bytes.withUnsafeBufferPointer { widestLine($0, skipANSI: false) }
}

private func widestLine(_ bytes: UnsafeBufferPointer<UInt8>, skipANSI: Bool) -> Int {
  var index = 0
  var lineWidth = 0
  var widest = 0

  while index < bytes.count {
    let byte = bytes[index]
    if skipANSI && byte == 0x1B {
      let sequenceLength = ANSI.sequenceLength(bytes, from: index)
      if sequenceLength > 0 {
        index += sequenceLength
        continue
      }
    }

    if byte == UInt8(ascii: "\n") {
      widest = max(widest, lineWidth)
      lineWidth = 0
      index += 1
      continue
    }

    // Fast path for consecutive ASCII characters.
    if byte < 0x80 && (index + 1 == bytes.count || bytes[index + 1] < 0x80) {
      if byte >= 0x20 && byte < 0x7F {
        lineWidth += 1
      }
      index += 1
      continue
    }

    let unit = displayUnitAt(bytes, index: index)
    index += unit.length
    lineWidth += unit.displayWidth
  }

  return max(widest, lineWidth)
}

private struct DecodedScalar {
  let codepoint: UInt32
  let length: Int
}

private func decodeScalar(_ bytes: UnsafeBufferPointer<UInt8>, at index: Int) -> DecodedScalar? {
  let first = bytes[index]
  if first & 0x80 == 0 {
    return DecodedScalar(codepoint: UInt32(first), length: 1)
  }
  if first & 0xE0 == 0xC0 {
    guard index + 2 <= bytes.count else { return nil }
    let b1 = bytes[index + 1]
    guard b1 & 0xC0 == 0x80 else { return nil }
    let cp = (UInt32(first & 0x1F) << 6) | UInt32(b1 & 0x3F)
    guard cp >= 0x80 else { return nil }
    return DecodedScalar(codepoint: cp, length: 2)
  }
  if first & 0xF0 == 0xE0 {
    guard index + 3 <= bytes.count else { return nil }
    let b1 = bytes[index + 1]
    let b2 = bytes[index + 2]
    guard b1 & 0xC0 == 0x80, b2 & 0xC0 == 0x80 else { return nil }
    let cp = (UInt32(first & 0x0F) << 12) | (UInt32(b1 & 0x3F) << 6) | UInt32(b2 & 0x3F)
    guard cp >= 0x800, !(cp >= 0xD800 && cp <= 0xDFFF) else { return nil }
    return DecodedScalar(codepoint: cp, length: 3)
  }
  if first & 0xF8 == 0xF0 {
    guard index + 4 <= bytes.count else { return nil }
    let b1 = bytes[index + 1]
    let b2 = bytes[index + 2]
    let b3 = bytes[index + 3]
    guard b1 & 0xC0 == 0x80, b2 & 0xC0 == 0x80, b3 & 0xC0 == 0x80 else { return nil }
    let cp =
      (UInt32(first & 0x07) << 18) | (UInt32(b1 & 0x3F) << 12)
      | (UInt32(b2 & 0x3F) << 6) | UInt32(b3 & 0x3F)
    guard cp >= 0x10000, cp <= 0x10FFFF else { return nil }
    return DecodedScalar(codepoint: cp, length: 4)
  }
  return nil
}

private func isRegionalIndicator(_ cp: UInt32) -> Bool {
  cp >= 0x1F1E6 && cp <= 0x1F1FF
}

private func isSkinToneModifier(_ cp: UInt32) -> Bool {
  cp >= 0x1F3FB && cp <= 0x1F3FF
}

private func isZeroWidthNonControl(_ cp: UInt32) -> Bool {
  cp >= 0xA0 && inSortedRanges(cp, zeroWidthRanges)
}

private func inSortedRanges(_ cp: UInt32, _ ranges: [ClosedRange<UInt32>]) -> Bool {
  var low = 0
  var high = ranges.count - 1
  while low <= high {
    let mid = (low + high) >> 1
    let range = ranges[mid]
    if cp < range.lowerBound {
      high = mid - 1
    } else if cp > range.upperBound {
      low = mid + 1
    } else {
      return true
    }
  }
  return false
}
