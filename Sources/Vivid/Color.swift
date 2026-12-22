#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#elseif canImport(Musl)
  import Musl
#elseif os(Windows)
  import ucrt
#endif

/// An 8-bit RGB color triple.
public struct RGB: Sendable, Equatable, Hashable {
  public var r: UInt8
  public var g: UInt8
  public var b: UInt8

  public init(r: UInt8, g: UInt8, b: UInt8) {
    self.r = r
    self.g = g
    self.b = b
  }
}

/// Standard and bright ANSI 16-color palette indexes.
public enum Ansi16: UInt8, Sendable, Equatable, Hashable, CaseIterable {
  case black = 0
  case red = 1
  case green = 2
  case yellow = 3
  case blue = 4
  case magenta = 5
  case cyan = 6
  case white = 7
  case brightBlack = 8
  case brightRed = 9
  case brightGreen = 10
  case brightYellow = 11
  case brightBlue = 12
  case brightMagenta = 13
  case brightCyan = 14
  case brightWhite = 15
}

/// A terminal color independent of the output profile.
public enum Color: Sendable, Equatable, Hashable {
  case none
  case ansi16(Ansi16)
  case ansi256(UInt8)
  case trueColor(RGB)

  public static let black = Color.ansi16(.black)
  public static let red = Color.ansi16(.red)
  public static let green = Color.ansi16(.green)
  public static let yellow = Color.ansi16(.yellow)
  public static let blue = Color.ansi16(.blue)
  public static let magenta = Color.ansi16(.magenta)
  public static let cyan = Color.ansi16(.cyan)
  public static let white = Color.ansi16(.white)
  public static let brightBlack = Color.ansi16(.brightBlack)
  public static let brightRed = Color.ansi16(.brightRed)
  public static let brightGreen = Color.ansi16(.brightGreen)
  public static let brightYellow = Color.ansi16(.brightYellow)
  public static let brightBlue = Color.ansi16(.brightBlue)
  public static let brightMagenta = Color.ansi16(.brightMagenta)
  public static let brightCyan = Color.ansi16(.brightCyan)
  public static let brightWhite = Color.ansi16(.brightWhite)

