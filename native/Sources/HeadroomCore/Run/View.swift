import Foundation

public enum View {
  public static let CSP = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: 'self'; connect-src 'self'"
  static let FRESH_MS: Double = 4000
  static let KEPT_MS: Double = 60000
  static let HOUR: Double = 3600000
  static let TOP = 8

  static func woke(_ dir: String) -> Double {
    var st = stat()
    guard stat(Store.wakeFile(dir), &st) == 0 else { return 0 }
    return Double(st.st_mtimespec.tv_sec) * 1000 + Double(st.st_mtimespec.tv_nsec) / 1e6
  }

  static func sid(_ s: JSON) -> JSON { s.truthy ? .string(s.jsText.jsSlice(0, 8)) : .null }
  static func base(_ n: JSON) -> JSON { .string(Procs.cut(n)) }
  static func procRow(_ p: JSON) -> JSON { ["name": base(p["name"]), "count": p["count"], "mb": p["mb"], "cpu": p["cpu"]] }

  static func job(_ j: JSON) -> JSON {
    [
      "id": j["id"], "state": j["state"].or("running"), "type": j["type"], "label": j["label"], "project": j["project"], "session": sid(j["session"]),
      "forced": j["forced"], "orphan": j["orphan"], "elapsedS": j["elapsedS"], "remainingS": j["remainingS"], "quietSeconds": j["quietSeconds"],
      "overdue": j["overdue"], "usualS": j["usualS"], "usualIsGuess": j["usualIsGuess"], "peakMB": j["peakMB"], "heavy": .bool(j["heavy"].truthy), "shape": j["shape"],
      "standing": j["standing"], "counted": j["counted"], "overS": j["overS"],
    ]
  }

  static func waitRow(_ w: JSON, _ queue: [JSON]) -> JSON {
    [
      "id": w["id"], "position": w["position"], "type": w["type"], "label": w["label"], "project": w["project"], "session": sid(w["session"]), "priority": w["priority"],
      "waitedS": w["waitedS"], "startsInS": w["startsInS"], "why": w["why"], "blocked": w["blocked"], "need": w["need"],
      "heavy": .bool(queue.first { $0["id"] == w["id"] }?["heavy"].truthy ?? false),
    ]
  }

  static func lastRuns(_ db: Database) throws -> [JSON] {
    try Store.rows(db, "", [], TOP).map { r in
      [
        "id": r["id"], "type": r["type"], "label": r["label"], "project": r["project"], "endedAt": r["endedAt"], "status": r["status"], "exitCode": r["exitCode"],
        "signal": r["signal"], "stoppedBy": r["stoppedBy"], "forced": r["forced"], "overdue": r["overdue"], "tookS": r["durationS"],
        "usualS": r["estMinutes"].isNull ? .null : .number(jsRound(r["estMinutes"].jsNum * 60)),
        "usualIsGuess": .bool(!r["estBasis"].truthy || r["estBasis"].jsText.hasPrefix("guess")), "peakMB": r["peakMB"], "leftMB": Report.leftBehind(r),
        "instantFail": r["instantFail"],
      ]
    }
  }

  public static func keptSummary(_ db: Database, _ limits: JSON, env: [String: String] = Env.current) throws -> JSON {
    var capped = limits
    capped["queue"]["walkSeconds"] = .number(min(0.5, limits["queue"]["walkSeconds"].jsNum))
    let list = try Residue.keptFolders(db, capped, env: env)
    let mb = list.reduce(0.0) { $0 + $1["mb"].or(0).jsNum }
    return ["count": .number(Double(list.count)), "mb": .number(jsRound(mb * 10) / 10), "atLeast": .bool(list.contains { $0["atLeast"].truthy })]
  }

  static func agentsOf(_ r: JSON, _ db: Database, _ jobs: [JSON], _ limits: JSON, _ types: TypeSet, _ estimates: JSON) -> [JSON] {
    let list = r["readings"]["agentProcs"].array
    let at = r["at"].asString.flatMap(parseISO) ?? .nan
    let live = Set(list.map { $0["pid"].jsNum })
    let recent = try? Recent.recentFn(db, nowMs())
    let sessions = Sessions.sessionFacts(db.dir, live: { live.contains($0) }, now: at)
    return Subwork.attachNotes(db, Procs.agents(list, jobs, at: at, sessions: sessions, recent: recent, idleLimit: Idle.limitFn(limits, types, estimates)))
  }

