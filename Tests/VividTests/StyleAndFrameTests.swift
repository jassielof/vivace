import Testing

@testable import Vivid

@Suite("Style and Frame")
struct StyleAndFrameTests {
  @Test func borderPresetsExposeExpectedCorners() {
    #expect(Border.normal.topLeft == "┌")
    #expect(Border.double.bottomLeft == "╚")
    #expect(Border.ascii.topRight == "+")
  }

  @Test func insetsConstructors() {
    #expect(
      Insets.symmetric(vertical: 2, horizontal: 3) == Insets(top: 2, right: 3, bottom: 2, left: 3))
  }

  @Test func publicAPIBasicRender() {
    let style = Style().fg(.rgb(255, 120, 0)).bold()
    let out = style.render("vivid", profile: .trueColor)
    #expect(out.count > "vivid".count)
  }

  @Test func styleRenderGreenBold() {
    let style = Style().fg(.green).bold()
    #expect(style.render("ok", profile: .ansi16) == "\u{1B}[1m\u{1B}[32mok\u{1B}[0m")
  }

  @Test func styleRenderUnderlinedCyan() {
    let style = Style().underline().fg(.cyan)
    #expect(style.render("docs", profile: .ansi16) == "\u{1B}[4m\u{1B}[36mdocs\u{1B}[0m")
  }

  @Test func renderWithReset() {
    let style = Style().fg(.red).bold()
    #expect(style.render("hi", profile: .ansi16) == "\u{1B}[1m\u{1B}[31mhi\u{1B}[0m")
  }

  @Test func renderPlainWhenProfileNone() {
    let style = Style().fg(.red).bold()
    #expect(style.render("hi", profile: .none) == "hi")
  }

  @Test func renderAllAttributesInStableOrder() {
    let style = Style()
      .bold()
      .dim()
      .italic()
      .underline()
      .strikethrough()
      .fg(.brightWhite)
      .bg(.black)
    #expect(
      style.render("all", profile: .ansi16)
        == "\u{1B}[1m\u{1B}[2m\u{1B}[3m\u{1B}[4m\u{1B}[9m\u{1B}[97m\u{1B}[40mall\u{1B}[0m"
    )
  }

  @Test func renderAnsi256AndTrueColorEscapeCodes() {
    let ansiStyle = Style().fg(.ansi256(42)).bg(.ansi256(99))
    #expect(ansiStyle.render("x", profile: .ansi256) == "\u{1B}[38;5;42m\u{1B}[48;5;99mx\u{1B}[0m")

    let trueColorStyle = Style().fg(.rgb(1, 2, 3)).bg(.rgb(4, 5, 6))
    #expect(
      trueColorStyle.render("x", profile: .trueColor)
        == "\u{1B}[38;2;1;2;3m\u{1B}[48;2;4;5;6mx\u{1B}[0m"
    )
  }

  @Test func renderColorNoneWritesTextWithoutReset() {
    let style = Style().fg(.none).bg(.none)
    #expect(style.render("plain", profile: .ansi16) == "plain")
  }

  @Test func renderToStreamMatchesStringReturn() {
    let style = Style().underline().fg(.ansi256(42))
    var stream = ""
    style.render("writer", to: &stream, profile: .ansi256)
    #expect(stream == style.render("writer", profile: .ansi256))
  }

  @Test func renderExactAnsi16EscapeOrder() {
    let style = Style()
      .bold()
      .dim()
      .italic()
      .underline()
      .strikethrough()
      .fg(.red)
      .bg(.blue)
    #expect(
      style.render("go", profile: .ansi16)
        == "\u{1B}[1m\u{1B}[2m\u{1B}[3m\u{1B}[4m\u{1B}[9m\u{1B}[31m\u{1B}[44mgo\u{1B}[0m"
    )
  }

  @Test func renderDownsampledAnsi256Profile() {
    let style = Style().fg(.rgb(255, 0, 0)).bg(.brightBlue)
    #expect(
      style.render("color", profile: .ansi256)
        == "\u{1B}[38;5;196m\u{1B}[48;5;12mcolor\u{1B}[0m"
    )
  }

  @Test func renderExtendedAttributesAndHyperlinks() {
    let rendered = Style()
      .underlineStyle(.curly)
      .reverse()
      .blink()
      .hyperlink("https://example.com")
      .render("link", profile: .trueColor)
    #expect(
      rendered
        == "\u{1B}]8;;https://example.com\u{1B}\\\u{1B}[4:3m\u{1B}[7m\u{1B}[5mlink\u{1B}[0m\u{1B}]8;;\u{1B}\\"
    )
  }

  @Test func renderPaddingAlignmentAndBorderAsOneFrame() {
    let style = Style()
      .width(8)
      .padding(Insets(right: 1, left: 1))
      .alignment(.center)
      .border(.ascii)
    #expect(
      style.render("go", profile: .none)
        == "+------+\n|  go  |\n+------+"
    )
  }

  @Test func widthCountsPaddingAndBorderAndWrapsText() {
    let style = Style()
      .width(10)
      .padding(Insets(right: 1, left: 1))
      .border(.ascii)
    #expect(
      style.render("alpha beta", profile: .none)
        == "+--------+\n| alpha  |\n| beta   |\n+--------+"
    )
  }

  @Test func stylesEachLineSeparately() {
    let rendered = Style().bold().render("one\ntwo", profile: .ansi16)
    #expect(rendered == "\u{1B}[1mone\u{1B}[0m\n\u{1B}[1mtwo\u{1B}[0m")
  }

  @Test func keepsMarginsUnstyledAndColorsPaddingWithBackground() {
    let rendered = Style()
      .bg(.red)
      .padding(Insets(left: 1))
      .margin(Insets(left: 2))
      .render("x", profile: .ansi16)
    #expect(rendered == "  \u{1B}[41m \u{1B}[0m\u{1B}[41mx\u{1B}[0m")
  }

  @Test func colorsOnlyBorderGlyphs() {
    let rendered = Style()
      .border(.ascii)
      .borderEdges(top: false, right: true, bottom: false, left: false)
      .borderForeground(.green)
      .render("ab", profile: .ansi16)
    #expect(rendered == "ab\u{1B}[32m|\u{1B}[0m")
  }

  @Test func omitsBorderCornersNextToDisabledEdges() {
    let rendered = Style()
      .border(.ascii)
      .borderEdges(top: true, right: false, bottom: false, left: true)
      .render("ab", profile: .none)
    #expect(rendered == "+--\n|ab")
  }

  @Test func alignsContentVerticallyInsideFixedHeight() {
    let rendered = Style()
      .height(3)
      .verticalAlignment(.center)
      .render("mid", profile: .none)
    #expect(rendered == "   \nmid\n   ")
  }

  @Test func truncatesToMaxWidthAndMaxHeight() {
    let rendered = Style()
      .maxWidth(3)
      .maxHeight(1)
      .render("abcdef\nsecond", profile: .none)
    #expect(rendered == "abc")
  }

  @Test func inlineModeDropsNewlinesAndFrame() {
    let rendered = Style()
      .inline()
      .padding(2)
      .border(.ascii)
      .render("a\nb", profile: .none)
    #expect(rendered == "ab")
  }

  @Test func expandsTabs() {
    let rendered = Style().tabWidth(2).render("a\tb", profile: .none)
    #expect(rendered == "a  b")
  }

  @Test func halfBlockBordersAndPerEdgeToggles() {
    #expect(Border.outerHalfBlock.top == "▀")
    #expect(Border.innerHalfBlock.top == "▄")
    #expect(Insets.horizontal(2) == Insets(top: 0, right: 2, bottom: 0, left: 2))
    #expect(Insets.vertical(1) == Insets(top: 1, right: 0, bottom: 1, left: 0))

    let rendered = Style()
      .border(.ascii)
      .borderTop(false)
      .borderBottom(false)
      .render("ok", profile: .none)
    #expect(rendered == "|ok|")
  }

  @Test func perimeterBorderBlendAndTransform() {
    let blended = Style()
      .border(.rounded)
      .borderForegroundBlend([.rgb(255, 0, 0), .rgb(0, 0, 255)])
      .transform { $0.uppercased() }
      .render("hi", profile: .trueColor)
    #expect(stripANSI(blended) == "╭──╮\n│HI│\n╰──╯")
    #expect(blended.contains("\u{1B}[38;2;"))
  }
}
