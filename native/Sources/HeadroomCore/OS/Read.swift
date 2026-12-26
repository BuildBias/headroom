import Foundation

public enum Read {
  static let HEAVY: [(String, JSRegExp)] = [
    ("node", rx("^node$")), ("cargo", rx("^(cargo|rustc)$")), ("postgres", rx("^postgres")), ("chrome", rx("chrom", "i")), ("vm", rx("^(qemu|colima|limactl)")),
  ]

  static func num(_ v: String?) -> JSON {
    guard let v else { return .null }
    let n = JSON.string(v).jsNum
    return v.isEmpty || n.isNaN ? .null : .number(n)
  }

  public static func parseSysctl(_ text: String) -> JSON {
    let r = rx("^([\\w.]+):\\s*(.*)$")
    return .object(JSONObject(text.components(separatedBy: "\n").compactMap { l -> (String, JSON)? in
      guard let m = r.exec(l) else { return nil }
      return (m[1]!, .string(m[2]!.jsTrim))
    }))
  }

  public static func parseSwap(_ text: String?) -> JSON {
    func mb(_ v: Double, _ u: String) -> Double { roundTo(u == "G" ? v * 1024 : u == "K" ? v / 1024 : v, 2) }
    guard let text, let m = rx("total = ([\\d.]+)([KMG])\\s+used = ([\\d.]+)([KMG])").exec(text) else { return .null }
    return ["totalMB": .number(mb(JSON.string(m[1]!).jsNum, m[2]!)), "usedMB": .number(mb(JSON.string(m[3]!).jsNum, m[4]!))]
  }

  public static func parseMemoryFree(_ text: String?) -> JSON {
    num(text.flatMap { rx("memory free percentage:\\s*(\\d+)%").exec($0)?[1] })
  }

  public static func parseCounter(_ text: String?, _ name: String) -> JSON {
    num(rx("^\(name):\\s*(\\d+)", "m").exec(text ?? "")?[1])
  }

  public static func parseBattery(_ text: String) -> JSON {
    let source = JSON(rx("drawing from '([^']+)'").exec(text)?[1])
    guard let m = rx("InternalBattery.*?(\\d+)%;\\s*([^;]+);([^\\n]*)").exec(text) else { return ["present": false, "source": source] }
    let raw = m[2]!.jsTrim
    let state = raw == "AC attached" ? "on AC" : raw == "finishing charge" ? "charging" : raw
    let t = rx("(\\d+):(\\d+) remaining").exec(m[3]!)
    let minutes: JSON = t.map { .number(JSON.string($0[1]!).jsNum * 60 + JSON.string($0[2]!).jsNum) } ?? .null
    return ["present": true, "percent": .number(JSON.string(m[1]!).jsNum), "state": .string(state), "source": source, "minutesRemaining": minutes]
  }

  public static func parseThermal(_ text: String) -> JSON {
    ["speedLimit": num(rx("CPU_Speed_Limit\\s*=\\s*(\\d+)").exec(text)?[1])]
  }

  public static func parseRoute(_ text: String) -> JSON {
    let iface = JSON(rx("interface:\\s*(\\S+)").exec(text)?[1])
    return ["defaultRoute": .bool(!iface.isNull), "interface": iface]
  }

  public static func parseGpu(_ text: String?) -> JSON {
    var best: Double? = nil
    for m in rx("\"PerformanceStatistics\" = \\{([^}]*)\\}", "g").matchAll(text ?? "") {
      let v = num(rx("\"Device Utilization %\"=(\\d+)").exec(m[1]!)?[1]).or(num(rx("\"Renderer Utilization %\"=(\\d+)").exec(m[1]!)?[1]))
      if let d = v.asDouble { best = max(best ?? 0, d) }
    }
    return best.map { ["utilPercent": .number($0)] } ?? .null
  }

  static let wsRe = rx("\\s+")

