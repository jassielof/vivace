import Vivid

/// Styled metadata lines for help option and argument rows.
enum HelpMetadata {
  /// Metavar suffix for variadic positionals (`<paths>*`).
  static let variadicMetavarSuffix = "*"

  enum ValuesLayout {
    case comma
    case bullet
  }

  static func valuesLayout(style: AllowedValuesStyle, count: Int) -> ValuesLayout {
    switch style {
    case .auto: count <= 3 ? .comma : .bullet
    case .comma: .comma
    case .bulletList: .bullet
    }
  }

  static func isRepeatableFlag(_ flag: Flag) -> Bool {
    flag.valueType == .stringList || flag.valueType == .keyValueList
  }

  static func renderPositionalMetadata(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    arg: Positional,
    continuationPad: Int
  ) {
    if arg.variadic {
      renderTagLine(
        to: &output, profile: profile, pad: continuationPad, tags: ["Accepts multiple values"])
    }

    if let values = arg.allowedValues, !values.isEmpty {
      renderAllowedValues(
        to: &output,
        profile: profile,
        pad: continuationPad,
        values: values,
        labels: arg.allowedValueLabels,
        aliases: arg.allowedValueAliases,
        layout: valuesLayout(style: arg.allowedValuesStyle, count: values.count),
        defaultIndex: nil
      )
    }

    if !arg.defaultHint.isEmpty {
      renderMetaText(
        to: &output, profile: profile, pad: continuationPad, label: "Default",
        value: arg.defaultHint)
    }
  }

  /// One-line allowed-values summary for short help (no labels or defaults).
  static func renderPositionalValuesBrief(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    arg: Positional,
    continuationPad: Int
  ) {
    guard let values = arg.allowedValues, !values.isEmpty else { return }

    writeSpaces(continuationPad, to: &output)
    metaLabelStyle().render("Allowed", to: &output, profile: profile)
    output.write(": ")
    for (index, value) in values.enumerated() {
      if index > 0 { output.write(", ") }
      metaValueStyle().render(value, to: &output, profile: profile)
    }
    output.write("\n")
  }

  static func renderFlagMetadata(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    flag: Flag,
    isGlobal: Bool,
    continuationPad: Int,
    envName: String?
  ) {
    var tags: [String] = []
    if flag.required { tags.append("Required") }
    if isGlobal { tags.append("Global") }
    if isRepeatableFlag(flag) { tags.append("Repeatable") }

    if !tags.isEmpty {
      renderTagLine(to: &output, profile: profile, pad: continuationPad, tags: tags)
    }

    let defaultInList = defaultValueIndex(flag)

    if let values = flag.allowedValues {
      if flag.valueType == .keyValueList && flag.allowedKeys != nil {
        return
      }
      if !values.isEmpty {
        renderAllowedValues(
          to: &output,
          profile: profile,
          pad: continuationPad,
          values: values,
          labels: flag.allowedValueLabels,
          aliases: [],
          layout: valuesLayout(style: flag.allowedValuesStyle, count: values.count),
          defaultIndex: defaultInList
        )
      }
    }

    if let defaultValue = flag.defaultValue, defaultInList == nil {
      let formatted: String =
        switch defaultValue {
        case .bool(let v): v ? "true" : "false"
        case .string(let v): v
        case .int(let v): String(v)
        case .float(let v): formatNumber(v)
        case .enumValue(let v): v
        case .stringList: "set"
        }
      renderMetaText(
        to: &output, profile: profile, pad: continuationPad, label: "Default", value: formatted)
    }

    if let envName {
      renderMetaText(
        to: &output, profile: profile, pad: continuationPad, label: "Env", value: envName)
    }
  }

  private static func renderTagLine(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    pad: Int,
    tags: [String]
  ) {
    writeSpaces(pad, to: &output)
    for (index, tag) in tags.enumerated() {
      if index > 0 {
        metaLabelStyle().render(" · ", to: &output, profile: profile)
      }
      metaTagStyle().render(tag, to: &output, profile: profile)
    }
    output.write("\n")
  }

