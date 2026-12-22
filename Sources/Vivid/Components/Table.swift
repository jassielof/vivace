/// Visual style for rendered tables.
public enum TableStyle: Sendable, Equatable, Hashable {
  /// `+---+` grid; safe on legacy Windows code pages.
  case ascii
  /// GitHub-flavored Markdown pipe table with `|---|` separator row.
  case markdown
  /// Light box drawing (`┌┬┐│─┼└┴┘`). UTF-8; Windows console is prepared automatically.
  case unicode
  /// Rounded box drawing (`╭┬╮│─┼╰┴╯`). UTF-8; Windows console is prepared automatically.
  case rounded
}

/// Configuration for table rendering.
public struct TableOptions: Sendable, Equatable {
  public var style: TableStyle
  public var colorProfile: ColorProfile
  public var maxCellWidth: Int?
  public var alignments: [HorizontalAlignment]

  public init(
    style: TableStyle = .unicode,
    colorProfile: ColorProfile = .none,
    maxCellWidth: Int? = nil,
    alignments: [HorizontalAlignment] = []
  ) {
    self.style = style
    self.colorProfile = colorProfile
    self.maxCellWidth = maxCellWidth
    self.alignments = alignments
  }
}

/// Renders a table with the supplied `options` and returns the formatted string.
public func renderTable(
  headers: [String],
  rows: [[String]],
  options: TableOptions
) throws(VividError) -> String {
  var out = ""
  try renderTable(headers: headers, rows: rows, options: options, to: &out)
  return out
}

/// Styles single-line body cells before truncation and column measurement.
/// Both indices start at zero. Headers keep the table's default styling.
public func renderTable(
  headers: [String],
  rows: [[String]],
  options: TableOptions = TableOptions(),
  cellStyle: (Int, Int) -> Style
) throws(VividError) -> String {
  guard !headers.isEmpty else { return "" }
  guard rows.allSatisfy({ $0.count == headers.count }) else {
    throw .tableColumnCountMismatch
  }
  let styled = rows.enumerated().map { row, cells in
    cells.enumerated().map { column, text in
      cellStyle(row, column).render(text, profile: options.colorProfile)
    }
  }
  return try renderTable(headers: headers, rows: styled, options: options)
}

/// Renders an unstyled table to a string.
public func renderTable(
  headers: [String],
  rows: [[String]],
  style: TableStyle = .unicode
) throws(VividError) -> String {
  try renderTableStyled(headers: headers, rows: rows, colorProfile: .none, style: style)
}

/// Renders a table to a string. Header row uses bold when `colorProfile` is not `.none`.
public func renderTableStyled(
  headers: [String],
  rows: [[String]],
  colorProfile: ColorProfile,
  style: TableStyle = .unicode
) throws(VividError) -> String {
  var out = ""
  try renderTableStyled(
    headers: headers,
    rows: rows,
    to: &out,
    colorProfile: colorProfile,
    style: style
  )
  return out
}

/// Renders a table to `output`. Header row uses bold when `colorProfile` is not `.none`.
public func renderTableStyled(
  headers: [String],
  rows: [[String]],
  to output: inout some TextOutputStream,
  colorProfile: ColorProfile,
  style: TableStyle = .unicode
) throws(VividError) {
  try renderTable(
    headers: headers,
    rows: rows,
    options: TableOptions(style: style, colorProfile: colorProfile),
    to: &output
  )
}

/// Renders an ASCII `+---+` table to a string.
public func renderASCIITable(headers: [String], rows: [[String]]) throws(VividError) -> String {
  try renderTable(headers: headers, rows: rows, style: .ascii)
}

/// Renders an ASCII `+---+` table with styled header row.
public func renderASCIITableStyled(
  headers: [String],
  rows: [[String]],
  colorProfile: ColorProfile
) throws(VividError) -> String {
  try renderTableStyled(headers: headers, rows: rows, colorProfile: colorProfile, style: .ascii)
}