  public static func parseNetstat(_ text: String?, _ iface: String?) -> JSON {
    let lines = (text ?? "").components(separatedBy: "\n")
    let head = wsRe.split(lines[0].jsTrim)
    guard let iface, !iface.isEmpty, let iIn = head.firstIndex(of: "Ibytes"), let iOut = head.firstIndex(of: "Obytes") else { return .null }
    let link = rx("^<Link#\\d+>$")
    for l in lines.dropFirst() {
      let c = wsRe.split(l.jsTrim)
      guard c[0] == iface, c.count > 2, link.test(c[2]) else { continue }
      func at(_ i: Int) -> JSON {
        let k = c.count - (head.count - i)
        return k >= 0 && k < c.count ? num(c[k]) : .null
      }
      let inBytes = at(iIn), outBytes = at(iOut)
      return inBytes.isNull || outBytes.isNull ? .null : ["inBytes": inBytes, "outBytes": outBytes]
    }
    return .null
  }

  public static func parseNettop(_ text: String?) -> [JSON] {
    var out: [JSON] = []
    let idRe = rx("^(.*)\\.(\\d+)$")
    for l in (text ?? "").components(separatedBy: "\n") {
      let c = l.components(separatedBy: ",")
      if c.count < 4 { continue }
      let id = c.dropLast(3).joined(separator: ","), inBytes = num(c[c.count - 3]), outBytes = num(c[c.count - 2])
      guard let m = idRe.exec(id), !inBytes.isNull, !outBytes.isNull else { continue }
      out.append(["pid": .number(JSON.string(m[2]!).jsNum), "name": .string(Procs.cut(.string(m[1]!))), "inBytes": inBytes, "outBytes": outBytes])
    }
    return out
  }

  public static let NET_MAX_AGE_MS: Double = 300000

  static func gap(_ prev: JSON, _ at: JSON) -> Double? {
    let dt = (at.isNull || !prev.isObject ? Double.nan : at.jsNum - prev["at"].jsNum) / 1000
    return dt > 0.2 && dt * 1000 <= NET_MAX_AGE_MS ? dt : nil
  }

  public static func netRate(_ prev: JSON, _ cur: JSON) -> JSON {
    let none: JSON = ["inBps": nil, "outBps": nil]
    guard let dt = gap(prev, cur["at"]), cur.truthy, prev["iface"] == cur["iface"],
          !(cur["inBytes"].jsNum < prev["inBytes"].jsNum), !(cur["outBytes"].jsNum < prev["outBytes"].jsNum) else { return none }
    return ["inBps": .number(jsRound((cur["inBytes"].jsNum - prev["inBytes"].jsNum) / dt)), "outBps": .number(jsRound((cur["outBytes"].jsNum - prev["outBytes"].jsNum) / dt))]
  }

  public static func netByProcess(_ prev: JSON, _ cur: JSON, top: Int = 5) -> JSON {
    guard let dt = gap(prev, cur["at"]), prev["procs"].truthy else { return .null }
    var order: [String] = [], by: [String: (count: Double, inB: Double, outB: Double)] = [:]
    for p in cur["procs"].array {
      let was = prev["procs"][p["pid"].jsText]
      guard was.truthy, was[0] == p["name"] else { continue }
      let dIn = p["inBytes"].jsNum - was[1].jsNum, dOut = p["outBytes"].jsNum - was[2].jsNum
      if dIn < 0 || dOut < 0 || dIn + dOut == 0 { continue }
      let name = p["name"].jsText
      if by[name] == nil { order.append(name); by[name] = (0, 0, 0) }
      by[name]!.count += 1
      by[name]!.inB += dIn
      by[name]!.outB += dOut
    }
    let sorted = jsSort(order) { a, b in
      let d = by[b]!.inB + by[b]!.outB - (by[a]!.inB + by[a]!.outB)
      return d != 0 ? d : localeCompare(a, b)
    }
    return .array(sorted.prefix(top).map { n -> JSON in
      let g = by[n]!
      return ["name": .string(n), "count": .number(g.count), "inBps": .number(jsRound(g.inB / dt)), "outBps": .number(jsRound(g.outB / dt))]
    })
  }