  public static func state(_ db: Database, _ limits: JSON, _ types: TypeSet, kept: JSON = .null, env: [String: String] = Env.current) throws -> JSON {
    var lim = limits
    lim["queue"]["readingMaxAgeSeconds"] = .number(min(FRESH_MS / 1000, limits["queue"]["readingMaxAgeSeconds"].jsNum))
    let r = try Store.reading(db, lim, net: true, env: env)
    let now = nowMs()
    let q = try Store.queue(db)
    let waiting = q["waiting"].array.filter(Store.supervised), running = q["running"].array.filter(Store.supervised), finishing = q["finishing"].array.filter(Store.supervised)
    let estimates = Estimate.adjust(try Store.loadEstimates(db, types, limits), Estimate.slowdown(r["readings"], cap: limits["queue"]["maxSlowdown"].jsNum))
    let decision = Admit.decide(waiting: waiting, running: running, reading: r["readings"], verdict: r["verdict"], estimates: estimates, limits: limits, now: now)
    let st: JSON = ["now": .number(now), "waiting": .array(waiting), "running": .array(running), "estimates": estimates, "decision": decision, "reading": r]
    let p = r["readings"]["processes"], lo = r["readings"]["leftovers"]
    let h = try Store.history(db, now - HOUR)
    var notes: [JSON] = []
    do {
      try Notes.touch(db, now)
      notes = try Notes.active(db, everything: true, now: now).map { Notes.noteJson($0, now) }
    } catch {}
    var readings = JSON.emptyObject
    for k in ["memory", "cpu", "disk", "battery", "thermal", "network", "gpu"] { readings[k] = r["readings"][k] }
    let q2 = limits["queue"]
    let all = waiting + running + finishing
    return [
      "at": r["at"],
      "now": .number(now),
      "verdict": r["verdict"],
      "reasons": r["reasons"],
      "limits": ["stop": limits["stop"], "light": limits["light"], "queue": ["pollSeconds": q2["pollSeconds"], "overdueFactor": q2["overdueFactor"], "overdueMinSeconds": q2["overdueMinSeconds"], "tmpKeepHours": q2["tmpKeepHours"]]],
      "readings": readings,
      "errors": r["errors"].or(.emptyObject),
      "notes": .array(notes),
      "headroom": [
        "running": .array((running + finishing).map { j in
          var row = Board.runningRow(j, st, q2)
          row["state"] = j["state"]
          return job(row)
        }),
        "waiting": .array(Board.waitingRows(st).map { waitRow($0, waiting) }),
        "holders": .array(Board.memoryHolders(st, db.dir, all)),
        "leftBehind": .array(try Board.leftAlive(db, now).map { l in
          [
            "id": l["id"], "type": l["type"], "label": l["label"], "project": l["project"], "session": sid(l["session"]), "endedAt": l["endedAt"],
            "procs": .array(l["procs"].array.map { ["name": base($0["name"]), "pid": $0["pid"]] }),
          ]
        }),
        "timesScaled": estimates.entries.first?.value["factor"].or(1) ?? 1,
      ],
      "processes": [
        "byMemory": .array(p["groups"]["memory"].array.prefix(TOP).map(procRow)),
        "byCpu": .array(p["groups"]["cpu"].array.prefix(TOP).map(procRow)),
        "apps": p["apps"].isArray ? p["apps"] : .null,
        "byNet": p["byNet"].isArray ? .array(p["byNet"].array.map { ["name": base($0["name"]), "count": $0["count"], "inBps": $0["inBps"], "outBps": $0["outBps"]] }) : .null,
        "leftovers": lo.truthy ? [
          "spinningCount": lo["spinningCount"], "cores": lo["cores"], "loopCount": lo["loopCount"], "oldestS": lo["oldestS"],
          "longLived": .array(lo["longLived"].array.map { ["name": base($0["name"]), "ageS": $0["ageS"], "mb": $0["mb"]] }),
        ] : .null,
      ],
      "agents": .array(agentsOf(r, db, all, limits, types, estimates)),
      "last": .array(try lastRuns(db)),
      "today": try Store.today(db, now),
      "history": ["at": .array(h.map { $0["at"] }), "memoryFree": .array(h.map { $0["memoryFree"] }), "loadPerCore": .array(h.map { $0["loadPerCore"] }), "freeGB": .array(h.map { $0["freeGB"] })],
      "kept": kept,
    ]
  }