  private static func renderAllowedValues(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    pad: Int,
    values: [String],
    labels: [String]?,
    aliases: [AllowedValueAlias],
    layout: ValuesLayout,
    defaultIndex: Int?
  ) {
    switch layout {
    case .comma:
      writeSpaces(pad, to: &output)
      metaLabelStyle().render("Allowed", to: &output, profile: profile)
      output.write(": ")
      for (index, value) in values.enumerated() {
        if index > 0 { output.write(", ") }
        renderValueWithLabel(
          to: &output,
          profile: profile,
          value: value,
          labels: labels,
          aliases: aliases,
          index: index,
          isDefault: defaultIndex == index,
          valueWidth: 0
        )
      }
      output.write("\n")

    case .bullet:
      writeSpaces(pad, to: &output)
      metaLabelStyle().render("Allowed:", to: &output, profile: profile)
      output.write("\n")

      let valueWidth = values.reduce(0) { max($0, $1.utf8.count) }
      for (index, value) in values.enumerated() {
        writeSpaces(pad + 2, to: &output)
        metaLabelStyle().render("• ", to: &output, profile: profile)
        renderValueWithLabel(
          to: &output,
          profile: profile,
          value: value,
          labels: labels,
          aliases: aliases,
          index: index,
          isDefault: defaultIndex == index,
          valueWidth: valueWidth
        )
        output.write("\n")
      }
    }
  }

  private static func renderValueWithLabel(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    value: String,
    labels: [String]?,
    aliases: [AllowedValueAlias],
    index: Int,
    isDefault: Bool,
    valueWidth: Int
  ) {
    metaValueStyle().render(value, to: &output, profile: profile)

    if let labels, index < labels.count, !labels[index].isEmpty {
      writeSpaces(max(0, valueWidth - value.utf8.count) + 2, to: &output)
      metaLabelStyle().render(labels[index], to: &output, profile: profile)
    }

    renderAliasTag(to: &output, profile: profile, value: value, aliases: aliases)

    if isDefault {
      output.write(" ")
      metaTagStyle().render("(default)", to: &output, profile: profile)
    }
  }

  private static func renderAliasTag(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    value: String,
    aliases: [AllowedValueAlias]
  ) {
    let matching = aliases.filter { $0.of == value }.map(\.name)
    guard !matching.isEmpty else { return }
    let prefix = matching.count == 1 ? "(alias: " : "(aliases: "
    let note = prefix + matching.joined(separator: ", ") + ")"
    output.write(" ")
    metaTagStyle().render(note, to: &output, profile: profile)
  }

  private static func renderMetaText(
    to output: inout some TextOutputStream,
    profile: ColorProfile,
    pad: Int,
    label: String,
    value: String
  ) {
    writeSpaces(pad, to: &output)
    metaLabelStyle().render(label, to: &output, profile: profile)
    output.write(": ")
    metaValueStyle().render(value, to: &output, profile: profile)
    output.write("\n")
  }

  private static func defaultValueIndex(_ flag: Flag) -> Int? {
    guard case .enumValue(let name) = flag.defaultValue,
      let values = flag.allowedValues,
      !values.isEmpty
    else {
      return nil
    }
    return values.firstIndex(of: name)
  }

  static func formatNumber(_ value: Double) -> String {
    if value.isFinite && value.rounded(.towardZero) == value && abs(value) < 1e15 {
      return String(Int64(value))
    }
    return String(value)
  }

  static func metaLabelStyle() -> Style { Style().dim() }
  static func metaValueStyle() -> Style { Style().fg(.yellow) }
  static func metaTagStyle() -> Style { Style().dim().italic() }

  static func writeSpaces(_ count: Int, to output: inout some TextOutputStream) {
    if count > 0 {
      output.write(String(repeating: " ", count: count))
    }
  }
}
