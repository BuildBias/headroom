import Foundation
import Testing
@testable import HeadroomCore

fileprivate let ROOT = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path

fileprivate var binary: String { builtBinary }

fileprivate func like(_ pattern: String, _ s: String) -> Bool { re(pattern).test(s) }
fileprivate func put(_ p: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: p)) }
fileprivate func mkdir(_ p: String) throws { try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }

fileprivate let fake: JSON = {
  let rows: [JSON] = [
    ["name": "node", "rssMB": 300, "pcpu": 50], ["name": "node", "rssMB": 540, "pcpu": 20], ["name": "Google Chrome Helper", "rssMB": 200, "pcpu": 5],
    ["name": "zsh", "rssMB": 2, "pcpu": 0], ["name": "npm run secret:task --token x", "rssMB": 1, "pcpu": 0],
  ]
  return [
    "memory": ["totalBytes": 8589934592, "freePercent": 60, "availableMB": 4915, "pressureLevel": 1, "swapUsedMB": 100, "swapTotalMB": 1024],
    "cpu": ["cores": 8, "performanceCores": 4, "efficiencyCores": 4, "load": [2, 2, 2], "perCore": 0.25],
    "disk": ["freeBytes": 50e9, "totalBytes": 245e9, "freeGB": 50, "usedPercent": 80],
    "battery": ["present": true, "percent": 80, "state": "charging", "source": "AC Power", "minutesRemaining": 40],
    "thermal": ["speedLimit": nil],
    "network": ["defaultRoute": true, "interface": "en0"],
    "processes": ["topMemory": [], "topCpu": [], "heavy": .emptyObject, "groups": Read.groups(rows)],
    "leftovers": ["summary": "0 spinning (0.0 cores), 1 waiting loop", "spinningCount": 0, "cores": 0, "loopCount": 1, "oldestS": 4000, "longLived": [["name": "node", "ageS": 90000, "mb": 200]]],
    "agentProcs": .array(Procs.agentProcs(Procs.parseProcs(Cases.AGENT_PS))),
  ]
}()

fileprivate struct Reply { var status: Int; var headers: [String: String]; var body: String }

fileprivate func get(_ port: Int, _ path: String, method: String = "GET", host: String? = nil) throws -> Reply {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  defer { close(fd) }
  var addr = sockaddr_in()
  addr.sin_family = sa_family_t(AF_INET)
  addr.sin_port = in_port_t(UInt16(port).bigEndian)
  addr.sin_addr.s_addr = inet_addr("127.0.0.1")
  let rc = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
  if rc != 0 { throw JSONError(message: "connect failed") }
  let h = host ?? "127.0.0.1:\(port)"
  let req = "\(method) \(path) HTTP/1.1\r\n\(h.isEmpty ? "" : "Host: \(h)\r\n")Connection: close\r\n\r\n"
  _ = req.withCString { send(fd, $0, strlen($0), 0) }
  var data = Data()
  var buf = [UInt8](repeating: 0, count: 65536)
  while true {
    let n = recv(fd, &buf, buf.count, 0)
    if n <= 0 { break }
    data.append(contentsOf: buf[0..<n])
  }
  let text = String(decoding: data, as: UTF8.self)
  let parts = text.components(separatedBy: "\r\n\r\n")
  let head = parts[0].components(separatedBy: "\r\n")
  let status = head[0].split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
  var headers: [String: String] = [:]
  for l in head.dropFirst() {
    if let i = l.firstIndex(of: ":") { headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) }
  }
  return Reply(status: status, headers: headers, body: parts.dropFirst().joined(separator: "\r\n\r\n"))
}

