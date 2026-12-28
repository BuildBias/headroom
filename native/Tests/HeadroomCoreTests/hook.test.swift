import Foundation
import Testing
@testable import HeadroomCore

fileprivate func withState<T>(_ body: (String) throws -> T) throws -> T {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-hook-\(UUID().uuidString)").path
  defer { try? FileManager.default.removeItem(atPath: dir) }
  return try body(dir)
}

fileprivate func ask(_ command: String, _ dir: String, session: String = "s1", more: [String: JSON] = [:]) throws -> String? {
  var tool: JSON = ["command": .string(command), "description": "Do it"]
  for (k, v) in more { tool[k] = v }
  let event: JSON = ["tool_name": "Bash", "session_id": .string(session), "cwd": "/no/where/shop", "tool_input": tool]
  let out = try Hook.answer(event.stringify(), Limits.defaults, Types.defaultTypes, env: ["HEADROOM_STATE": dir, "HOME": "/no/where"], facts: {
    let db = try Store.open(dir)
    defer { db.close() }
    return try Sight(db, env: ["HEADROOM_STATE": dir]).facts($0, nil)
  })
  return out?["hookSpecificOutput"]["permissionDecisionReason"].asString ?? out?["hookSpecificOutput"]["additionalContext"].asString
}

@Suite struct HookTests {
  @Test("a command cut off after any character or word is answered") func cutOff() throws {
    try withState { dir in
      let db = try Store.open(dir)
      defer { db.close() }
      let wrapped = ["timeout -k 5 300 nice -n 19 npm test", "A=1 timeout 5 npm test && nice -n 5 cargo build", "headroom run --type x --env A -- timeout 5 npm test", "\"/x/headroom\" run -- nice -n 5 npm test", "sh -c 'nice -n 5 npm test'",
                     "cd \"a b\" && env -i A=1 time -p npm test <<EOF\nx\nEOF", "npx -p x vitest run 2>&1 | tail -5"]
      for c in wrapped + COMMANDS {
        for n in 0...c.count { _ = try ask(String(c.prefix(n)), dir) }
        let words = c.components(separatedBy: " ")
        for n in 0...words.count { _ = try ask(words.prefix(n).joined(separator: " ") + (n % 2 == 0 ? " " : ""), dir) }
      }
      for c in ["timeout", "timeout -k", "nice -n", "A=1 nice -n", "headroom run -- timeout", "sh -c 'nice -n'"] { #expect(try ask(c, dir) == nil, "\(c)") }
    }
  }

  @Test("estimates asked for by name equal those from the whole history") func byName() throws {
    try withState { dir in
      let db = try Store.open(dir)
      defer { db.close() }
      var dice = Dice(state: 41)
      let types = ["test-suite", "xcode", "other", "gone"], projects: [JSON] = ["shop", "app", "", nil], keys: [JSON] = ["k1", "k2", "k3", nil]
      for i in 0..<400 {
        func maybe(_ most: Int) -> JSON { dice.roll(5) == 0 ? .null : .number(Double(dice.roll(most * 10)) / 10) }
        let key = dice.pick(keys), status = dice.pick(["done", "done", "done", "stopped"])
        try db.prepare("INSERT INTO ledger (type, project, cmd, status, exit_code, instant_fail, cmd_key, duration_s, peak_mb, mem_basis, cpu_s, disk_peak_mb, disk_peak_swap_mb, load_avg) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
          .run(.string(dice.pick(types)), dice.pick(projects), .string("npm test \(i % 7)"), .string(status), .number(Double(dice.roll(4) == 0 ? 1 : 0)), dice.pick([nil, 0, 1, nil]), key, maybe(900), maybe(9000),
               dice.pick(["footprint", nil]), maybe(4000), maybe(5000), maybe(300), maybe(4))
      }
      for keep in [JSON(50), 3, 0, nil] {
        var limits = Limits.defaults
        limits["queue"]["measuredLastRuns"] = keep
        let whole = try Store.loadEstimates(db, Types.defaultTypes, limits)
        let asked = (types + ["js-build"]).flatMap { t in (projects + ["new"]).flatMap { p in (keys + ["k9"]).map { k -> JSON in ["type": .string(t), "project": p, "key": k] } } }
        let all = try Store.estimates(db, Types.defaultTypes, limits, for: asked)
        for j in asked {
          let one = try Store.estimates(db, Types.defaultTypes, limits, for: [j]), few = try Store.estimates(db, Types.defaultTypes, limits, for: [j], counted: false)
          let want = Estimate.estimateOf(whole, j["type"].jsText, j["project"], key: j["key"].asString)
          for e in [all, one] { #expect(Estimate.estimateOf(e, j["type"].jsText, j["project"], key: j["key"].asString) == want, "\(j.stringify()) \(keep)") }
          let part = Estimate.estimateOf(few, j["type"].jsText, j["project"], key: j["key"].asString)
          for k in ["memMB", "cpu", "minutes", "diskMB", "source", "basis", "first", "load"] { #expect(part[k] == want[k], "\(k) \(j.stringify()) \(keep)") }
        }
      }
    }
  }

  @Test("the reading's room equals the whole reading's") func room() throws {
    try withState { dir in
      let db = try Store.open(dir)
      defer { db.close() }
      #expect(try Store.latestRoom(db).isNull)
      let whole: JSON = ["at": "2026-12-27T05:56:57.133Z", "verdict": "light", "reasons": ["a"], "readings": ["memory": ["availableMB": 1304.3, "swapping": false, "floorMB": nil], "cpu": ["cores": 8, "load": [1.25, 2]], "disk": nil,
                                                                                                            "battery": ["present": true, "state": "é \"x\""], "processes": ["byMemory": []]]]
      try db.prepare("INSERT INTO latest (id, at, claimed, data) VALUES (1, 1, NULL, ?)").run(.string(whole.stringify()))
      let part = try Store.latestRoom(db)
      for k in ["at", "verdict"] { #expect(part[k] == whole[k]) }
      for k in ["memory", "cpu", "disk", "battery"] { #expect(part["readings"][k] == whole["readings"][k]) }
      #expect(part["readings"]["processes"].isNull)
      try db.prepare("UPDATE latest SET data = NULL").run()
      #expect(try Store.latestRoom(db).isNull)
    }
  }

  @Test("an older database gets what it lacks, a ready one is left alone") func oldDatabase() throws {
    try withState { dir in
      let db = try Store.open(dir)
      #expect(Store.isReady(db))
      for (table, cols) in Store.ADDED { try db.exec("ALTER TABLE \(table) DROP COLUMN \(cols.last!.0)") }
      try db.exec("DROP TABLE commands")
      db.close()
      let bare = try Database(path: joinPath(dir, "headroom.db"))
      #expect(!Store.isReady(bare))
      bare.close()
      #expect(try ask("npm test", dir)?.hasPrefix("Headroom: this is a heavy test-suite command") == true)
      let again = try Store.open(dir)
      defer { again.close() }
      #expect(Store.isReady(again))
    }
  }

  @Test("instant failures are counted from the window only") func instantFailures() throws {
    try withState { dir in
      let db = try Store.open(dir)
      defer { db.close() }
      let now = nowMs()
      for (minutes, instant, project) in [(4000.0, 1.0, "shop"), (20, 1, "shop"), (10, 1, "shop"), (9, 0, "shop"), (8, 1, "app"), (7, 1, "shop")] {
        try db.prepare("INSERT INTO ledger (type, project, status, exit_code, instant_fail, ended_at) VALUES ('test-suite', ?, 'done', 1, ?, ?)").run(.string(project), .number(instant), .string(isoString(now - minutes * 60000)))
      }
      #expect(try Store.instantFails(db, "shop", now - 15 * 60000).map { $0["id"] } == [3, 6])
      #expect(try ask("npm test", dir)?.contains("2 runs failed instantly here in the last 15 min") == true)
    }
  }
}