  public static func rgb(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Color {
    .trueColor(RGB(r: r, g: g, b: b))
  }

  /// Parses a six-digit RGB color in `#RRGGBB` or `RRGGBB` form.
  public static func fromHex(_ value: String) throws(VividError) -> Color {
    let bytes = Array(value.utf8)
    let digits: ArraySlice<UInt8>
    if bytes.count == 7, bytes[0] == UInt8(ascii: "#") {
      digits = bytes[1...]
    } else {
      digits = bytes[...]
    }

    guard digits.count == 6 else {
      throw .invalidColor
    }

    let start = digits.startIndex
    guard let r = parseHexByte(digits[start], digits[start + 1]),
      let g = parseHexByte(digits[start + 2], digits[start + 3]),
      let b = parseHexByte(digits[start + 4], digits[start + 5])
    else {
      throw .invalidColor
    }

    return .trueColor(RGB(r: r, g: g, b: b))
  }

  /// Parses a hex color (`#RGB`, `#RRGGBB`, `RRGGBB`) or an ANSI palette index (`"0"`...`"255"`).
  public static func parse(_ spec: String) throws(VividError) -> Color {
    if spec.hasPrefix("#") {
      let bytes = Array(spec.utf8)
      if bytes.count == 4,
        let r = parseHexDigit(bytes[1]),
        let g = parseHexDigit(bytes[2]),
        let b = parseHexDigit(bytes[3])
      {
        return .trueColor(RGB(r: r * 17, g: g * 17, b: b * 17))
      }
      return try fromHex(spec)
    }

    if let index = Int(spec), index >= 0 && index <= 255 {
      if index < 16, let basic = Ansi16(rawValue: UInt8(index)) {
        return .ansi16(basic)
      }
      return .ansi256(UInt8(index))
    }

    return try fromHex(spec)
  }

  /// Selects a color based on whether the terminal has a dark background.
  public static func lightDark(isDark: Bool, light: Color, dark: Color) -> Color {
    isDark ? dark : light
  }

  /// Selects the most appropriate explicit color variant for `profile`.
  public static func complete(
    profile: ColorProfile,
    ansi16: Color,
    ansi256: Color,
    trueColor: Color
  ) -> Color {
    switch profile {
    case .ansi16: ansi16
    case .ansi256: ansi256
    case .trueColor: trueColor
    case .ascii, .none: .none
    }
  }

  /// Writes the foreground SGR sequence for `profile` and reports whether color was emitted.
  @discardableResult
  public func emitFg(to output: inout some TextOutputStream, profile: ColorProfile) -> Bool {
    guard profile != .none, profile != .ascii else {
      return false
    }

    switch downsample(to: profile) {
    case .none:
      return false
    case .ansi16(let value):
      let n = value.rawValue
      let code = n < 8 ? 30 + n : 90 + (n - 8)
      output.write("\(ANSI.csi)\(code)m")
      return true
    case .ansi256(let value):
      output.write("\(ANSI.csi)38;5;\(value)m")
      return true
    case .trueColor(let rgb):
      output.write("\(ANSI.csi)38;2;\(rgb.r);\(rgb.g);\(rgb.b)m")
      return true
    }
  }

  /// Writes the background SGR sequence for `profile` and reports whether color was emitted.
  @discardableResult
  public func emitBg(to output: inout some TextOutputStream, profile: ColorProfile) -> Bool {
    guard profile != .none, profile != .ascii else {
      return false
    }

    switch downsample(to: profile) {
    case .none:
      return false
    case .ansi16(let value):
      let n = value.rawValue
      let code = n < 8 ? 40 + n : 100 + (n - 8)
      output.write("\(ANSI.csi)\(code)m")
      return true
    case .ansi256(let value):
      output.write("\(ANSI.csi)48;5;\(value)m")
      return true
    case .trueColor(let rgb):
      output.write("\(ANSI.csi)48;2;\(rgb.r);\(rgb.g);\(rgb.b)m")
      return true
    }
  }

  /// Writes the underline-color SGR sequence for `profile` and reports whether color was emitted.
  @discardableResult
  public func emitUnderline(to output: inout some TextOutputStream, profile: ColorProfile) -> Bool {
    guard profile != .none, profile != .ascii else {
      return false
    }

    switch downsample(to: profile) {
    case .none:
      return false
    case .ansi16(let value):
      let n = value.rawValue
      let code = n < 8 ? 30 + n : 90 + (n - 8)
      output.write("\(ANSI.csi)58:5:\(code)m")
      return true
    case .ansi256(let value):
      output.write("\(ANSI.csi)58:5:\(value)m")
      return true
    case .trueColor(let rgb):
      output.write("\(ANSI.csi)58:2::\(rgb.r):\(rgb.g):\(rgb.b)m")
      return true
    }
  }

  /// Downsamples this color to match the requested terminal `profile`.
  public func downsample(to profile: ColorProfile) -> Color {
    switch profile {
    case .none, .ascii:
      return .none
    case .trueColor:
      return self
    case .ansi256:
      switch self {
      case .none:
        return .none
      case .ansi16(let value):
        return .ansi256(value.rawValue)
      case .ansi256:
        return self
      case .trueColor(let rgb):
        return .ansi256(rgbToAnsi256(rgb))
      }
    case .ansi16:
      switch self {
      case .none:
        return .none
      case .ansi16:
        return self
      case .ansi256(let value):
        return .ansi16(ansi256ToAnsi16(value))
      case .trueColor(let rgb):
        return .ansi16(rgbToAnsi16(rgb))
      }
    }
  }

  /// Converts this color to its nearest RGB representation.
  public func toRGB() -> RGB? {
    switch self {
    case .none:
      return nil
    case .ansi16(let value):
      return ansi256ToRGB(value.rawValue)
    case .ansi256(let value):
      return ansi256ToRGB(value)
    case .trueColor(let value):
      return value
    }
  }

  /// WCAG 2.1 relative luminance in `0...1`, or `nil` for `.none`.
  public var relativeLuminance: Double? {
    guard let rgb = toRGB() else { return nil }
    let r = linearizeChannel(rgb.r)
    let g = linearizeChannel(rgb.g)
    let b = linearizeChannel(rgb.b)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
  }

  /// Reports whether this color is perceptually dark based on WCAG relative luminance.
  public var isDark: Bool {
    (relativeLuminance ?? 0) < 0.179
  }

  /// Computes the WCAG 2.1 contrast ratio (`1.0...21.0`) between this color and `other`.
  public func contrastRatio(with other: Color) -> Double? {
    guard let l1 = relativeLuminance, let l2 = other.relativeLuminance else {
      return nil
    }
    let lighter = max(l1, l2)
    let darker = min(l1, l2)
    return (lighter + 0.05) / (darker + 0.05)
  }

  /// Picks whichever candidate foreground color achieves higher WCAG contrast against `self`.
  public func readableForeground(light: Color = .brightWhite, dark: Color = .black) -> Color {
    let lightRatio = contrastRatio(with: light) ?? 0
    let darkRatio = contrastRatio(with: dark) ?? 0
    return lightRatio >= darkRatio ? light : dark
  }
}

/// A color pair that resolves differently for light and dark terminal backgrounds.
public struct AdaptiveColor: Sendable, Equatable, Hashable {
  public var light: Color
  public var dark: Color

