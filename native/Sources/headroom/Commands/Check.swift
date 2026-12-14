import HeadroomCore

enum CheckCommand {
  static let CODES: [String: Int32] = ["go": 0, "light": 10, "stop": 20]

  static func run(_ c: CLI) throws {
    let r = StatusCommand.result(c)
    c.out(Store.verdictLine(r))
    c.exitCode = CODES[r["verdict"].jsText] ?? 0
  }
}
