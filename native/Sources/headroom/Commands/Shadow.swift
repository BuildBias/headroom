import HeadroomCore

enum ShadowCommand {
  static func run(_ c: CLI) throws {
    let data = try Shadow.shadowReport(try Store.open(), c.limits)
    c.say(data, Shadow.shadowText(data))
  }
}
