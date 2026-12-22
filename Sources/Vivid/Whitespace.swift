/// Returns `count` copies of `glyph`, optionally rendered with `style`.
public func fillWhitespace(
  glyph: String,
  count: Int,
  style: Style = Style(),
  profile: ColorProfile = .none
) -> String {
  guard count > 0 else { return "" }
  let raw = String(repeating: glyph, count: count)
  return style.render(raw, profile: profile)
}
