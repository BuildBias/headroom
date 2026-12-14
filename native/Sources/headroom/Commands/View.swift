import HeadroomCore

enum ViewCommand {
  static func run(_ c: CLI) throws {
    let port = c.opt("--port") ?? "4700"
    guard re("^\\d+$").test(port), let n = Double(port), n <= 65535 else {
      return c.fail("--port needs a port number (0 to 65535; 0 picks a free one)")
    }
    View.serve(port: Int(n), stay: c.flags.contains("--stay"), limits: c.limits, types: c.types)
  }
}
