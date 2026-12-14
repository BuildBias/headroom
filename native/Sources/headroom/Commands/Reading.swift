import HeadroomCore

enum ReadingCommand {
  static func run(_ c: CLI) throws {
    c.out(StatusCommand.result(c).stringify(2))
  }
}
