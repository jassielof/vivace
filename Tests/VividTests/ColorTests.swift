import Testing

@testable import Vivid

@Suite("Color")
struct ColorTests {
  @Test func rgbConstructorStoresTrueColor() {
    let color = Color.rgb(12, 34, 56)
    #expect(color == .trueColor(RGB(r: 12, g: 34, b: 56)))
  }

  @Test func downsampleTrueColorToAnsi256() {
    let color = Color.rgb(255, 0, 0).downsample(to: .ansi256)
    if case .ansi256 = color {
      // expected
    } else {
      Issue.record("Expected ansi256 color, got \(color)")
    }
  }

  @Test func downsampleTrueColorRedMapsToAnsi256_196() {
    #expect(Color.rgb(255, 0, 0).downsample(to: .ansi256) == .ansi256(196))
  }

  @Test func downsampleTrueColorRedMapsToAnsi16BrightRed() {
    #expect(Color.rgb(255, 0, 0).downsample(to: .ansi16) == .ansi16(.brightRed))
  }

  @Test func downsampleAnsi256_196MapsToAnsi16BrightRed() {
    #expect(Color.ansi256(196).downsample(to: .ansi16) == .ansi16(.brightRed))
  }

  @Test func emitAnsi16ForegroundAndBackground() {
    var out = ""
    #expect(Color.ansi16(.brightBlue).emitFg(to: &out, profile: .ansi16))
    #expect(Color.ansi16(.brightYellow).emitBg(to: &out, profile: .ansi16))
    #expect(out == "\u{1B}[94m\u{1B}[103m")
  }

  @Test func emitAnsi256ForegroundAndBackground() {
    var out = ""
    #expect(Color.ansi256(42).emitFg(to: &out, profile: .ansi256))
    #expect(Color.ansi256(99).emitBg(to: &out, profile: .ansi256))
    #expect(out == "\u{1B}[38;5;42m\u{1B}[48;5;99m")
  }

  @Test func emitTrueColorForegroundAndBackground() {
    var out = ""
    #expect(Color.rgb(1, 2, 3).emitFg(to: &out, profile: .trueColor))
    #expect(Color.rgb(4, 5, 6).emitBg(to: &out, profile: .trueColor))
    #expect(out == "\u{1B}[38;2;1;2;3m\u{1B}[48;2;4;5;6m")
  }

  @Test func emitNoneWritesNothingAndReportsFalse() {
    var out = ""
    #expect(!Color.none.emitFg(to: &out, profile: .ansi16))
    #expect(!Color.none.emitBg(to: &out, profile: .ansi16))
    #expect(out == "")
  }

  @Test func fromHexParsesRGBAndRejectsInvalid() throws {
    #expect(try Color.fromHex("#1122ff") == .rgb(17, 34, 255))
    #expect(try Color.fromHex("1122FF") == .rgb(17, 34, 255))
    #expect(throws: VividError.invalidColor) {
      try Color.fromHex("#123")
    }
    #expect(throws: VividError.invalidColor) {
      try Color.fromHex("#zzzzzz")
    }
  }

  @Test func colorUtilitiesUseRGBInterpolation() {
    #expect(blend(.rgb(255, 0, 0), .rgb(0, 0, 255), amount: 0.5) == .rgb(128, 0, 128))
    #expect(complementary(.rgb(255, 0, 0)) == .rgb(0, 255, 255))
    #expect(lighten(.ansi16(.black), amount: 0.5) == .rgb(128, 128, 128))
    #expect(darken(.rgb(255, 255, 255), amount: 0.5) == .rgb(128, 128, 128))
  }

  @Test func blend1DInterpolatesEveryStop() throws {
    let colors = try blend1D(steps: 3, stops: [.rgb(0, 0, 0), .rgb(255, 255, 255)])
    #expect(colors[1] == .rgb(128, 128, 128))
    #expect(try blend1D(steps: 0, stops: []).isEmpty)
    #expect(throws: VividError.noColorStops) {
      try blend1D(steps: 2, stops: [])
    }
  }

  @Test func blend2DProducesRowMajorGradients() throws {
    let colors = try blend2D(
      width: 2,
      height: 1,
      angleDegrees: 0,
      stops: [.rgb(0, 0, 0), .rgb(255, 255, 255)]
    )
    #expect(colors[0] == .rgb(0, 0, 0))
    #expect(colors[1] == .rgb(255, 255, 255))
  }

  @Test func colorParseSupportsShortHexAndAnsiIndices() throws {
    #expect(try Color.parse("#f0a") == .rgb(255, 0, 170))
    #expect(try Color.parse("#112233") == .rgb(17, 34, 51))
    #expect(try Color.parse("1") == .ansi16(.red))
    #expect(try Color.parse("196") == .ansi256(196))
  }

  @Test func adaptiveColorAndWCAGContrastHelpers() {
    let adaptive = AdaptiveColor(light: .black, dark: .brightWhite)
    #expect(adaptive.resolve(isDarkBackground: true) == .brightWhite)
    #expect(adaptive.resolve(isDarkBackground: false) == .black)
    #expect(Color.lightDark(isDark: true, light: .black, dark: .white) == .white)
    #expect(
      Color.complete(
        profile: .ansi256, ansi16: .red, ansi256: .ansi256(196), trueColor: .rgb(255, 0, 0))
        == .ansi256(196)
    )

    let ratio = Color.rgb(0, 0, 0).contrastRatio(with: .rgb(255, 255, 255)) ?? 0
    #expect(ratio > 20.9 && ratio <= 21.1)
    #expect(Color.rgb(10, 10, 10).isDark)
    #expect(!Color.rgb(245, 245, 245).isDark)
    #expect(Color.rgb(10, 10, 10).readableForeground() == .brightWhite)
    #expect(Color.rgb(245, 245, 245).readableForeground() == .black)
  }
}