  static let ERRNO: [Int32: (String, String)] = [
    EADDRINUSE: ("EADDRINUSE", "address already in use"), EACCES: ("EACCES", "permission denied"), EADDRNOTAVAIL: ("EADDRNOTAVAIL", "address not available"),
    EMFILE: ("EMFILE", "too many open files"),
  ]

  public struct ListenError: Error, CustomStringConvertible {
    public let code: Int32
    public let host: String
    public let port: Int
    public var description: String {
      let (name, text) = ERRNO[code] ?? ("E\(code)", String(cString: strerror(code)).lowercased())
      return "listen \(name): \(text) \(host):\(port)"
    }
  }

  public final class Listener {
    public let fd: Int32
    public let port: Int
    public let address: String

    public init(port: Int, host: String = "127.0.0.1") throws {
      let s = socket(AF_INET, SOCK_STREAM, 0)
      if s < 0 { throw ListenError(code: errno, host: host, port: port) }
      var one: Int32 = 1
      setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
      var addr = sockaddr_in()
      addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
      addr.sin_family = sa_family_t(AF_INET)
      addr.sin_port = in_port_t(UInt16(port).bigEndian)
      inet_pton(AF_INET, host, &addr.sin_addr)
      let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
      if bound != 0 || listen(s, 511) != 0 {
        let e = errno
        Darwin.close(s)
        throw ListenError(code: e, host: host, port: port)
      }
      var got = sockaddr_in()
      var len = socklen_t(MemoryLayout<sockaddr_in>.size)
      _ = withUnsafeMutablePointer(to: &got) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(s, $0, &len) } }
      var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
      inet_ntop(AF_INET, &got.sin_addr, &text, socklen_t(INET_ADDRSTRLEN))
      fd = s
      self.port = Int(UInt16(bigEndian: got.sin_port))
      address = String(cString: text)
    }

    public func close() { _ = Darwin.close(fd) }
  }

  struct Request {
    var method: String
    var target: String
    var host: String?
    var keepAlive: Bool
  }

  enum Parsed {
    case request(Request)
    case bad(Int)
    case gone
  }

  static func readRequest(_ c: Int32, _ buf: inout [UInt8]) -> Parsed {
    var chunk = [UInt8](repeating: 0, count: 8192)
    while true {
      if let i = headEnd(buf) {
        let head = String(decoding: buf[0..<i], as: UTF8.self)
        buf.removeFirst(i + 4)
        return parse(head)
      }
      if buf.count > 16384 { return .bad(431) }
      let n = recv(c, &chunk, chunk.count, 0)
      if n <= 0 { return .gone }
      buf.append(contentsOf: chunk[0..<n])
    }
  }

  static func headEnd(_ a: [UInt8]) -> Int? {
    if a.count < 4 { return nil }
    for i in 0...(a.count - 4) where a[i] == 13 && a[i + 1] == 10 && a[i + 2] == 13 && a[i + 3] == 10 { return i }
    return nil
  }

  static func parse(_ head: String) -> Parsed {
    var lines = head.components(separatedBy: "\r\n")
    while lines.first == "" { lines.removeFirst() }
    guard let first = lines.first else { return .bad(400) }
    let parts = first.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3, !parts[0].isEmpty, !parts[1].isEmpty, parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0" else { return .bad(400) }
    let old = parts[2] == "HTTP/1.0"
    var host: String? = nil
    var close = old
    for l in lines.dropFirst() {
      guard let colon = l.firstIndex(of: ":"), colon != l.startIndex else { return .bad(400) }
      let name = l[..<colon].lowercased(), value = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
      if name == "host" && host == nil { host = l[l.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
      if name == "connection" { close = value.contains("close") || (old && !value.contains("keep-alive")) }
      if name == "transfer-encoding" || (name == "content-length" && value != "0") { close = true }
    }
    if !old && host == nil { return .bad(400) }
    return .request(Request(method: parts[0], target: parts[1], host: host, keepAlive: !close))
  }

  static let REASONS: [Int: String] = [200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 431: "Request Header Fields Too Large", 500: "Internal Server Error"]

  static func write(_ c: Int32, _ bytes: [UInt8]) {
    var off = 0
    while off < bytes.count {
      let n = bytes[off...].withUnsafeBytes { Darwin.send(c, $0.baseAddress, $0.count, 0) }
      if n <= 0 { return }
      off += n
    }
  }

  static func respond(_ c: Int32, _ code: Int, _ type: String, _ body: [UInt8], extra: [(String, String)] = [], head: Bool = false, keepAlive: Bool) {
    var h = "HTTP/1.1 \(code) \(REASONS[code] ?? "OK")\r\n"
    let headers: [(String, String)] = [
      ("Content-Type", type), ("Content-Length", String(body.count)), ("Cache-Control", "no-store"), ("Content-Security-Policy", CSP),
      ("X-Content-Type-Options", "nosniff"), ("X-Frame-Options", "DENY"), ("Referrer-Policy", "no-referrer"),
    ] + extra + [("Connection", keepAlive ? "keep-alive" : "close")]
    for (k, v) in headers { h += "\(k): \(v)\r\n" }
    h += "\r\n"
    write(c, Array(h.utf8) + (head ? [] : body))
  }

  static func bare(_ c: Int32, _ code: Int) {
    write(c, Array("HTTP/1.1 \(code) \(REASONS[code] ?? "Bad Request")\r\nConnection: close\r\n\r\n".utf8))
  }

  static func hex(_ b: UInt8) -> UInt8? {
    switch b {
    case 48...57: return b - 48
    case 65...70: return b - 55
    case 97...102: return b - 87
    default: return nil
    }
  }

  static func formDecode(_ s: Substring) -> String {
    let src = Array(s.utf8)
    var out: [UInt8] = []
    var i = 0
    while i < src.count {
      let b = src[i]
      if b == 43 { out.append(32) }
      else if b == 37, i + 2 < src.count, let h = hex(src[i + 1]), let l = hex(src[i + 2]) {
        out.append(h << 4 | l)
        i += 2
      } else { out.append(b) }
      i += 1
    }
    return String(decoding: out, as: UTF8.self)
  }

  public static func searchParam(_ query: String, _ name: String) -> String? {
    for pair in query.split(separator: "&", omittingEmptySubsequences: true) {
      let eq = pair.firstIndex(of: "=")
      let k = formDecode(eq.map { pair[..<$0] } ?? pair[...])
      if k == name { return eq.map { formDecode(pair[pair.index(after: $0)...]) } ?? "" }
    }
    return nil
  }

  public final class Server {
    let listener: Listener
    let stay: Bool
    let limits: JSON
    let types: TypeSet
    let db: Database
    let idleS: Double
    let hosts: Set<String>
    let lock = NSLock()
    var cached: (t: Double, body: [UInt8])? = nil
    var kept: (t: Double, v: JSON)? = nil
    let page = Array(PAGE.utf8)
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "headroom.view.idle"))

    public init(listener: Listener, db: Database, stay: Bool, limits: JSON, types: TypeSet, env: [String: String] = Env.current) {
      self.listener = listener
      self.db = db
      self.stay = stay
      self.limits = limits
      self.types = types
      let raw = Double((env["HEADROOM_VIEW_IDLE_SECONDS"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
      idleS = raw.isNaN || raw == 0 ? 900 : raw
      hosts = ["127.0.0.1:\(listener.port)", "localhost:\(listener.port)"]
    }

    func quit() {
      fputs("headroom: view stopped after \(Format.roughSpan(idleS)) without a request\n", stdout)
      fflush(stdout)
      listener.close()
      exit(0)
    }

    func arm() {
      if stay { return }
      timer.schedule(deadline: .now() + max(0.001, idleS))
    }

    func body() throws -> [UInt8] {
      lock.lock()
      defer { lock.unlock() }
      let t = nowMs()
      if let c = cached, t - c.t < FRESH_MS, View.woke(db.dir) < c.t { return c.body }
      if kept == nil || t - kept!.t >= KEPT_MS { kept = (t, try keptSummary(db, limits)) }
      let s = try state(db, limits, types, kept: kept!.v)
      let b = Array(s.stringify().utf8)
      cached = (t, b)
      return b
    }

    func subagent(_ id: String) throws -> JSON {
      lock.lock()
      defer { lock.unlock() }
      return try Subwork.subwork(db, .string(id))
    }

    func handle(_ c: Int32) {
      defer { _ = Darwin.close(c) }
      var one: Int32 = 1
      setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
      var tv = timeval(tv_sec: 5, tv_usec: 0)
      setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
      var buf: [UInt8] = []
      while true {
        switch View.readRequest(c, &buf) {
        case .gone: return
        case .bad(let code):
          View.bare(c, code)
          return
        case .request(let req):
          serveOne(c, req)
          if !req.keepAlive { return }
        }
      }
    }

    func serveOne(_ c: Int32, _ req: Request) {
      let keep = req.keepAlive, head = req.method == "HEAD"
      let text = "text/plain; charset=utf-8", json = "application/json; charset=utf-8"
      func send(_ code: Int, _ type: String, _ data: [UInt8], _ extra: [(String, String)] = []) { View.respond(c, code, type, data, extra: extra, head: head, keepAlive: keep) }
      func send(_ code: Int, _ type: String, _ data: String, _ extra: [(String, String)] = []) { send(code, type, Array(data.utf8), extra) }
      if !hosts.contains(req.host ?? "") { return send(403, text, "wrong host\n") }
      arm()
      if req.method != "GET" { return send(405, text, "GET only\n", [("Allow", "GET")]) }
      let p = String(req.target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
      if p == "/" { return send(200, "text/html; charset=utf-8", page) }
      if p == "/api/subagent" {
        let query = req.target.count > p.count ? String(req.target.dropFirst(p.count + 1)) : ""
        let id = View.searchParam(query, "id") ?? ""
        if !Subwork.SUB_ID.test(id) { return send(400, text, "bad id\n") }
        let w: JSON
        do { w = try subagent(id) } catch { return send(500, json, "{\"error\":\"could not read the subagent\"}") }
        return w.truthy ? send(200, json, w.stringify()) : send(404, text, "not found\n")
      }
      if p == "/api/app" || p == "/api/icon" {
        let query = req.target.count > p.count ? String(req.target.dropFirst(p.count + 1)) : ""
        if p == "/api/icon" {
          guard let png = Apps.icon(View.searchParam(query, "app") ?? "") else { return send(404, text, "not found\n") }
          return send(200, "image/png", png)
        }
        let key = View.searchParam(query, "key") ?? ""
        if key.isEmpty { return send(400, text, "bad key\n") }
        guard let t = Apps.treeNow(db.dir, key: key) else { return send(404, text, "not found\n") }
        return send(200, json, t.stringify())
      }
      if p != "/api/state" { return send(404, text, "not found\n") }
      do {
        send(200, json, try body())
      } catch {
        let msg = "\(error)".components(separatedBy: "\n")[0].jsSlice(0, 160)
        stderrWrite("headroom: view could not read the state: \(msg)\n")
        send(500, json, "{\"error\":\"could not read the state\"}")
      }
    }

    public func run() -> Never {
      signal(SIGPIPE, SIG_IGN)
      timer.setEventHandler { [unowned self] in self.quit() }
      if !stay {
        arm()
        timer.resume()
      }
      while true {
        let c = accept(listener.fd, nil, nil)
        if c < 0 { continue }
        DispatchQueue.global().async { self.handle(c) }
      }
    }
  }

  public static func serve(port: Int, stay: Bool = false, limits: JSON, types: TypeSet, host: String = "127.0.0.1", env: [String: String] = Env.current) -> Never {
    let db: Database
    do { db = try Store.open() } catch {
      stderrWrite("headroom: \(error)\n")
      exit(1)
    }
    let listener: Listener
    do { listener = try Listener(port: port, host: host) } catch let e as ListenError {
      stderrWrite(e.code == EADDRINUSE ? "headroom: port \(port) is taken; try headroom view --port N\n" : "headroom: view could not start: \(e)\n")
      exit(1)
    } catch {
      stderrWrite("headroom: view could not start: \(error)\n")
      exit(1)
    }
    let server = Server(listener: listener, db: db, stay: stay, limits: limits, types: types, env: env)
    fputs("http://\(host):\(listener.port)/\n", stdout)
    fflush(stdout)
    server.run()
  }
}
