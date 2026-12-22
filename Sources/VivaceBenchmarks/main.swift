import Vivace

import Vivid

func benchmark(_ name: String, _ operation: (Int) throws -> Int) rethrows {
  let iterations = 10_000
  var checksum = 0
  for i in 0..<500 { checksum += try operation(i) }
  var samples: [Duration] = []
  for _ in 0..<7 {
    let elapsed = try ContinuousClock().measure {
      for i in 0..<iterations { checksum += try operation(i) }
    }
    samples.append(elapsed / iterations)
  }
  print(name, samples.sorted()[3], "per operation, checksum", checksum)
}
let root = Command(name: "tool")
try root.addSubcommand(name: "build")
try root.addSubcommand(name: "test")
let arguments = [["build", "--help"], ["test", "--help"]]
try benchmark("Parse subcommand help") { i in
  let context = try Parser.parse(root: root, argv: arguments[i % 2], environment: [:])
  return context.command.name.utf8.count + (context.helpRequested ? 1 : 0)
}
let lines = ["Deploy the project ", "Build the package "].map { String(repeating: $0, count: 12) }
benchmark("ASCII width") { utf8DisplayWidth(lines[$0 % 2]) }
let styled = lines.map { "\u{1B}[32m🚀 開始 \($0)\u{1B}[0m" }
benchmark("ANSI and Unicode width") { ansiDisplayWidth(styled[$0 % 2]) }
try benchmark("Wrap at 60 columns") { try wrap(lines[$0 % 2], width: 60).utf8.count }
