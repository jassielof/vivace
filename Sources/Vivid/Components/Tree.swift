/// A tree node holding a label, optional children, and visibility state.
public struct TreeNode: Sendable, Equatable {
  public var label: String
  public var children: [TreeNode]
  public var isHidden: Bool

  public init(_ label: String, children: [TreeNode] = [], isHidden: Bool = false) {
    self.label = label
    self.children = children
    self.isHidden = isHidden
  }
}

/// Configuration for tree glyphs and styling.
public struct TreeOptions: Sendable, Equatable {
  public var tee: String
  public var last: String
  public var pipe: String
  public var space: String
  public var rootStyle: Style
  public var itemStyle: Style
  public var enumeratorStyle: Style
  public var indenterStyle: Style
  public var colorProfile: ColorProfile

  /// Rounded branches, matching Lip Gloss's `RoundedEnumerator`.
  public static let rounded = TreeOptions(last: "╰── ")

  public init(
    tee: String = "├── ",
    last: String = "└── ",
    pipe: String = "│   ",
    space: String = "    ",
    rootStyle: Style = Style(),
    itemStyle: Style = Style(),
    enumeratorStyle: Style = Style(),
    indenterStyle: Style = Style(),
    colorProfile: ColorProfile = .none
  ) {
    self.tee = tee
    self.last = last
    self.pipe = pipe
    self.space = space
    self.rootStyle = rootStyle
    self.itemStyle = itemStyle
    self.enumeratorStyle = enumeratorStyle
    self.indenterStyle = indenterStyle
    self.colorProfile = colorProfile
  }
}

/// Renders every visible node beneath `root`.
///
/// Labels may span several lines; continuation lines are aligned under the label.
public func renderTree(_ root: TreeNode, options: TreeOptions = TreeOptions()) -> String {
  renderTree(root, options: options) { _, _ in options.itemStyle }
}

/// Selects a style once per visible child. Direct children have depth one.
public func renderTree(
  _ root: TreeNode, options: TreeOptions = TreeOptions(),
  itemStyle: (TreeNode, Int) -> Style
) -> String {
  var out = ""
  options.rootStyle.render(root.label, to: &out, profile: options.colorProfile)
  var prefixParts: [String] = []
  renderChildren(
    root.children, options: options, itemStyle: itemStyle, prefixParts: &prefixParts, into: &out)
  return out
}

private func renderChildren(
  _ children: [TreeNode],
  options: TreeOptions,
  itemStyle: (TreeNode, Int) -> Style,
  prefixParts: inout [String],
  into out: inout String
) {
  guard let lastVisible = children.lastIndex(where: { !$0.isHidden }) else {
    return
  }

  for (index, child) in children.enumerated() where !child.isHidden {
    renderNode(
      child,
      isLast: index == lastVisible,
      options: options,
      itemStyle: itemStyle,
      prefixParts: &prefixParts,
      into: &out
    )
  }
}

private func renderNode(
  _ node: TreeNode,
  isLast: Bool,
  options: TreeOptions,
  itemStyle: (TreeNode, Int) -> Style,
  prefixParts: inout [String],
  into out: inout String
) {
  let branch = isLast ? options.last : options.tee
  let continuation = isLast ? options.space : options.pipe
  let prefix = prefixParts.joined()
  let style = itemStyle(node, prefixParts.count + 1)

  var first = true
  for line in node.label.split(separator: "\n", omittingEmptySubsequences: false) {
    out.append("\n")
    out.append(prefix)
    if first {
      renderSegment(options.enumeratorStyle, branch, profile: options.colorProfile, into: &out)
    } else {
      renderSegment(options.indenterStyle, continuation, profile: options.colorProfile, into: &out)
    }
    renderSegment(style, String(line), profile: options.colorProfile, into: &out)
    first = false
  }

  var segment = ""
  options.indenterStyle.render(continuation, to: &segment, profile: options.colorProfile)
  prefixParts.append(segment)
  renderChildren(
    node.children, options: options, itemStyle: itemStyle, prefixParts: &prefixParts, into: &out)
  prefixParts.removeLast()
}

private func renderSegment(
  _ style: Style,
  _ text: String,
  profile: ColorProfile,
  into out: inout String
) {
  guard !text.isEmpty else { return }
  style.render(text, to: &out, profile: profile)
}
