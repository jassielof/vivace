import Testing

@testable import Vivid

@Suite("WordWrap")
struct WordWrapTests {
  @Test func wrapSimpleParagraph() throws {
    #expect(
      try wrap("alpha beta gamma delta", width: 10, indent: 2) == "alpha beta\n  gamma\n  delta")
  }

  @Test func wrapANSIParagraph() throws {
    let src = "\u{1B}[31malpha beta gamma\u{1B}[0m"
    #expect(try wrapANSI(src, width: 10, indent: 2) == "\u{1B}[31malpha beta\n  gamma\u{1B}[0m")
  }

  @Test func wrapANSIWithMultipleSGRSequences() throws {
    let src = "\u{1B}[31mred\u{1B}[0m \u{1B}[34mblue\u{1B}[0m green"
    #expect(
      try wrapANSI(src, width: 8, indent: 2)
        == "\u{1B}[31mred\u{1B}[0m \u{1B}[34mblue\u{1B}[0m\n  green")
  }

  @Test func wrapUTF8CJKDisplayWidth() throws {
    #expect(try wrap("你好世界 hello", width: 6, indent: 2) == "你好世\n  界\n  hello")
  }

  @Test func wrapUTF8CombiningMarks() throws {
    #expect(
      try wrap("e\u{0301}e\u{0301} e\u{0301}", width: 3, indent: 2)
        == "e\u{0301}e\u{0301}\n  e\u{0301}")
  }

  @Test func wrapANSIUTF8DisplayWidth() throws {
    let src = "\u{1B}[31m你好世界\u{1B}[0m ok"
    #expect(try wrapANSI(src, width: 6, indent: 2) == "\u{1B}[31m你好世\n  界\u{1B}[0m\n  ok")
  }

  @Test func wrapPreservesURLs() throws {
    let src = "See https://example.com/docs for details."
    #expect(
      try wrap(src, width: 24, options: WrapOptions(indent: 2))
        == "See\n  https://example.com/docs\n  for details.")
  }

  @Test func wrapPreservesPaths() throws {
    let src = "Edit ./config/docent.toml before running."
    #expect(
      try wrap(src, width: 20, options: WrapOptions(indent: 2))
        == "Edit\n  ./config/docent.toml\n  before running.")
  }

  @Test func wrapPreservesBackticks() throws {
    let src = "Use `--config-path` to override."
    #expect(
      try wrap(src, width: 16, options: WrapOptions(indent: 2))
        == "Use\n  `--config-path`\n  to override.")
  }

  @Test func wrapKeepsSentencePunctuationAttachedToBackticks() throws {
    let src = "Search upward for `.config/docent.toml`."
    let wrapped = try wrap(src, width: 70, options: WrapOptions())
    #expect(wrapped.contains("`.config/docent.toml`."))
    #expect(!wrapped.contains("toml` ."))
  }

  @Test func wrapKeepsSentencePunctuationAttachedToURLs() throws {
    let src = "For details, see https://example.com."
    let wrapped = try wrap(src, width: 70, options: WrapOptions())
    #expect(wrapped.contains("https://example.com."))
    #expect(!wrapped.contains("com ."))
  }

  @Test func wrapWithIndent() throws {
    let wrapped = try wrap("A small sentence for wrapping", width: 12, indent: 4)
    #expect(wrapped == "A small\n    sentence\n    for\n    wrapping")
  }

  @Test func wrapANSIIgnoresSGRWhenMeasuring() throws {
    let src = "\u{1B}[31mred\u{1B}[0m \u{1B}[34mblue\u{1B}[0m green"
    #expect(
      try wrapANSI(src, width: 8, indent: 2)
        == "\u{1B}[31mred\u{1B}[0m \u{1B}[34mblue\u{1B}[0m\n  green")
  }

  @Test func wrapPreservesExistingLineBreaks() throws {
    #expect(
      try wrap("alpha beta\ngamma delta", width: 8, indent: 2) == "alpha\n  beta\ngamma\n  delta")
  }

  @Test func wrapChunksLongUTF8WordByDisplayWidth() throws {
    #expect(try wrap("你好世界", width: 4, indent: 2) == "你好\n  世界")
  }

  @Test func wrapDoesNotInsertEmptyLineBeforeLongContinuationWord() throws {
    #expect(try wrap("go abcdef", width: 3, indent: 1) == "go\n abc\n def")
  }

  @Test func wrapRejectsIndentThatExceedsWidth() {
    #expect(throws: VividError.indentExceedsWidth) {
      try wrap("alpha beta", width: 2, indent: 2)
    }
  }

  @Test func wrapANSIPreservesURLPrefixedByANSI() throws {
    let src = "See \u{1B}[34mhttps://example.com/docs\u{1B}[0m now"
    #expect(
      try wrapANSI(src, width: 12, indent: 2)
        == "See\n  \u{1B}[34mhttps://example.com/docs\u{1B}[0m\n  now")
  }

  @Test func wrapCountsHangingIndentTowardLineWidth() throws {
    let src =
      "Build a package from its manifest so it can be published or installed, then `verify --all` it."
    let widthLimit = 28
    let wrapped = try wrap(src, width: widthLimit, options: WrapOptions(indent: 2))
    let lines = wrapped.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    for (index, line) in lines.enumerated() {
      #expect(line.count <= widthLimit)
      if index == 0 {
        #expect(!line.hasPrefix(" "))
      } else {
        #expect(line.hasPrefix("  "))
        #expect(Array(line.utf8)[2] != UInt8(ascii: " "))
      }
    }
    #expect(lines.count > 2)
  }

  @Test func wrapProseDefaultsPreserveURLsAndPaths() throws {
    let src = "Read https://swift.org and edit ./Package.swift next."
    let wrapped = try wrap(src, width: 22, options: .prose)
    #expect(wrapped.contains("https://swift.org"))
    #expect(wrapped.contains("./Package.swift"))
    #expect(!wrapped.contains("https://swi\n"))
    #expect(!wrapped.contains("./Packag\n"))
  }
}
