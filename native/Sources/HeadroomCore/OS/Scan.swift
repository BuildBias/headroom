import Foundation

public final class Scan {
  public enum Depth: Int { case icon, status, panel }

  static let NET_EVERY_MS = 0.8 * Read.NET_MAX_AGE_MS

  struct Samples {
    var older: JSON = .null, newer: JSON = .null

    mutating func add(_ now: JSON) -> JSON {
      if newer.isNull || now["at"].jsNum - newer["at"].jsNum >= Crowd.GAP_MS { (older, newer) = (newer, now) }
      return older
    }
  }

  public let crowd = Crowd()
  var line = Samples(), talkers = Samples()

  public init() {}

  public var isPrimed: Bool { crowd.isPrimed && !talkers.newer.isNull }

  func nettop() -> [JSON]? {
    let r = Native.run("/usr/bin/nettop", ["-n", "-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"])
    return r.ok ? Read.parseNettop(r.out) : nil
  }

  func byNet(_ list: [JSON], _ at: Double) -> JSON {
    let now: JSON = ["at": .number(at), "procs": .object(JSONObject(list.map { ($0["pid"].jsText, [$0["name"], $0["inBytes"], $0["outBytes"]]) }))]
    return Read.netByProcess(talkers.add(now), ["at": .number(at), "procs": .array(list)])
  }

  func network() throws -> JSON {
    let route = Native.defaultRoute()
    if !route.ok { throw JSONError(message: route.err ?? "route failed") }
    var r: JSON = ["defaultRoute": .bool(route.iface != nil), "interface": JSON(route.iface), "inBps": nil, "outBps": nil]
    if let iface = route.iface, let b = Native.ifBytes(iface) {
      let now: JSON = ["at": .number(crowd.sampledAt), "iface": .string(iface), "inBytes": b["inBytes"], "outBytes": b["outBytes"]]
      for (k, v) in Read.netRate(line.add(now), now).entries { r[k] = v }
    }
    return r
  }

  func processes(_ rows: [JSON], _ depth: Depth, _ list: [JSON]?) -> JSON {
    var p = depth == .status ? Read.summarize(rows.map { r -> JSON in var x = r; x["cpu"] = r["pcpu"]; return x }) : .emptyObject
    p["groups"] = Read.groups(rows)
    p["apps"] = .array(Apps.list(rows, crowd.watts, owner: crowd.owner))
    if depth == .panel { p["byNet"] = list.map { byNet($0, crowd.sampledAt) } ?? .null }
    return p
  }

  public func take(_ depth: Depth) -> (readings: JSON, errors: JSON) {
    let isWhole = depth != .icon
    var list: [JSON]?
    let g = DispatchGroup()
    if depth == .panel || depth == .icon && nowMs() - talkers.newer["at"].or(0).jsNum >= Scan.NET_EVERY_MS { DispatchQueue.global().async(group: g) { [self] in list = nettop() } }
    crowd.look(whole: isWhole)
    g.wait()
    if depth == .icon, let list { _ = byNet(list, crowd.sampledAt) }
    let rows = isWhole ? crowd.rows : []
    var readings = JSONObject(), errors = JSONObject()
    func step(_ name: String, _ read: () throws -> JSON) {
      do { readings[name] = try read() } catch {
        readings[name] = .null
        errors[name] = .string("\(error)")
      }
    }
    step("memory") {
      let r = Native.memory()
      if r.entries.allSatisfy({ $0.value.isNull }) { throw JSONError(message: "no memory readings") }
      if r["freePercent"].isNull { errors["memory"] = "memory_pressure gave no free percentage" }
      return r
    }
    step("cpu") { Native.cpu() }
    step("disk") {
      guard let d = Read.readDisk() else { throw JSONError(message: "statfs failed") }
      return d
    }
    step("battery") {
      guard let b = Native.battery() else { throw JSONError(message: "no power source information") }
      return b
    }
    step("thermal") { Native.thermal() }
    if isWhole { step("gpu") { Native.gpu() } }
    step("network", network)
    if isWhole { step("processes") { processes(rows, depth, list) } }
    step("leftovers") {
      if !isWhole { return ["spinningCount": JSON(crowd.spinning)] }
      let l = Procs.leftovers(rows)
      return [
        "summary": l["summary"], "spinningCount": l["spinningCount"], "cores": l["cores"], "loopCount": l["loopCount"], "oldestS": l["oldestS"],
        "longLived": .array(l["longLived"].array.map { ["name": $0["name"], "ageS": $0["ageS"], "mb": $0["mb"]] }),
      ]
    }
    step("agentProcs") { .array(crowd.agents(whole: isWhole)) }
    if isWhole { Apps.forget(except: Set(crowd.all.values.compactMap(\.path))) }
    return (.object(readings), .object(errors))
  }

  public func prime() {
    if isPrimed { return }
    let list = nettop()
    crowd.look(whole: false)
    _ = byNet(list ?? [], crowd.sampledAt)
    _ = try? network()
    usleep(useconds_t(Crowd.GAP_MS * 1000))
  }
}
