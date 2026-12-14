import HeadroomCore

enum LastCommand {
  static func run(_ c: CLI) throws {
    let digits = re("^\\d+$")
    let n = c.flags.enumerated().first { i, f in digits.test(f) && !(i > 0 && ["--session", "--type"].contains(c.flags[i - 1])) }?.element
    var whereSQL: [String] = [], args: [JSON] = []
    if let s = c.opt("--session"), !s.isEmpty {
      whereSQL.append("session LIKE ?")
      args.append(.string("\(s)%"))
    }
    if let t = c.opt("--type"), !t.isEmpty {
      whereSQL.append("type = ?")
      args.append(.string(t))
    }
    let limit = n.flatMap { Double($0) }.map { $0 > Double(Int.max) ? -1 : Int($0) } ?? 5
    let list = try Store.rows(try Store.open(), whereSQL.isEmpty ? "" : "WHERE \(whereSQL.joined(separator: " AND "))", args, limit)
    c.say(.array(list), Report.lastText(list))
  }
}