/// Streams a table with all layout and styling options to the supplied output.
public func renderTable(
  headers: [String],
  rows: [[String]],
  options: TableOptions,
  to output: inout some TextOutputStream
) throws(VividError) {
  guard !headers.isEmpty else { return }

  for row in rows where row.count != headers.count {
    throw .tableColumnCountMismatch
  }

  if options.style == .unicode || options.style == .rounded {
    Terminal.prepareWindowsConsoleIfNeeded(.stdout)
  }

  let preparedHeaders: [String]
  let preparedRows: [[String]]
  if let maxWidth = options.maxCellWidth, maxWidth > 0 {
    preparedHeaders = headers.map { truncateANSI($0, cells: maxWidth) }
    preparedRows = rows.map { row in row.map { truncateANSI($0, cells: maxWidth) } }
  } else {
    preparedHeaders = headers
    preparedRows = rows
  }

  let widths = computeWidths(headers: preparedHeaders, rows: preparedRows)

  switch options.style {
  case .ascii:
    renderBoxGrid(
      to: &output,
      headers: preparedHeaders,
      rows: preparedRows,
      widths: widths,
      alignments: options.alignments,
      colorProfile: options.colorProfile,
      border: .ascii
    )
  case .markdown:
    renderMarkdownGrid(
      to: &output,
      headers: preparedHeaders,
      rows: preparedRows,
      widths: widths,
      alignments: options.alignments,
      colorProfile: options.colorProfile
    )
  case .unicode:
    renderBoxGrid(
      to: &output,
      headers: preparedHeaders,
      rows: preparedRows,
      widths: widths,
      alignments: options.alignments,
      colorProfile: options.colorProfile,
      border: .normal
    )
  case .rounded:
    renderBoxGrid(
      to: &output,
      headers: preparedHeaders,
      rows: preparedRows,
      widths: widths,
      alignments: options.alignments,
      colorProfile: options.colorProfile,
      border: .rounded
    )
  }
}

private func computeWidths(headers: [String], rows: [[String]]) -> [Int] {
  var widths = headers.map(ansiDisplayWidth)
  for row in rows {
    for (index, cell) in row.enumerated() {
      widths[index] = max(widths[index], ansiDisplayWidth(cell))
    }
  }
  return widths
}

private func alignmentForColumn(_ alignments: [HorizontalAlignment], index: Int)
  -> HorizontalAlignment
{
  index < alignments.count ? alignments[index] : .left
}

private func paddingCounts(extra: Int, alignment: HorizontalAlignment) -> (left: Int, right: Int) {
  guard extra > 0 else { return (0, 0) }
  switch alignment {
  case .left:
    return (0, extra)
  case .center:
    let left = extra / 2
    return (left, extra - left)
  case .right:
    return (extra, 0)
  }
}

private func writePaddedHeaderCell(
  _ header: String,
  columnWidth: Int,
  alignment: HorizontalAlignment,
  colorProfile: ColorProfile,
  to output: inout some TextOutputStream
) {
  let pad = paddingCounts(extra: columnWidth - ansiDisplayWidth(header), alignment: alignment)
  if pad.left > 0 { output.write(String(repeating: " ", count: pad.left)) }
  if colorProfile == .none {
    output.write(header)
  } else {
    Style().bold().render(header, to: &output, profile: colorProfile)
  }
  if pad.right > 0 { output.write(String(repeating: " ", count: pad.right)) }
}

private func writePaddedBodyCell(
  _ cell: String,
  columnWidth: Int,
  alignment: HorizontalAlignment,
  to output: inout some TextOutputStream
) {
  let pad = paddingCounts(extra: columnWidth - ansiDisplayWidth(cell), alignment: alignment)
  if pad.left > 0 { output.write(String(repeating: " ", count: pad.left)) }
  output.write(cell)
  if pad.right > 0 { output.write(String(repeating: " ", count: pad.right)) }
}