  public static func swapSample(_ dir: String?, _ file: String, _ cur: JSON) -> JSON {
    guard let dir else { return .null }
    let f = joinPath(dir, file)
    let prev = readText(f).flatMap { try? JSON.parse($0) } ?? .null
    try? mkdirp(dir)
    try? writeAtomic(f, cur.stringify())
    return prev
  }

  static func netSample(_ dir: String?, _ iface: String, _ bytes: JSON?, _ at: Double) -> JSON {
    guard let bytes, bytes.truthy else { return ["inBps": nil, "outBps": nil] }
    let cur: JSON = ["at": .number(at), "iface": .string(iface), "inBytes": bytes["inBytes"], "outBytes": bytes["outBytes"]]
    return netRate(swapSample(dir, "net-sample.json", cur), cur)
  }

  static func procSample(_ dir: String?, _ list: [JSON], _ at: Double) -> JSON {
    let procs = JSON.object(JSONObject(list.map { ($0["pid"].jsText, [$0["name"], $0["inBytes"], $0["outBytes"]]) }))
    return netByProcess(swapSample(dir, "nettop-sample.json", ["at": .number(at), "procs": procs]), ["at": .number(at), "procs": .array(list)])
  }

  public static func parsePs(_ text: String, top: Int = 5) -> JSON {
    let r = rx("^\\s*(\\d+)\\s+([\\d.,]+)\\s+(\\d+)\\s+(.+?)\\s*$")
    return summarize(text.components(separatedBy: "\n").dropFirst().compactMap { l -> JSON? in
      guard let m = r.exec(l) else { return nil }
      let cpu = m[2]!.range(of: ",").map { m[2]!.replacingCharacters(in: $0, with: ".") } ?? m[2]!
      return ["pid": .number(JSON.string(m[1]!).jsNum), "cpu": .number(JSON.string(cpu).jsNum), "rssMB": .number(jsRound(JSON.string(m[3]!).jsNum / 1024)), "name": .string(basename(m[4]!))]
    }, top: top)
  }

  public static func summarize(_ rows: [JSON], top: Int = 5) -> JSON {
    [
      "topMemory": .array(Array(jsSort(rows) { $1["rssMB"].jsNum - $0["rssMB"].jsNum }.prefix(top))),
      "topCpu": .array(Array(jsSort(rows) { $1["cpu"].jsNum - $0["cpu"].jsNum }.prefix(top))),
      "heavy": .object(JSONObject(HEAVY.map { k, r in (k, JSON(rows.filter { r.test($0["name"].jsText) }.count)) })),
    ]
  }

  public static func groups(_ rows: [JSON], top: Int = 8) -> JSON {
    var order: [String] = [], by: [String: JSON] = [:]
    for r in rows {
      let name = r["name"].jsText
      var g = by[name] ?? ["name": r["name"], "count": 0, "mb": 0, "cpu": 0]
      if by[name] == nil { order.append(name) }
      g["count"] = .number(g["count"].jsNum + 1)
      g["mb"] = .number(g["mb"].jsNum + r["rssMB"].jsNum)
      g["cpu"] = .number(g["cpu"].jsNum + (r["pcpu"].isNull ? r["cpu"].or(0) : r["pcpu"]).jsNum)
      by[name] = g
    }
    let all = order.map { n -> JSON in
      var g = by[n]!
      g["cpu"] = .number(roundTo(g["cpu"].jsNum, 1))
      return g
    }
    return [
      "memory": .array(Array(jsSort(all) { $1["mb"].jsNum - $0["mb"].jsNum }.prefix(top))),
      "cpu": .array(Array(jsSort(all) { $1["cpu"].jsNum - $0["cpu"].jsNum }.prefix(top))),
    ]
  }

