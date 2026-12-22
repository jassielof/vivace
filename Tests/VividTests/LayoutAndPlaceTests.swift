import Testing

@testable import Vivid

@Suite("Layout and Place")
struct LayoutAndPlaceTests {
  @Test func sizeMeasuresMultilineANSIText() {
    let dimensions = size("\u{1B}[31mred\u{1B}[0m\n你好")
    #expect(dimensions.width == 4)
    #expect(dimensions.height == 2)
  }

  @Test func joinHorizontalAlignsBlocksAtBottom() {
    #expect(joinHorizontal(.bottom, ["one\ntwo", "X"]) == "one \ntwoX")
  }

  @Test func joinHorizontalPreservesBlankColumnsForVerticallyAbsentBlocks() {
    #expect(joinHorizontal(.top, ["X", "one\ntwo"]) == "Xone\n two")
  }

  @Test func joinVerticalCentersANSIAwareLines() {
    #expect(
      joinVertical(.center, ["\u{1B}[31mred\u{1B}[0m", "x"]) == "\u{1B}[31mred\u{1B}[0m\n x ")
  }

  @Test func joinVerticalCentersPlainBlocks() {
    #expect(joinVertical(.center, ["wide", "x"]) == "wide\n x  ")
  }

  @Test func placeCentersText() {
    let result = place(width: 5, height: 3, horizontal: .center, vertical: .center, "x", fill: ".")
    #expect(result == ".....\n..x..\n.....")
  }

  @Test func joinHorizontalPreventsANSIColorBleedAcrossColumns() {
    let joined = joinHorizontal(.top, ["\u{1B}[31mA\nB\u{1B}[0m", "1\n2"])
    #expect(joined == "\u{1B}[31mA\u{1B}[0m1\n\u{1B}[31mB\u{1B}[0m2")
  }
}