fileprivate final class Served {
  let p = Process()
  let pipe = Pipe()
  var out = ""
  var port = 0

  init(_ env: [String: String], cwd: String, args: [String] = []) throws {
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = ["view", "--port", "0"] + args
    p.environment = env
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    try p.run()
    let h = pipe.fileHandleForReading
    while port == 0 {
      let d = h.availableData
      if d.isEmpty { break }
      out += String(decoding: d, as: UTF8.self)
      if let m = re("^http:\\/\\/127\\.0\\.0\\.1:(\\d+)\\/\\n").exec(out) { port = Int(m[1]!)! }
    }
    if port == 0 { throw JSONError(message: "view did not start: \(out)") }
  }

  func rest() -> String {
    out += String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return out
  }

  func stop() { if p.isRunning { p.terminate() } }
}

fileprivate struct Fixture {
  let dir: String
  let env: [String: String]

  init() throws {
    dir = NSTemporaryDirectory() + "headroom-view-" + UUID().uuidString
    try mkdir(dir)
    try put(dir + "/fake.json", (["readings": fake] as JSON).stringify())
    var e = ProcessInfo.processInfo.environment
    for (k, v) in [
      "HEADROOM_STATE": dir + "/state", "HEADROOM_TMP_ROOT": dir + "/gtmp", "HEADROOM_FAKE_READING": dir + "/fake.json", "HEADROOM_VIEW_IDLE_SECONDS": "",
      "HEADROOM_CLAUDE_PROJECTS": dir + "/projects", "HEADROOM_CONFIG": dir + "/none.json",
    ] { e[k] = v }
    env = e
  }

  func start(_ args: [String] = [], _ extra: [String: String] = [:]) throws -> Served {
    var e = env
    for (k, v) in extra { e[k] = v }
    return try Served(e, cwd: dir, args: args)
  }

  func clean() { try? FileManager.default.removeItem(atPath: dir) }
}

@Suite struct ViewTests {
  @Test("view: /api/state has the whole picture") func wholePicture() throws {
    let f = try Fixture()
    defer { f.clean() }
    let v = try f.start()
    defer { v.stop() }
    let r = try get(v.port, "/api/state")
    #expect(r.status == 200)
    #expect(like("^application\\/json", r.headers["content-type"] ?? ""))
    #expect(r.headers["cache-control"] == "no-store")
    let s = try JSON.parse(r.body)
    #expect(s.keys.sorted() == ["agents", "at", "errors", "headroom", "history", "kept", "last", "limits", "notes", "now", "processes", "readings", "reasons", "today", "verdict"])
    var today = s["today"]
    today["since"] = nil
    #expect(today == ["since": nil, "runs": 0, "waitedS": 0, "queued": 0, "failed": 0, "failedFast": 0, "lost": 0, "tmpKeptMB": 0])
    #expect(s["notes"] == [])
    #expect(JSON(s["agents"].array.map { [$0["kind"], $0["pid"], $0["idle"], $0["totals"]["procs"]] as JSON }) == [["claude", 1000, false, 12], ["codex", 3000, false, 3], ["claude", 2000, true, 0]])
    #expect(s["agents"][0]["loops"] == ["count": 2, "shell": "zsh", "oldestS": 10800, "mb": 4])
    #expect(s["agents"][0]["groups"].array.contains { $0["name"] == "npm" && $0["count"] == 1 })
    #expect(s["verdict"] == "go")
    #expect(s["readings"].keys.sorted() == ["battery", "cpu", "disk", "gpu", "memory", "network", "thermal"])
    #expect(s["readings"]["gpu"].isNull)
    #expect(s["processes"]["byNet"].isNull)
    #expect(s["limits"]["light"]["memoryFreePercent"] == 25)
    #expect(s["limits"]["stop"]["diskFreeGB"] == 5)
    #expect(s["processes"]["byMemory"][0] == ["name": "node", "count": 2, "mb": 840, "cpu": 70])
    #expect(s["processes"]["byCpu"].array.map { $0["name"] } == ["node", "Google Chrome Helper", "zsh", "npm"])
    #expect(!r.body.contains("secret") && !r.body.contains("/Users/"))
    #expect(s["processes"]["leftovers"] == ["spinningCount": 0, "cores": 0, "loopCount": 1, "oldestS": 4000, "longLived": [["name": "node", "ageS": 90000, "mb": 200]]])
    #expect(s["history"].keys.sorted() == ["at", "freeGB", "loadPerCore", "memoryFree"])
    #expect(s["history"]["at"].array.count >= 1)
    #expect(s["history"]["loadPerCore"].array.last == 0.25)
    #expect(s["history"]["memoryFree"].array.last == 60)
    #expect(s["headroom"] == ["running": [], "waiting": [], "holders": [], "leftBehind": [], "timesScaled": 1])
    #expect(s["last"] == [])
    #expect(s["kept"] == ["count": 0, "mb": 0, "atLeast": false])
    #expect(s["limits"]["queue"]["pollSeconds"] == 5)
    #expect(abs(s["now"].jsNum - nowMs()) < 60000)
    let again = try JSON.parse(try get(v.port, "/api/state").body)
    #expect(again["at"] == s["at"])
    #expect(again["now"] == s["now"])
    usleep(20000)
    Store.wake(f.dir + "/state")
    let woken = try JSON.parse(try get(v.port, "/api/state").body)
    #expect(woken["now"].jsNum > s["now"].jsNum)
  }

