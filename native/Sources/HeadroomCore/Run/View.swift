import Foundation

public enum View {
  public static let CSP = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: 'self'; connect-src 'self'"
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

  public static func keptSummary(_ db: Database, _ limits: JSON, env: [String: String] = Env.current) throws -> JSON {
    var capped = limits
    capped["queue"]["walkSeconds"] = .number(min(0.5, limits["queue"]["walkSeconds"].jsNum))
    let list = try Residue.keptFolders(db, capped, env: env)
    let mb = list.reduce(0.0) { $0 + $1["mb"].or(0).jsNum }
    return ["count": .number(Double(list.count)), "mb": .number(jsRound(mb * 10) / 10), "atLeast": .bool(list.contains { $0["atLeast"].truthy })]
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
    let env: [String: String]
    let idleS: Double
    let hosts: Set<String>
    let page = Array(PAGE.utf8)
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "headroom.view.idle"))

    public init(listener: Listener, stay: Bool, env: [String: String] = Env.current) {
      self.listener = listener
      self.stay = stay
      self.env = env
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
      let query = req.target.count > p.count ? String(req.target.dropFirst(p.count + 1)) : ""
      func answer(_ what: String, _ ask: JSON) {
        do {
          let v = try Link.look(ask, env)
          v.truthy ? send(200, json, v.stringify()) : send(404, text, "not found\n")
        } catch {
          stderrWrite("headroom: view could not read \(what): \("\(error)".components(separatedBy: "\n")[0].jsSlice(0, 160))\n")
          send(500, json, "{\"error\":\"could not read \(what)\"}")
        }
      }
      if p == "/api/subagent" {
        let id = View.searchParam(query, "id") ?? ""
        return Subwork.SUB_ID.test(id) ? answer("the subagent", ["want": "subagent", "id": .string(id)]) : send(400, text, "bad id\n")
      }
      if p == "/api/icon" {
        guard let png = Apps.icon(View.searchParam(query, "app") ?? "") else { return send(404, text, "not found\n") }
        return send(200, "image/png", png)
      }
      if p == "/api/app" {
        let key = View.searchParam(query, "key") ?? ""
        return key.isEmpty ? send(400, text, "bad key\n") : answer("the app", ["want": "app", "key": .string(key)])
      }
      p == "/api/state" ? answer("the state", ["want": "panel"]) : send(404, text, "not found\n")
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

  public static func serve(port: Int, stay: Bool = false, host: String = "127.0.0.1", env: [String: String] = Env.current) -> Never {
    let listener: Listener
    do { listener = try Listener(port: port, host: host) } catch let e as ListenError {
      stderrWrite(e.code == EADDRINUSE ? "headroom: port \(port) is taken; try headroom view --port N\n" : "headroom: view could not start: \(e)\n")
      exit(1)
    } catch {
      stderrWrite("headroom: view could not start: \(error)\n")
      exit(1)
    }
    let server = Server(listener: listener, stay: stay, env: env)
    fputs("http://\(host):\(listener.port)/\n", stdout)
    fflush(stdout)
    server.run()
  }
}
