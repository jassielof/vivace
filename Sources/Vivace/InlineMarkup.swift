import Vivid

/// AsciiDoc-style inline formatting for terminal help text.
///
/// Supports constrained spans: `` `code` `` (cyan), `*bold*` (bold), and `_italic_` (italic).
/// Unmatched marks or marks inside words (e.g. `Print\`help` or `snake_case`) are printed unchanged.
public enum InlineMarkup {
  /// Renders `text` with inline markup styled for `profile`.
  ///
  /// With `.none`, the text is returned untouched (markers included).
  /// Under `.ascii`, code spans keep their backticks while emphasis is styled.
  public static func render(_ text: String, profile: ColorProfile) -> String {
    guard profile != .none else { return text }

    let bytes = Array(text.utf8)
    var out: [UInt8] = []
    out.reserveCapacity(bytes.count)

    var index = 0
    while index < bytes.count {
      let mark = bytes[index]
      if isMark(mark) && opensSpan(bytes, at: index), let close = findClose(bytes, from: index) {
        let inner = String(decoding: bytes[(index + 1)..<close], as: UTF8.self)
        appendSpan(mark: mark, inner: inner, profile: profile, into: &out)
        index = close + 1
        continue
      }
      out.append(mark)
      index += 1
    }

    return String(decoding: out, as: UTF8.self)
  }

  private static func isMark(_ byte: UInt8) -> Bool {
    byte == UInt8(ascii: "`") || byte == UInt8(ascii: "*") || byte == UInt8(ascii: "_")
  }

  private static func isWordByte(_ byte: UInt8) -> Bool {
    (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
      || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
      || (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
      || byte == UInt8(ascii: "_") || byte >= 0x80
  }

  private static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
    byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\n")
      || byte == UInt8(ascii: "\r") || byte == 0x0B || byte == 0x0C
  }

  private static func opensSpan(_ bytes: [UInt8], at index: Int) -> Bool {
    let beforeOK = index == 0 || !isWordByte(bytes[index - 1])
    guard beforeOK, index + 1 < bytes.count else { return false }
    let next = bytes[index + 1]
    return !isASCIIWhitespace(next) && next != bytes[index]
  }

  private static func closesSpan(_ bytes: [UInt8], at index: Int) -> Bool {
    guard index > 0, !isASCIIWhitespace(bytes[index - 1]) else { return false }
    return index + 1 == bytes.count || !isWordByte(bytes[index + 1])
  }

  private static func findClose(_ bytes: [UInt8], from open: Int) -> Int? {
    let mark = bytes[open]
    var index = open + 1
    while index < bytes.count {
      if bytes[index] == mark && closesSpan(bytes, at: index) {
        return index
      }
      index += 1
    }
    return nil
  }

  private static func appendSpan(
    mark: UInt8,
    inner: String,
    profile: ColorProfile,
    into out: inout [UInt8]
  ) {
    if mark == UInt8(ascii: "`") && profile == .ascii {
      out.append(UInt8(ascii: "`"))
      out.append(contentsOf: inner.utf8)
      out.append(UInt8(ascii: "`"))
      return
    }

    let style: Style =
      switch mark {
      case UInt8(ascii: "`"): Style().fg(.cyan)
      case UInt8(ascii: "*"): Style().bold()
      default: Style().italic()
      }

    let styled = style.render(inner, profile: profile)
    out.append(contentsOf: styled.utf8)
  }
}
