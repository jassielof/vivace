import Testing

@testable import Vivid

@Suite("Components and Utilities")
struct ComponentsTests {
  // MARK: - Profile & Terminal

  @Test func profileFromEnvironmentPrefersTrueColorThenAnsi256() {
    #expect(ColorProfile.fromEnvironment(term: "dumb", colorterm: "truecolor") == .none)
    #expect(ColorProfile.fromEnvironment(term: "xterm", colorterm: "TrueColor") == .trueColor)
    #expect(ColorProfile.fromEnvironment(term: nil, colorterm: "24bit") == .trueColor)
    #expect(ColorProfile.fromEnvironment(term: "xterm-256color", colorterm: nil) == .ansi256)
  }

  @Test func profileDetectHonorsAccessibilityAndForceEnvVars() {
    #expect(ColorProfile.detect(environment: ["NO_COLOR": "1"], isTTY: true) == .none)
    #expect(
      ColorProfile.detect(environment: ["NO_COLOR": "", "TERM": "xterm-256color"], isTTY: true)
        == .ansi256
    )
    #expect(ColorProfile.detect(environment: ["FORCE_COLOR": "0"], isTTY: true) == .none)
    #expect(ColorProfile.detect(environment: ["FORCE_COLOR": "1"], isTTY: false) == .ansi16)
    #expect(ColorProfile.detect(environment: ["FORCE_COLOR": "2"], isTTY: false) == .ansi256)
    #expect(ColorProfile.detect(environment: ["FORCE_COLOR": "3"], isTTY: false) == .trueColor)
    #expect(
      ColorProfile.detect(environment: ["CLICOLOR_FORCE": "1", "TERM": "dumb"], isTTY: false)
        == .ansi16
    )
    #expect(ColorProfile.detect(environment: ["CLICOLOR": "0"], isTTY: true) == .none)
  }

  @Test func terminalWidthNeverReportsZero() {
    #expect(Terminal.terminalWidth() > 0)
  }

  // MARK: - Canvas, Ranges, Runes, Whitespace

  @Test func canvasRendersCellGrid() throws {
    var canvas = Canvas(width: 3, height: 2)
    try canvas.set(x: 1, y: 0, "X")
    #expect(canvas.render() == " X \n   ")
  }

  @Test func styleRangesAppliesVisibleCellRange() throws {
    let rendered = try styleRanges(
      "a好b",
      ranges: [StyleRange(start: 1, end: 3, style: Style().bold())],
      profile: .ansi16
    )
    #expect(rendered == "a\u{1B}[1m好\u{1B}[0mb")
  }

  @Test func styleRunesStylesSelectedCodepoints() {
    let rendered = styleRunes("abc", indices: [1], style: Style().bold(), profile: .ansi16)
    #expect(rendered == "a\u{1B}[1mb\u{1B}[0mc")
  }

  @Test func fillWhitespaceRendersStyledWhitespace() {
    let result = fillWhitespace(glyph: "·", count: 3, style: Style().bold(), profile: .ansi16)
    #expect(result == "\u{1B}[1m···\u{1B}[0m")
  }

  // MARK: - List

  @Test func listRendersBulletItems() {
    #expect(renderList(["alpha", "beta"]) == "• alpha\n• beta")
    #expect(renderList(["alpha", "beta"], options: ListOptions(style: .dash)) == "- alpha\n- beta")
    #expect(renderList(["Glitter", "Masks", "Drums"]) == "• Glitter\n• Masks\n• Drums")
  }

  @Test func listRendersAlignedArabicMarkers() {
    let rendered = renderList(
      ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"],
      options: ListOptions(style: .arabic)
    )
    #expect(
      rendered
        == """
         1. one
         2. two
         3. three
         4. four
         5. five
         6. six
         7. seven
         8. eight
         9. nine
        10. ten
        """
    )
  }

  @Test func listRendersAlphabetAndRomanMarkers() {
    #expect(listMarker(for: .alphabet, index: 0) == "A.")
    #expect(listMarker(for: .alphabet, index: 25) == "Z.")
    #expect(listMarker(for: .alphabet, index: 26) == "AA.")
    #expect(listMarker(for: .roman, index: 0) == "I.")
    #expect(listMarker(for: .roman, index: 8) == "IX.")
    #expect(listMarker(for: .roman, index: 39) == "XL.")
  }

  @Test func listRendersAlphabetRolloverAndRomanAlignment() {
    let alphabet = renderList(
      [
        "a", "b", "c", "d", "e", "f", "g", "h", "i",
        "j", "k", "l", "m", "n", "o", "p", "q", "r",
        "s", "t", "u", "v", "w", "x", "y", "z", "aa",
      ],
      options: ListOptions(style: .alphabet)
    )
    #expect(alphabet.contains(" A. a"))
    #expect(alphabet.contains(" Z. z"))
    #expect(alphabet.hasSuffix("AA. aa"))

    let roman = renderList(
      ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"],
      options: ListOptions(style: .roman)
    )
    #expect(
      roman
        == """
           I. one
          II. two
         III. three
          IV. four
           V. five
          VI. six
         VII. seven
        VIII. eight
          IX. nine
           X. ten
        """
    )
  }

  @Test func listAlignsMultilineContinuations() {
    #expect(
      renderList(["first line\nsecond line"], options: ListOptions(style: .dash))
        == "- first line\n  second line"
    )
    #expect(
      renderList(
        ["short", "first line\nsecond line\nthird line"],
        options: ListOptions(style: .arabic)
      )
        == "1. short\n2. first line\n   second line\n   third line"
    )
  }

  @Test func listStylesMarkerAndItemIndependently() {
    let rendered = renderList(
      ["ok"],
      options: ListOptions(
        style: .dash,
        markerStyle: Style().fg(.green),
        itemStyle: Style().bold(),
        colorProfile: .ansi16
      )
    )
    #expect(rendered == "\u{1B}[32m-\u{1B}[0m \u{1B}[1mok\u{1B}[0m")
  }

  @Test func listRendersNestedItems() {
    let items = [
      ListItem("prepare", children: [ListItem("mask"), ListItem("drums")]),
      ListItem("parade"),
    ]
    #expect(
      renderListItems(items, options: ListOptions(style: .dash))
        == "- prepare\n  - mask\n  - drums\n- parade"
    )
  }

  // MARK: - Table

  @Test func asciiTablePlain() throws {
    let rendered = try renderASCIITable(
      headers: ["ALIAS", "COMMIT"],
      rows: [["docent", "67bf0813"]]
    )
    #expect(
      rendered
        == "+--------+----------+\n| ALIAS  | COMMIT   |\n+--------+----------+\n| docent | 67bf0813 |\n+--------+----------+\n"
    )
  }

  @Test func asciiTableUTF8WidthPadding() throws {
    let rendered = try renderASCIITable(headers: ["名", "x"], rows: [["你好", "y"]])
    #expect(rendered.contains("| 你好"))
  }

  @Test func asciiTableANSICellWidthPadding() throws {
    let rendered = try renderASCIITable(
      headers: ["Name", "State"],
      rows: [["\u{1B}[31mapi\u{1B}[0m", "ok"], ["worker", "warn"]]
    )
    #expect(
      rendered
        == "+--------+-------+\n| Name   | State |\n+--------+-------+\n| \u{1B}[31mapi\u{1B}[0m    | ok    |\n| worker | warn  |\n+--------+-------+\n"
    )
  }

  @Test func asciiTableStyledHeaderExactOutput() throws {
    let rendered = try renderASCIITableStyled(
      headers: ["Name", "Status"],
      rows: [["api", "ok"]],
      colorProfile: .ansi16
    )
    #expect(
      rendered
        == "+------+--------+\n| \u{1B}[1mName\u{1B}[0m | \u{1B}[1mStatus\u{1B}[0m |\n+------+--------+\n| api  | ok     |\n+------+--------+\n"
    )
  }

  @Test func markdownTableExactAndEscaping() throws {
    let rendered = try renderTable(
      headers: ["Name", "Status"],
      rows: [["api", "ok"]],
      style: .markdown
    )
    #expect(rendered == "| Name | Status |\n|------|--------|\n| api  | ok     |\n")

    let escaped = try renderTable(
      headers: ["A"],
      rows: [["one|two\\three"]],
      style: .markdown
    )
    #expect(escaped.contains("one\\|two\\\\three"))

    let single = try renderTable(headers: ["Name"], rows: [["Vivid"]], style: .markdown)
    #expect(single == "| Name  |\n|-------|\n| Vivid |\n")
  }

  @Test func unicodeTableExactOutput() throws {
    let rendered = try renderTable(
      headers: ["名", "Status"],
      rows: [["你好", "ok"]],
      style: .unicode
    )
    #expect(
      rendered
        == "┌──────┬────────┐\n│ 名   │ Status │\n├──────┼────────┤\n│ 你好 │ ok     │\n└──────┴────────┘\n"
    )
  }

  @Test func styledTableBoldsOnlyHeaderCells() throws {
    let rendered = try renderTableStyled(
      headers: ["Name", "Status"],
      rows: [["api", "ok"]],
      colorProfile: .ansi16,
      style: .ascii
    )
    #expect(rendered.contains("\u{1B}[1mName\u{1B}[0m"))
    #expect(rendered.contains("\u{1B}[1mStatus\u{1B}[0m"))
    #expect(!rendered.contains("\u{1B}[1mapi\u{1B}[0m"))
  }

  @Test func tableRejectsMismatchedColumnCount() {
    #expect(throws: VividError.tableColumnCountMismatch) {
      try renderTable(headers: ["Name", "Status"], rows: [["api"]], style: .ascii)
    }
  }

  @Test func tableSupportsUTF8MarkdownMaxCellWidthAlignmentsAndRounded() throws {
    let md = try renderTable(
      headers: ["Item", "Count"],
      rows: [["café 你好", "7"]],
      options: TableOptions(style: .markdown, alignments: [.left, .right])
    )
    #expect(md.contains("café 你好"))
    #expect(md.contains("|------:|"))

    let truncated = try renderTable(
      headers: ["Name"],
      rows: [["abcdefghij"]],
      options: TableOptions(style: .rounded, maxCellWidth: 5)
    )
    #expect(truncated.hasPrefix("╭"))
    #expect(truncated.contains("abcd…"))
    #expect(truncated.contains("╰"))
  }

  // MARK: - Tree

  @Test func treeRendersNestedAndHiddenNodes() {
    let root = TreeNode(
      "root",
      children: [
        TreeNode("one"),
        TreeNode("two", children: [TreeNode("leaf")]),
        TreeNode("hidden", isHidden: true),
      ]
    )
    #expect(renderTree(root) == "root\n├── one\n└── two\n    └── leaf")
  }

  @Test func treeAlignsMultilineLabelsUnderBranch() {
    let root = TreeNode(
      "root",
      children: [
        TreeNode("one\nmore", children: [TreeNode("leaf")]),
        TreeNode("two\nmore"),
      ]
    )
    #expect(
      renderTree(root)
        == "root\n├── one\n│   more\n│   └── leaf\n└── two\n    more"
    )
  }

  @Test func treeSupportsRoundedBranchesAndIndependentStyles() {
    let rounded = renderTree(
      TreeNode("root", children: [TreeNode("a"), TreeNode("b")]),
      options: .rounded
    )
    #expect(rounded == "root\n├── a\n╰── b")

    let styled = renderTree(
      TreeNode("r", children: [TreeNode("a")]),
      options: TreeOptions(
        rootStyle: Style().bold(),
        itemStyle: Style().italic(),
        enumeratorStyle: Style().dim(),
        colorProfile: .ansi16
      )
    )
    #expect(styled == "\u{1B}[1mr\u{1B}[0m\n\u{1B}[2m└── \u{1B}[0m\u{1B}[3ma\u{1B}[0m")
  }
}

