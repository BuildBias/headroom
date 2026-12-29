import Foundation

public enum Servers {
  static let DATABASE = re("^(redis|valkey|postgres|mysql|mariadb|mongo|memcached|clickhouse|cockroach|influx|etcd)")

  public static func ends(_ type: String) -> Bool { Types.SEED.contains { $0.0 == type } }

  static func isKnown(_ db: Database, _ type: String, _ key: String?, _ limits: JSON) throws -> Bool? {
    if ends(type) { return false }
    guard let key else { return nil }
    if try db.prepare("SELECT 1 FROM commands WHERE key = ? AND server = 1").get(.string(key)) != nil { return true }
    let finish = try db.prepare("""
      SELECT 1 FROM ledger WHERE cmd_key = ? AND status = 'done' AND exit_code = 0 AND COALESCE(instant_fail, 0) = 0 AND server IS NULL AND COALESCE(quiet_max_s, 0) < ? LIMIT 1
      """).get(.string(key), limits["queue"]["stallSeconds"])
    return finish == nil ? nil : false
  }

  public static func text(_ ports: [Int]) -> JSON { ports.isEmpty ? .null : .string(ports.map(String.init).joined(separator: ",")) }

  static func ports(_ text: JSON) -> JSON { .array((text.asString ?? "").split(separator: ",").compactMap { Double($0) }.map { .number($0) }) }

  public static func line(_ ports: JSON, _ upS: JSON) -> String { "\(ports.array.map { ":\($0)" }.joined(separator: " ")), up \(Format.roughSpan(upS))" }

  static func row(_ id: JSON, _ label: JSON, _ project: JSON, _ session: JSON, _ elapsedS: JSON, _ ports: JSON, _ mb: JSON, _ program: String) -> JSON {
    [
      "id": id, "label": label, "project": project, "session": View.sid(session), "elapsedS": elapsedS, "ports": ports, "mb": mb,
      "db": .bool(DATABASE.test(program)),
    ]
  }

  public static func list(jobs: [JSON], agents: [JSON], detached: [JSON], now: Double) -> [JSON] {
    let commands = agents.flatMap { a in (a["commands"].array + a["subagents"].array.flatMap { $0["commands"].array }).map { (a, $0) } }
    let mine = jobs.filter { $0["ports"].truthy }.map { j -> JSON in
      let name = commands.first { $0.1["headroom"]["jobId"] == j["id"] }?.1["name"] ?? .null
      return row(j["id"], j["label"].or(name).or(j["shape"]).or(j["type"]), j["project"], j["session"], .number(jsRound((now - j["startedAt"].jsNum) / 1000)), j["ports"], j["footMB"].or(j["peakMB"]),
                 j["shape"].asString ?? "")
    }
    let plain = commands.filter { $0.1["server"].truthy }.map { a, c in
      row(.string("c\(c["server"]["pid"])"), c["name"], a["project"], a["session"], c["ageS"], c["server"]["ports"], c["mb"], c["server"]["program"].jsText)
    }
    return mine + plain + detached.map { d in
      let a = agents.first { a in d["owners"].array.contains(a["pid"]) }
      return row(.string("p\(d["pid"])"), d["program"], d["project"], a?["session"] ?? d["session"], d["ageS"], d["ports"], d["mb"], d["program"].jsText)
    }
  }
}
