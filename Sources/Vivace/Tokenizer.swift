/// Lightweight argv tokenizer used by the parser.
///
/// Classifies raw tokens into terminator (`--`), long flag (`--name`), short flag (`-x`),
/// and positional categories while tracking terminator state.
public struct Tokenizer: Sendable {
  public enum TokenKind: Sendable, Equatable {
    case terminator
    case longFlag
    case shortFlag
    case positional
  }

  public struct Token: Sendable, Equatable {
    public let kind: TokenKind
    public let raw: String

    public init(kind: TokenKind, raw: String) {
      self.kind = kind
      self.raw = raw
    }
  }

  public let argv: [String]
  public var cursor: Int = 0
  public var afterTerminator: Bool = false

  public init(_ argv: [String]) {
    self.argv = argv
  }

  /// Returns the next classified token, or `nil` when exhausted.
  public mutating func next() -> Token? {
    guard cursor < argv.count else { return nil }
    let raw = argv[cursor]
    cursor += 1

    if afterTerminator {
      return Token(kind: .positional, raw: raw)
    }
    if raw == "--" {
      afterTerminator = true
      return Token(kind: .terminator, raw: raw)
    }
    if raw.hasPrefix("--") && raw.utf8.count > 2 {
      return Token(kind: .longFlag, raw: raw)
    }
    if raw.hasPrefix("-") && raw.utf8.count > 1 {
      return Token(kind: .shortFlag, raw: raw)
    }
    return Token(kind: .positional, raw: raw)
  }

  /// Returns the remaining unprocessed raw argv slice.
  public var remaining: ArraySlice<String> {
    argv[cursor...]
  }
}
