import Foundation
import Testing
import HeadroomCore

@Suite struct ServerRunTests {
  static let CONFIG = #"{"queue":{"stallSeconds":1,"sampleSeconds":0.02}}"#

  static func free() throws -> Int {
    let l = try View.Listener(port: 0)
    defer { l.close() }
    return l.port
  }

  static func ports(_ r: KeeperProcessTests.Env, _ label: String) throws -> String? { try KeeperProcessTests.jobs(r).first { $0["label"].asString == label }?["ports"].asString }

  @Test("run: a quiet command that listens becomes a server without a word, teaches no time and is one at once the next time; a test stays a task") func serves() throws {
    try KeeperProcessTests.with(Self.CONFIG) { r in
      let port = try Self.free(), other = try Self.free(), cmd = ["--", "/usr/bin/nc", "-lk", "127.0.0.1", "\(port)"]
      let a = try r.start(["run", "--type", "other", "--label", "a"] + cmd), t = try r.start(["run", "--type", "test-file", "--label", "t", "--", "/usr/bin/nc", "-lk", "127.0.0.1", "\(other)"])
      #expect(try KeeperProcessTests.until { try Self.ports(r, "a") == "\(port)" })
      #expect(try KeeperProcessTests.until { try KeeperProcessTests.jobs(r).allSatisfy { !$0["quiet_s"].isNull } })
      #expect(try Self.ports(r, "t") == nil)
      let board = try r.run(["board"]).stdout
      #expect(board.contains("server :\(port), up "), "\(board)")
      #expect(board.contains("stalled"), "\(board)")
      a.p.terminate()
      t.p.terminate()
      let said = a.finish()
      #expect(!said.contains("stalled") && !said.contains("longer than usual"), "\(said)")
      #expect(t.finish().contains("may be stalled"))
      #expect(try KeeperProcessTests.until { try r.ledger().count == 2 })
      #expect(try r.ledger().first { $0["label"] == "a" }?["server"] == 1)
      #expect(try r.ledger().first { $0["label"] == "t" }?["server"] == .null)
      let b = try r.start(["run", "--type", "other", "--label", "b"] + cmd)
      #expect(try KeeperProcessTests.until { try Self.ports(r, "b") != nil })
      #expect(try KeeperProcessTests.jobs(r)[0]["quiet_s"].isNull)
      b.p.terminate()
      _ = b.finish()
    }
  }

  @Test("run: a server that ended politely in an older version: its time is known, yet it is a server when quiet, at once after that") func polite() throws {
    try KeeperProcessTests.with(Self.CONFIG) { r in
      let port = try Self.free(), cmd = ["run", "--type", "other", "--label", "p", "--", "/usr/bin/nc", "-lk", "127.0.0.1", "\(port)"]
      func start() throws -> HeadroomTests.Started {
        let a = try r.start(cmd)
        #expect(try KeeperProcessTests.until { try Self.ports(r, "p") == "\(port)" })
        return a
      }
      func sql(_ s: String) throws {
        let db = try Store.open(r.state)
        defer { db.close() }
        try db.exec(s)
      }
      func stop(_ a: HeadroomTests.Started, _ n: Int) throws -> String {
        a.p.terminate()
        let said = a.finish()
        #expect(try KeeperProcessTests.until { try r.ledger().count == n })
        return said
      }
      _ = try stop(try start(), 1)
      try sql("UPDATE ledger SET exit_code = 0, signal = NULL, stopped_by = NULL, server = NULL, duration_s = 0.1, quiet_max_s = 228; UPDATE commands SET server = NULL")
      let a = try start()
      #expect(try !KeeperProcessTests.jobs(r)[0]["quiet_s"].isNull)
      let board = try r.run(["board"]).stdout.components(separatedBy: "\n")[0]
      #expect(board.contains("server :\(port), up ") && !board.contains("left") && !board.contains("over") && !board.contains("stalled"), "\(board)")
      let said = try stop(a, 2)
      #expect(!said.contains("stalled") && !said.contains("longer than usual"), "\(said)")
      try sql("UPDATE ledger SET exit_code = 0, signal = NULL, stopped_by = NULL, server = NULL, quiet_max_s = 0")
      let b = try start()
      #expect(try KeeperProcessTests.jobs(r)[0]["quiet_s"].isNull)
      _ = try stop(b, 3)
    }
  }

  @Test("run: a command that finished well before stays a task") func finishes() throws {
    try KeeperProcessTests.with(Self.CONFIG) { r in
      let port = try Self.free(), stop = r.dir + "/stop"
      let cmd = ["run", "--type", "other", "--label", "x", "--", "/bin/sh", "-c", "[ -e \(stop) ] || exit 0; exec /usr/bin/nc -lk 127.0.0.1 \(port)"]
      #expect(try r.run(cmd).code == 0)
      try writeText(stop, "")
      let a = try r.start(cmd)
      #expect(try KeeperProcessTests.until { try KeeperProcessTests.jobs(r).contains { !$0["quiet_s"].isNull } })
      #expect(try Self.ports(r, "x") == nil)
      a.p.terminate()
      #expect(a.finish().contains("may be stalled"))
    }
  }

  @Test("run: a command that finished well before is a server once it listens, is quiet and far past that time") func pastItsEnd() throws {
    try KeeperProcessTests.with(#"{"queue":{"stallSeconds":2,"sampleSeconds":0.2,"overdueMinSeconds":5}}"#) { r in
      let port = try Self.free(), stop = r.dir + "/stop"
      let cmd = ["run", "--type", "other", "--label", "x", "--", "/bin/sh", "-c", "[ -e \(stop) ] || exec /bin/sleep 1; exec /usr/bin/nc -lk 127.0.0.1 \(port)"]
      #expect(try r.run(cmd).code == 0)
      try writeText(stop, "")
      let a = try r.start(cmd)
      #expect(try KeeperProcessTests.until { try KeeperProcessTests.jobs(r).contains { !$0["quiet_s"].isNull } })
      #expect(try Self.ports(r, "x") == nil)
      #expect(try KeeperProcessTests.until { try Self.ports(r, "x") == "\(port)" })
      a.p.terminate()
      #expect(!a.finish().contains("longer than usual"))
    }
  }
}