  @Test("view: refuses a wrong Host, other methods and unknown paths") func refuses() throws {
    let f = try Fixture()
    defer { f.clean() }
    let v = try f.start()
    defer { v.stop() }
    for host in ["evil.example:80", "evil.example:\(v.port)", "127.0.0.1:\(v.port + 1)", "127.0.0.1", ""] {
      let r = try get(v.port, "/api/state", host: host)
      #expect(r.status == (host.isEmpty ? 400 : 403), "\(host)")
      #expect(!r.body.contains("verdict"))
    }
    #expect(try get(v.port, "/", host: "localhost:\(v.port)").status == 200)
    for method in ["POST", "PUT", "DELETE", "PATCH", "HEAD", "OPTIONS"] {
      let r = try get(v.port, "/api/state", method: method)
      #expect(r.status == 405, "\(method)")
      #expect(r.headers["allow"] == "GET")
    }
    for p in ["/x", "/api", "/api/state/x", "/index.html", "/../headroom.mjs", "/api/stop"] { #expect(try get(v.port, p).status == 404, "\(p)") }
  }

  @Test("view: the page is self-contained") func page() throws {
    let html = try String(contentsOfFile: ROOT + "/lib/view.html", encoding: .utf8)
    #expect(View.PAGE == html)
    #expect(Array(View.PAGE.utf8) == Array(try Data(contentsOf: URL(fileURLWithPath: ROOT + "/lib/view.html"))))
    let f = try Fixture()
    defer { f.clean() }
    let v = try f.start()
    defer { v.stop() }
    let r = try get(v.port, "/")
    #expect(r.status == 200)
    #expect(like("^text\\/html", r.headers["content-type"] ?? ""))
    #expect(r.headers["content-security-policy"] == "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: 'self'; connect-src 'self'")
    #expect(r.headers["cache-control"] == "no-store")
    #expect(re("^<!doctype html>", "i").test(r.body))
    #expect(!re("https?:\\/\\/", "i").test(r.body))
    #expect(!re("\\b(src|href|action|srcset|poster|data)\\s*=(?!\\s*'\\/api\\/icon\\?app=')", "i").test(r.body))
    #expect(!re("@import|url\\(\\s*[\"']?[a-z./]|<link|<img|<iframe|<object|<embed|<canvas|<use|<image|<foreignobject|xlink|xmlns", "i").test(r.body))
    #expect(like("window\\.headroomTour = ", r.body))
    #expect(like("window\\.headroomWelcome = ", r.body))
    #expect(like("messageHandlers\\.headroom\\.postMessage\\('welcomeDone'\\)", r.body))
    #expect(like("fetch\\('\\/api\\/state'", r.body))
    #expect(r.body == html)
  }

  @Test("view: /api/app gives the app's process tree, /api/icon its icon") func appTree() throws {
    let f = try Fixture()
    defer { f.clean() }
    let v = try f.start()
    defer { v.stop() }
    #expect(try get(v.port, "/api/app").status == 400)
    #expect(try get(v.port, "/api/app?key=%2Fnone%2FNope.app").status == 404)
    let mine = Apps.ownerOf(Double(Native.responsible(getpid()) ?? getpid()))!
    let r = try get(v.port, "/api/app?key=" + mine["key"].jsText.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)
    #expect(r.status == 200)
    let t = try JSON.parse(r.body)
    #expect(t["key"] == mine["key"])
    func pids(_ l: JSON) -> [Double] { l.array.flatMap { [$0["pid"].jsNum] + pids($0["kids"]) } }
    #expect(pids(t["procs"]).contains(Double(v.p.processIdentifier)))
    let icon = try get(v.port, "/api/icon?app=%2FSystem%2FApplications%2FCalculator.app")
    #expect(icon.status == 200)
    #expect(icon.headers["content-type"] == "image/png")
    for bad in ["%2Fetc", "System%2FApplications%2FCalculator.app", "%2FSystem%2FApplications%2F..%2FApplications%2FCalculator.app", "%2Fnone%2FNope.app"] {
      #expect(try get(v.port, "/api/icon?app=" + bad).status == 404, "\(bad)")
    }
  }

  @Test("view: jobs say whether they are heavy") func heavy() {
    #expect(View.job(["id": 1, "type": "rust-build", "heavy": true])["heavy"] == true)
    #expect(View.job(["id": 2, "type": "other"])["heavy"] == false)
    let queue: [JSON] = [["id": 3, "heavy": true], ["id": 4]]
    #expect(View.waitRow(["id": 3, "position": 1, "blocked": "queue"], queue)["heavy"] == true)
    #expect(View.waitRow(["id": 4, "position": 2], queue)["heavy"] == false)
    #expect(View.waitRow(["id": 3, "position": 1], queue)["blocked"].isNull)
  }

  @Test("view: listens on 127.0.0.1 only and says when the port is taken") func listens() throws {
    let l = try View.Listener(port: 0)
    #expect(l.address == "127.0.0.1")
    l.close()
    let f = try Fixture()
    defer { f.clean() }
    let v = try f.start()
    defer { v.stop() }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: binary)
    p.arguments = ["view", "--port", String(v.port)]
    p.environment = f.env
    p.currentDirectoryURL = URL(fileURLWithPath: f.dir)
    let e = Pipe()
    p.standardError = e
    p.standardOutput = FileHandle.nullDevice
    try p.run()
    let err = String(decoding: e.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    #expect(p.terminationStatus == 1)
    #expect(like("^headroom: port \(v.port) is taken", err))
  }

  @Test("view: /api/state lists notes and marks instant failures in the last runs") func notesAndInstant() throws {
    let f = try Fixture()
    defer { f.clean() }
    func sync(_ args: [String]) throws -> Int32 {
      let p = Process()
      p.executableURL = URL(fileURLWithPath: binary)
      p.arguments = args
      p.environment = f.env
      p.currentDirectoryURL = URL(fileURLWithPath: f.dir)
      p.standardOutput = FileHandle.nullDevice
      p.standardError = FileHandle.nullDevice
      try p.run()
      p.waitUntilExit()
      return p.terminationStatus
    }
    #expect(try sync(["note", "folder mid-edit until 16:00", "--session", "92272bf7-x"]) == 0)
    #expect(try sync(["run", "--quiet", "--", "false"]) == 1)
    let v = try f.start()
    defer { v.stop() }
    let s = try JSON.parse(try get(v.port, "/api/state").body)
    #expect(s["notes"].array.count == 1)
    var n = s["notes"][0]
    #expect(n["expiresInS"].jsNum > 14000)
    for k in ["ageS", "expiresInS"] { n[k] = 0 }
    for k in ["createdAt", "expiresAt"] { n[k] = nil }
    #expect(n == ["id": 1, "project": .string(basename(f.dir)), "session": "92272bf7", "text": "folder mid-edit until 16:00", "ageS": 0, "expiresInS": 0, "createdAt": nil, "expiresAt": nil])
    #expect(s["last"][0]["instantFail"] == true)
    #expect(s["today"]["runs"] == 1)
    #expect(s["today"]["failedFast"] == 1)
    #expect(s["last"][0]["label"].isNull)
    let page = try get(v.port, "/").body
    #expect(like("<section id=\"notes\" hidden><\\/section>", page))
    #expect(like("Note from ", page))
  }

  @Test("view: /api/state names the commands the agents run, and a reading prunes old files of gone sessions") func named() throws {
    let f = try Fixture()
    defer { f.clean() }
    let state = f.dir + "/named-state", now = state + "/now"
    try mkdir(now)
    let T = (Date().timeIntervalSince1970).rounded(.down)
    func t(_ d: Double) -> String { String(Int(T - d)) }
    try put(now + "/sess-a", "\(t(3700)) 1000 Too old to match\t:\n\(t(241)) 1000 Run the \\\"quoted\\\" task\t:\n\(t(2001)) 1001 Wait for the sweep\t:\n")
    try put(now + "/sess-gone", "\(t(200000)) 424242 Gone\t:\n")
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: T - 2 * 86400)], ofItemAtPath: now + "/sess-gone")
    let v = try f.start([], ["HEADROOM_STATE": state])
    defer { v.stop() }
    let s = try JSON.parse(try get(v.port, "/api/state").body)
    let a = s["agents"].array.first { $0["pid"] == 1000 } ?? .null
    #expect(a["commands"] == [
      ["name": "Wait for the sweep", "ageS": 2000, "count": 1, "mb": 20, "cpu": 99, "procs": [["name": "node", "count": 1]], "headroom": nil, "agentId": nil, "loop": false],
      ["name": "Run the \"quoted\" task", "ageS": 240, "count": 3, "mb": 470, "cpu": 98, "procs": [["name": "node", "count": 2], ["name": "npm", "count": 1]], "headroom": nil, "agentId": nil, "loop": false],
    ])
    #expect(!a["groups"].array.contains { $0["name"] == "npm" })
    #expect(a["loops"] == ["count": 2, "shell": "zsh", "oldestS": 10800, "mb": 4])
    #expect(a["totals"]["procs"] == 12)
    #expect(JSON(s["agents"].array.filter { $0["pid"] != 1000 }.map { $0["commands"] }) == [[], []])
    #expect(!FileManager.default.fileExists(atPath: now + "/sess-gone"))
    #expect(FileManager.default.fileExists(atPath: now + "/sess-a"))
    let page = try get(v.port, "/").body
    #expect(like("a\\.commands \\|\\| \\[\\]", page))
    #expect(like("qGroup\\('run', 'running', 'Running'", page))
  }

  @Test("view: stops by itself when nobody asks") func stops() throws {
    let f = try Fixture()
    defer { f.clean() }
    let v = try f.start([], ["HEADROOM_VIEW_IDLE_SECONDS": "1"])
    defer { v.stop() }
    #expect(try get(v.port, "/").status == 200)
    let t0 = Date()
    let out = v.rest()
    v.p.waitUntilExit()
    let took = Date().timeIntervalSince(t0)
    #expect(v.p.terminationStatus == 0)
    #expect(took >= 0.9 && took < 5)
    #expect(like("headroom: view stopped after 1s without a request\\n$", out))
  }
}
