/// Styles selected UTF-8 codepoint (Unicode scalar) indexes and leaves all other text plain.
public func styleRunes(
  _ input: String,
  indices: [Int],
  style: Style,
  profile: ColorProfile
) -> String {
  let targetSet = Set(indices)
  var out = ""
  for (scalarIndex, scalar) in input.unicodeScalars.enumerated() {
    let text = String(scalar)
    if targetSet.contains(scalarIndex) {
      style.render(text, to: &out, profile: profile)
    } else {
      out.append(text)
    }
  }
  return out
}