private func writeMarkdownCell(
  _ cell: String,
  columnWidth: Int,
  alignment: HorizontalAlignment,
  to output: inout some TextOutputStream
) {
  let pad = paddingCounts(extra: columnWidth - ansiDisplayWidth(cell), alignment: alignment)
  if pad.left > 0 { output.write(String(repeating: " ", count: pad.left)) }
  var escaped = ""
  escaped.reserveCapacity(cell.utf8.count)
  for scalar in cell.unicodeScalars {
    switch scalar {
    case "|":
      escaped.append("\\|")
    case "\\":
      escaped.append("\\\\")
    case "\n":
      escaped.append("<br>")
    default:
      escaped.unicodeScalars.append(scalar)
    }
  }
  output.write(escaped)
  if pad.right > 0 { output.write(String(repeating: " ", count: pad.right)) }
}

private func renderBoxGrid(
  to output: inout some TextOutputStream,
  headers: [String],
  rows: [[String]],
  widths: [Int],
  alignments: [HorizontalAlignment],
  colorProfile: ColorProfile,
  border: Border
) {
  writeBorderRule(
    widths,
    left: border.topLeft,
    mid: border.middleTop,
    right: border.topRight,
    horizontal: border.top,
    to: &output
  )
  output.write(border.left)
  for (index, (header, cw)) in zip(headers, widths).enumerated() {
    output.write(" ")
    writePaddedHeaderCell(
      header,
      columnWidth: cw,
      alignment: alignmentForColumn(alignments, index: index),
      colorProfile: colorProfile,
      to: &output
    )
    output.write(" ")
    output.write(border.right)
  }
  output.write("\n")
  writeBorderRule(
    widths,
    left: border.middleLeft,
    mid: border.middle,
    right: border.middleRight,
    horizontal: border.top,
    to: &output
  )
  for row in rows {
    output.write(border.left)
    for (index, (cell, cw)) in zip(row, widths).enumerated() {
      output.write(" ")
      writePaddedBodyCell(
        cell,
        columnWidth: cw,
        alignment: alignmentForColumn(alignments, index: index),
        to: &output
      )
      output.write(" ")
      output.write(border.right)
    }
    output.write("\n")
  }
  writeBorderRule(
    widths,
    left: border.bottomLeft,
    mid: border.middleBottom,
    right: border.bottomRight,
    horizontal: border.bottom,
    to: &output
  )
}

private func writeBorderRule(
  _ widths: [Int],
  left: String,
  mid: String,
  right: String,
  horizontal: String,
  to output: inout some TextOutputStream
) {
  output.write(left)
  for (index, cw) in widths.enumerated() {
    output.write(String(repeating: horizontal, count: cw + 2))
    output.write(index + 1 < widths.count ? mid : right)
  }
  output.write("\n")
}

private func renderMarkdownGrid(
  to output: inout some TextOutputStream,
  headers: [String],
  rows: [[String]],
  widths: [Int],
  alignments: [HorizontalAlignment],
  colorProfile: ColorProfile
) {
  output.write("|")
  for (index, (header, cw)) in zip(headers, widths).enumerated() {
    output.write(" ")
    writePaddedHeaderCell(
      header,
      columnWidth: cw,
      alignment: alignmentForColumn(alignments, index: index),
      colorProfile: colorProfile,
      to: &output
    )
    output.write(" |")
  }
  output.write("\n|")
  for (index, cw) in widths.enumerated() {
    let total = max(3, cw + 2)
    switch alignmentForColumn(alignments, index: index) {
    case .left:
      output.write(String(repeating: "-", count: total))
    case .center:
      output.write(":")
      output.write(String(repeating: "-", count: max(1, total - 2)))
      output.write(":")
    case .right:
      output.write(String(repeating: "-", count: max(2, total - 1)))
      output.write(":")
    }
    output.write("|")
  }
  output.write("\n")
  for row in rows {
    output.write("|")
    for (index, (cell, cw)) in zip(row, widths).enumerated() {
      output.write(" ")
      writeMarkdownCell(
        cell,
        columnWidth: cw,
        alignment: alignmentForColumn(alignments, index: index),
        to: &output
      )
      output.write(" |")
    }
    output.write("\n")
  }
}
