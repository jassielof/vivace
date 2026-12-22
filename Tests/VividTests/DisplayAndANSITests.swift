import Testing

@testable import Vivid

@Suite("Display and ANSI")
struct DisplayAndANSITests {
  @Test func recognizesCSIAndOSCSequences() {
    #expect(ANSI.sequenceLength(Array("\u{1B}[31mtext".utf8)) == 5)
    #expect(ANSI.sequenceLength(Array("\u{1B}]8;;https://example.com\u{1B}\\link".utf8)) == 26)
  }

  @Test func doesNotConsumeIncompleteSequences() {
    #expect(ANSI.sequenceLength(Array("\u{1B}[31".utf8)) == 0)
    #expect(ANSI.sequenceLength(Array("\u{1B}]8;;https://example.com".utf8)) == 0)
  }

  @Test func utf8DisplayWidthCountsWideAndCombiningCodepoints() {
    #expect(utf8DisplayWidth("a你好e\u{0301}") == 6)
  }

  @Test func ansiDisplayWidthIgnoresSGRSequences() {
    #expect(ansiDisplayWidth("\u{1B}[31mred\u{1B}[0m好") == 5)
  }

  @Test func ansiDisplayWidthIgnoresOSC8Hyperlinks() {
    let link = "\u{1B}]8;;https://example.com\u{1B}\\link\u{1B}]8;;\u{1B}\\"
    #expect(ansiDisplayWidth(link) == 4)
  }

  @Test func displayWidthIsWidestLine() {
    #expect(utf8DisplayWidth("ab\nabcde\nabc") == 5)
    #expect(utf8DisplayWidth("") == 0)
  }

  @Test func displayUnitAtTreatsMalformedBytesAsOneCell() {
    let unit = displayUnitAt([0xFF], index: 0)
    #expect(unit.length == 1)
    #expect(unit.displayWidth == 1)
  }

  @Test func stripANSIRemovesSGRAndOSCSequences() {
    let input = "\u{1B}[31mred\u{1B}[0m \u{1B}]8;;https://example.com\u{1B}\\link\u{1B}]8;;\u{1B}\\"
    #expect(stripANSI(input) == "red link")
  }

  @Test func cutANSICutsByCellWidth() {
    #expect(cutANSI("\u{1B}[31m你好x\u{1B}[0m", cells: 4) == "\u{1B}[31m你好\u{1B}[0m")
  }

  @Test func truncateANSIAppendsEllipsis() {
    #expect(truncateANSI("abcdef", cells: 4, ellipsis: "…") == "abc…")
  }

  @Test func graphemeAwareDisplayWidthMeasuresEmojiClustersCorrectly() {
    #expect(utf8DisplayWidth("👨‍👩‍👧‍👦") == 2)
    #expect(utf8DisplayWidth("🇺🇸") == 2)
    #expect(utf8DisplayWidth("1️⃣") == 2)
    #expect(utf8DisplayWidth("👋🏽") == 2)
    #expect(utf8DisplayWidth("☺\u{FE0E}") == 1)
    #expect(utf8DisplayWidth("☺\u{FE0F}") == 2)
    #expect(utf8DisplayWidth("a\u{00AD}b\u{200B}c") == 3)
    #expect(utf8DisplayWidth("한") == 2)
    #expect(cutANSI("👨‍👩‍👧‍👦x", cells: 2) == "👨‍👩‍👧‍👦")
  }

  @Test func normalizeANSILinesClosesAndReopensActiveState() {
    let lines = normalizeANSILines("\u{1B}[31malpha\nbeta\u{1B}[0m")
    #expect(lines == ["\u{1B}[31malpha\u{1B}[0m", "\u{1B}[31mbeta\u{1B}[0m"])

    let linked = normalizeANSILines(
      "\u{1B}]8;;https://example.com\u{1B}\\one\ntwo\u{1B}]8;;\u{1B}\\")
    #expect(
      linked == [
        "\u{1B}]8;;https://example.com\u{1B}\\one\u{1B}]8;;\u{1B}\\",
        "\u{1B}]8;;https://example.com\u{1B}\\two\u{1B}]8;;\u{1B}\\",
      ]
    )
  }
}
