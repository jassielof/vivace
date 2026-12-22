/// ANSI escape-sequence constants and recognition helpers.
///
/// Recognizes control sequences without interpreting their meaning so measurement
/// and layout stay independent from terminal capability detection while treating
/// common CSI and OSC sequences (including OSC 8 hyperlinks) as zero-width.
public enum ANSI {
  public static let esc = "\u{1B}"
  public static let csi = "\u{1B}["
  public static let reset = "\u{1B}[0m"
  static let osc8Close = "\u{1B}]8;;\u{1B}\\"

  /// Returns the byte length of the ANSI escape sequence beginning at `bytes[start]`,
  /// or `0` when `bytes` does not begin with a complete recognized sequence.
  public static func sequenceLength(_ bytes: [UInt8], from start: Int = 0) -> Int {
    bytes.withUnsafeBufferPointer { buffer in
      sequenceLength(buffer, from: start)
    }
  }

  /// Returns the byte length of the ANSI escape sequence beginning at `bytes[start]`,
  /// or `0` when `bytes` does not begin with a complete recognized sequence.
  public static func sequenceLength(_ bytes: ArraySlice<UInt8>, from start: Int) -> Int {
    let offset = start - bytes.startIndex
    guard offset >= 0 else { return 0 }
    return bytes.withUnsafeBufferPointer { buffer in
      sequenceLength(buffer, from: offset)
    }
  }

  /// Returns the byte length of the ANSI escape sequence beginning at `bytes[start]`,
  /// or `0` when `bytes` does not begin with a complete recognized sequence.
  public static func sequenceLength(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int = 0) -> Int
  {
    guard start >= 0, start + 1 < bytes.count, bytes[start] == 0x1B else {
      return 0
    }

    switch bytes[start + 1] {
    case UInt8(ascii: "["):
      return csiLength(bytes, from: start)
    case UInt8(ascii: "]"), UInt8(ascii: "P"), UInt8(ascii: "^"), UInt8(ascii: "_"):
      return stringControlLength(bytes, from: start)
    case 0x30...0x7E:
      return 2
    default:
      return 0
    }
  }

  private static func csiLength(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Int {
    var index = start + 2
    while index < bytes.count {
      let byte = bytes[index]
      if byte >= 0x40 && byte <= 0x7E {
        return (index - start) + 1
      }
      index += 1
    }
    return 0
  }

  /// OSC, DCS, PM, and APC are terminated by BEL or the ST sequence (`ESC \`).
  private static func stringControlLength(
    _ bytes: UnsafeBufferPointer<UInt8>,
    from start: Int
  ) -> Int {
    var index = start + 2
    while index < bytes.count {
      if bytes[index] == 0x07 {
        return (index - start) + 1
      }
      if bytes[index] == 0x1B, index + 1 < bytes.count, bytes[index + 1] == UInt8(ascii: "\\") {
        return (index - start) + 2
      }
      index += 1
    }
    return 0
  }
}