  public static func readDisk(_ dir: String = Paths.home()) -> JSON? {
    var s = statfs()
    guard statfs(dir, &s) == 0 else { return nil }
    let total = Double(s.f_blocks) * Double(s.f_bsize), free = Double(s.f_bavail) * Double(s.f_bsize)
    return ["freeBytes": .number(free), "totalBytes": .number(total), "freeGB": .number(roundTo(free / 1e9)), "usedPercent": .number(jsRound((1 - free / total) * 100))]
  }

  public static func readAll(dir: String? = nil, net: Bool = false) -> (readings: JSON, errors: JSON) {
    var errors = JSONObject()
    let q = DispatchQueue.global()
    let g = DispatchGroup()
    var ntop: (ok: Bool, out: String, err: String?)? = nil
    var gpuR: JSON = .null, route: (ok: Bool, iface: String?, err: String?) = (false, nil, nil)
    if net {
      g.enter()
      q.async { ntop = Native.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"]); g.leave() }
    }
    g.enter()
    q.async { gpuR = Native.gpu(); g.leave() }
    g.enter()
    q.async { route = Native.defaultRoute(); g.leave() }
    let ps = Native.allProcs()
    g.wait()
    let at = nowMs()
    let procRows = ps.rows
    var steps: [(String, () throws -> JSON)] = []
    steps.append(("memory", {
      let r = Native.memory()
      if r.entries.allSatisfy({ $0.value.isNull }) { throw JSONError(message: "no memory readings") }
      if r["freePercent"].isNull { errors["memory"] = "memory_pressure gave no free percentage" }
      return r
    }))
    steps.append(("cpu", { Native.cpu() }))
    steps.append(("disk", {
      guard let d = readDisk() else { throw JSONError(message: "statfs failed") }
      return d
    }))
    steps.append(("battery", {
      guard let b = Native.battery() else { throw JSONError(message: "no power source information") }
      return b
    }))
    steps.append(("thermal", { Native.thermal() }))
    steps.append(("gpu", { gpuR }))
    steps.append(("network", {
      if !route.ok { throw JSONError(message: route.err ?? "route failed") }
      var r: JSON = ["defaultRoute": .bool(route.iface != nil), "interface": JSON(route.iface)]
      var rate: JSON = ["inBps": nil, "outBps": nil]
      if let iface = route.iface { rate = netSample(dir, iface, Native.ifBytes(iface), at) }
      for (k, v) in rate.entries { r[k] = v }
      return r
    }))
    steps.append(("processes", {
      if !ps.ok { throw JSONError(message: ps.err ?? "ps failed") }
      var p = summarize(procRows.map { r -> JSON in var x = r; x["cpu"] = r["pcpu"]; return x })
      p["groups"] = groups(procRows)
      p["apps"] = .array(Apps.list(procRows, Apps.sample(dir, procRows, at), owner: Apps.ownerOf))
      if net {
        p["byNet"] = .null
        if let ntop, ntop.ok { p["byNet"] = procSample(dir, parseNettop(ntop.out), at) }
      }
      return p
    }))
    steps.append(("leftovers", {
      if !ps.ok { throw JSONError(message: ps.err ?? "ps failed") }
      let l = Procs.leftovers(procRows)
      return [
        "summary": l["summary"], "spinningCount": l["spinningCount"], "cores": l["cores"], "loopCount": l["loopCount"], "oldestS": l["oldestS"],
        "longLived": .array(l["longLived"].array.map { ["name": $0["name"], "ageS": $0["ageS"], "mb": $0["mb"]] }),
      ]
    }))
    steps.append(("agentProcs", {
      if !ps.ok { throw JSONError(message: ps.err ?? "ps failed") }
      return .array(Procs.agentProcs(procRows).map { Procs.dated($0, at / 1000) })
    }))
    var readings = JSONObject()
    for (name, step) in steps {
      do {
        readings[name] = try step()
      } catch {
        readings[name] = .null
        errors[name] = .string("\(error)")
      }
    }
    return (.object(readings), .object(errors))
  }
}

fileprivate func rx(_ source: String, _ flags: String = "") -> JSRegExp { try! JSRegExp(source, flags) }