@Test func componentStyleCallbacks() throws {
  let expanded = Style().transform { "[" + $0 + "]" }
  let table = try renderTable(headers: ["A", "B"], rows: [["a", "b"], ["c", "d"]]) { row, column in
    row == 1 && column == 0 ? expanded : Style()
  }
  #expect(table.contains("│ [c] │ d │"))
  #expect(Set(table.split(separator: "\n").map { ansiDisplayWidth(String($0)) }).count == 1)

  let root = TreeNode(
    "r",
    children: [
      TreeNode("hidden", isHidden: true), TreeNode("a", children: [TreeNode("b\nc")]),
    ])
  var depths: [Int] = []
  let tree = renderTree(root) { _, depth in
    depths.append(depth)
    return depth == 2 ? expanded : Style()
  }
  #expect(depths == [1, 2])
  #expect(tree == "r\n└── a\n    └── [b]\n        [c]")

  let list = renderList(
    ["a", "b"], options: ListOptions(itemStyleProvider: { $0 == 1 ? expanded : Style() }))
  #expect(list.contains("[b]") && !list.contains("[a]"))
}

@Test func streamingTableMatchesStringRendering() throws {
  let options = TableOptions(style: .rounded, maxCellWidth: 4, alignments: [.right])
  let rows = [["abcdef"], ["界"]]
  var output = "prefix"
  try renderTable(headers: ["A"], rows: rows, options: options, to: &output)
  let expected = try renderTable(headers: ["A"], rows: rows, options: options)
  #expect(output == "prefix" + expected)
}