  public init(light: Color, dark: Color) {
    self.light = light
    self.dark = dark
  }

  /// Returns `dark` when the terminal background is dark, otherwise `light`.
  public func resolve(isDarkBackground: Bool) -> Color {
    isDarkBackground ? dark : light
  }
}

private func linearizeChannel(_ channel: UInt8) -> Double {
  let srgb = Double(channel) / 255.0
  if srgb <= 0.04045 {
    return srgb / 12.92
  }
  return pow((srgb + 0.055) / 1.055, 2.4)
}

/// Linearly interpolates two colors in RGB space.
public func blend(_ first: Color, _ second: Color, amount: Float) -> Color {
  guard let a = first.toRGB() else { return second }
  guard let b = second.toRGB() else { return first }
  let t = min(max(amount, 0), 1)
  return .rgb(
    lerpChannel(a.r, b.r, t),
    lerpChannel(a.g, b.g, t),
    lerpChannel(a.b, b.b, t)
  )
}

/// Moves a color toward white by `amount`.
public func lighten(_ value: Color, amount: Float) -> Color {
  blend(value, .rgb(255, 255, 255), amount: amount)
}

/// Moves a color toward black by `amount`.
public func darken(_ value: Color, amount: Float) -> Color {
  blend(value, .rgb(0, 0, 0), amount: amount)
}

/// Returns the RGB complement of `value`.
public func complementary(_ value: Color) -> Color {
  guard let rgb = value.toRGB() else { return .none }
  return .rgb(255 - rgb.r, 255 - rgb.g, 255 - rgb.b)
}

/// Returns `steps` colors interpolated across the supplied stops.
public func blend1D(steps: Int, stops: [Color]) throws(VividError) -> [Color] {
  if steps <= 0 {
    return []
  }
  guard !stops.isEmpty else {
    throw .noColorStops
  }
  if steps == 1 || stops.count == 1 {
    return Array(repeating: stops[0], count: steps)
  }

  var result: [Color] = []
  result.reserveCapacity(steps)
  let maxStop = Float(stops.count - 1)
  let denom = Float(steps - 1)

  for index in 0..<steps {
    let position = Float(index) / denom
    let scaled = position * maxStop
    let stopIndex = Int(scaled.rounded(.down))
    if stopIndex + 1 >= stops.count {
      result.append(stops[stops.count - 1])
    } else {
      result.append(
        blend(stops[stopIndex], stops[stopIndex + 1], amount: scaled - Float(stopIndex)))
    }
  }

  return result
}

/// Returns a row-major `width` by `height` gradient interpolated along `angleDegrees`.
public func blend2D(
  width: Int,
  height: Int,
  angleDegrees: Float,
  stops: [Color]
) throws(VividError) -> [Color] {
  if width <= 0 || height <= 0 {
    return []
  }
  guard !stops.isEmpty else {
    throw .noColorStops
  }

  let radians = angleDegrees * Float.pi / 180
  let cosAngle = cosf(radians)
  let sinAngle = sinf(radians)
  let diagonal = max(abs(cosAngle) * Float(width - 1) + abs(sinAngle) * Float(height - 1), 1)
  let maxStop = Float(stops.count - 1)

  var result: [Color] = []
  result.reserveCapacity(width * height)

  for y in 0..<height {
    for x in 0..<width {
      let projection = (Float(x) * cosAngle + Float(y) * sinAngle) / diagonal
      let clamped = min(max(projection, 0), 1)
      let position = clamped * maxStop
      let stopIndex = Int(position.rounded(.down))
      if stopIndex + 1 >= stops.count {
        result.append(stops[stops.count - 1])
      } else {
        result.append(
          blend(stops[stopIndex], stops[stopIndex + 1], amount: position - Float(stopIndex))
        )
      }
    }
  }

  return result
}

private func lerpChannel(_ a: UInt8, _ b: UInt8, _ amount: Float) -> UInt8 {
  let fa = Float(a)
  let fb = Float(b)
  return UInt8((fa + (fb - fa) * amount).rounded())
}

private func parseHexDigit(_ byte: UInt8) -> UInt8? {
  switch byte {
  case UInt8(ascii: "0")...UInt8(ascii: "9"):
    return byte - UInt8(ascii: "0")
  case UInt8(ascii: "a")...UInt8(ascii: "f"):
    return 10 + (byte - UInt8(ascii: "a"))
  case UInt8(ascii: "A")...UInt8(ascii: "F"):
    return 10 + (byte - UInt8(ascii: "A"))
  default:
    return nil
  }
}

private func parseHexByte(_ high: UInt8, _ low: UInt8) -> UInt8? {
  guard let hi = parseHexDigit(high), let lo = parseHexDigit(low) else {
    return nil
  }
  return (hi << 4) | lo
}

private func rgbToAnsi256(_ rgb: RGB) -> UInt8 {
  if rgb.r == rgb.g, rgb.g == rgb.b {
    if rgb.r < 8 {
      return 16
    }
    if rgb.r > 248 {
      return 231
    }
    let offset = UInt16(rgb.r - 8)
    let step = UInt8((offset * 24) / 247)
    return 232 + step
  }

  let r = UInt8((UInt16(rgb.r) * 5 + 127) / 255)
  let g = UInt8((UInt16(rgb.g) * 5 + 127) / 255)
  let b = UInt8((UInt16(rgb.b) * 5 + 127) / 255)
  return 16 + 36 * r + 6 * g + b
}

private let basicPalette: [RGB] = [
  RGB(r: 0, g: 0, b: 0),
  RGB(r: 128, g: 0, b: 0),
  RGB(r: 0, g: 128, b: 0),
  RGB(r: 128, g: 128, b: 0),
  RGB(r: 0, g: 0, b: 128),
  RGB(r: 128, g: 0, b: 128),
  RGB(r: 0, g: 128, b: 128),
  RGB(r: 192, g: 192, b: 192),
  RGB(r: 128, g: 128, b: 128),
  RGB(r: 255, g: 0, b: 0),
  RGB(r: 0, g: 255, b: 0),
  RGB(r: 255, g: 255, b: 0),
  RGB(r: 0, g: 0, b: 255),
  RGB(r: 255, g: 0, b: 255),
  RGB(r: 0, g: 255, b: 255),
  RGB(r: 255, g: 255, b: 255),
]

private let cubeLevels: [UInt8] = [0, 95, 135, 175, 215, 255]

private func ansi256ToRGB(_ value: UInt8) -> RGB {
  if value < basicPalette.count {
    return basicPalette[Int(value)]
  }
  if value >= 232 {
    let level = 8 + (value - 232) * 10
    return RGB(r: level, g: level, b: level)
  }
  let n = Int(value - 16)
  return RGB(
    r: cubeLevels[n / 36],
    g: cubeLevels[(n % 36) / 6],
    b: cubeLevels[n % 6]
  )
}

private func rgbToAnsi16(_ rgb: RGB) -> Ansi16 {
  let maxChannel = max(rgb.r, max(rgb.g, rgb.b))
  let minChannel = min(rgb.r, min(rgb.g, rgb.b))
  let bright = maxChannel >= 180

  if maxChannel < 40 {
    return bright ? .brightBlack : .black
  }

  if maxChannel - minChannel < 24 {
    if bright {
      return .brightWhite
    }
    if maxChannel < 96 {
      return .brightBlack
    }
    return .white
  }

  let rHi: UInt8 = rgb.r >= 128 ? 1 : 0
  let gHi: UInt8 = rgb.g >= 128 ? 2 : 0
  let bHi: UInt8 = rgb.b >= 128 ? 4 : 0
  let code = rHi | gHi | bHi
  let base: UInt8 = (bright && code != 0) ? 8 : 0
  return Ansi16(rawValue: base + code) ?? .black
}

private func ansi256ToAnsi16(_ value: UInt8) -> Ansi16 {
  if value < 16, let direct = Ansi16(rawValue: value) {
    return direct
  }
  return rgbToAnsi16(ansi256ToRGB(value))
}
