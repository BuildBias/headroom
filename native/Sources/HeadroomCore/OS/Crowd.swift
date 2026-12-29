import Darwin
import Foundation

public final class Crowd {
  struct One {
    let start: Double, program: String
    var round = 0, readAge = 0.0, ppid = 0.0, pgid = 0.0, ageS = 0.0, isHidden = false
    var cpuS: Double?, worked: UInt64 = 0, still = 0, pcpu = 0.0, rssMB = 0.0
    var path: String?, name = "", told: String?
    var nj: Double?, footMB = 0.0, resp: Double?, before: (at: Double, nj: Double)?, last: (at: Double, nj: Double)?, watts: Double?
    var command: (print: JSON, wrapped: JSON, ends: Bool)?
  }

  static let GAP_MS = 1000.0
  static let SETTLED_S = 10.0

  var all: [Double: One] = [:]
  var round = 0, sampledAt = 0.0

  public init() {}

  public var isPrimed: Bool { all.values.contains { $0.last != nil } }

  static func list() -> [kinfo_proc] {
    var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0], size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0 else { return [] }
    let one = MemoryLayout<kinfo_proc>.stride
    var out = [kinfo_proc](repeating: kinfo_proc(), count: size / one + 64)
    size = out.count * one
    return sysctl(&mib, 3, &out, &size, nil, 0) == 0 ? Array(out.prefix(size / one)) : []
  }

  public func look(whole: Bool) {
    round += 1
    let list = Crowd.list()
    sampledAt = nowMs()
    var t = proc_taskinfo(), path = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
    let size = Int32(MemoryLayout<proc_taskinfo>.size)
    for k in list {
      let pid = k.kp_proc.p_pid, isSeen = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &t, size) == size
      let key = Double(pid), began = k.kp_proc.p_un.__p_starttime, start = Double(began.tv_sec) + Double(began.tv_usec) / 1e6, program = Native.cString(k.kp_proc.p_comm)
      var p = all[key].flatMap { $0.start == start && $0.program == program ? $0 : nil } ?? One(start: start, program: program)
      if p.round == 0 || p.readAge < Crowd.SETTLED_S {
        (p.path, p.command, p.readAge) = (proc_pidpath(pid, &path, UInt32(path.count)) > 0 ? String(cString: path) : nil, nil, sampledAt / 1000 - start)
        p.name = p.path.map(basename) ?? Native.longName(pid) ?? program
      }
      (p.round, p.ppid, p.pgid, p.isHidden) = (round, Double(k.kp_eproc.e_ppid), Double(k.kp_eproc.e_pgid), !isSeen)
      p.ageS = max(0, (sampledAt / 1000 - start).rounded(.down))
      if isSeen {
        p.rssMB = jsRound(Double(t.pti_resident_size / 1024) / 1024)
        p.cpuS = roundTo(Double(t.pti_total_user + t.pti_total_system) * Native.timebase / 1e9, 2)
        let worked = t.pti_total_user + t.pti_total_system
        (p.still, p.worked) = (worked == p.worked ? p.still + 1 : 0, worked)
        if whole { p.pcpu = p.still > 1 ? 0 : roundTo(Native.threadUsage(pid, Int(t.pti_threadnum)) ?? 0, 1) }
      }
      if p.nj == nil || p.still == 0 {
        let u = Native.usage(pid)
        (p.nj, p.footMB) = (u?.nj, jsRound((u?.foot ?? 0) / 1048576))
      }
      if let nj = p.nj {
        if let last = p.last, sampledAt - last.at >= Crowd.GAP_MS { p.before = last }
        if p.last == nil || p.before?.at == p.last?.at { p.last = (sampledAt, nj) }
        p.watts = p.before.flatMap { nj >= $0.nj ? (nj - $0.nj) / 1e6 / (sampledAt - $0.at) : nil }
        if whole { p.resp = Native.responsible(pid).map { Double($0) } }
      }
      all[key] = p
    }
    all = all.filter { $0.value.round == round }
    ask(whole ? all.filter { $0.value.isHidden }.map(\.key) : [])
  }

  func ask(_ hidden: [Double]) {
    if hidden.isEmpty { return }
    let isNew = hidden.contains { all[$0]?.told == nil }
    let r = Native.run("/bin/ps", ["-o", "pid,time,pcpu,rss" + (isNew ? ",comm" : ""), "-p", hidden.sorted().map { jsNumber($0) }.joined(separator: ",")])
    var answered = Set<Double>()
    for l in r.out.split(separator: "\n") {
      let w = l.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true).map(String.init)
      guard w.count >= 4, let pid = Double(w[0]), all[pid] != nil else { continue }
      answered.insert(pid)
      all[pid]!.cpuS = Procs.parseClock(w[1]).asDouble
      all[pid]!.pcpu = Double(w[2].replacingOccurrences(of: ",", with: ".")) ?? 0
      all[pid]!.rssMB = jsRound((Double(w[3]) ?? 0) / 1024)
      if w.count > 4 { all[pid]!.told = basename(w[4].jsTrim) }
    }
    if !answered.isEmpty { for pid in hidden where !answered.contains(pid) { all[pid] = nil } }
  }

  static func row(_ pid: Double, _ p: One) -> JSON {
    var row: JSON = [
      "pid": .number(pid), "ppid": .number(p.ppid), "pgid": .number(p.pgid), "ageS": .number(p.ageS), "cpuS": JSON(p.cpuS), "pcpu": .number(p.pcpu), "rssMB": .number(p.rssMB),
      "name": .string(p.isHidden ? p.told ?? p.name : p.name),
    ]
    if let nj = p.nj {
      (row["nj"], row["footMB"]) = (.number(nj), .number(p.footMB))
      if let r = p.resp { row["resp"] = .number(r) }
    }
    return row
  }

  public var rows: [JSON] { all.keys.sorted().map { Crowd.row($0, all[$0]!) } }

  public var watts: [Double: Double] { all.compactMapValues(\.watts) }

  public var spinning: Int { all.values.filter { p in p.cpuS.map { Procs.spins(p.ageS, $0) } ?? false }.count }

  public func owner(_ pid: Double) -> JSON? { all[pid]?.path.map(Apps.owner) }

  public func agents(whole: Bool) -> [JSON] {
    var kids: [Double: [Double]] = [:], keep = Set<Double>(), todo: [Double] = []
    for (pid, p) in all {
      if p.ppid != pid { kids[p.ppid, default: []].append(pid) }
      if Procs.AGENTS[p.name] != nil { todo.append(pid) }
    }
    while let pid = todo.popLast() { if keep.insert(pid).inserted { todo += kids[pid] ?? [] } }
    if !whole { ask(keep.filter { all[$0]!.isHidden }) }
    return keep.sorted().compactMap { pid in
      guard var p = all[pid] else { return nil }
      if !whole && !p.isHidden { p.pcpu = roundTo(Native.threadUsage(pid_t(pid)) ?? 0, 1) }
      if p.command == nil, case let d = Procs.dated(["pid": .number(pid)], 0), d.has("wrapped") {
        p.command = (d["print"], d["wrapped"], d["ends"].truthy)
        all[pid]!.command = p.command
      }
      var r: JSON = [
        "pid": .number(pid), "ppid": .number(p.ppid), "ageS": .number(p.ageS), "cpuS": JSON(p.cpuS), "pcpu": .number(p.pcpu), "rssMB": .number(p.rssMB),
        "name": .string(Procs.cut(.string(p.isHidden ? p.told ?? p.name : p.name))), "start": .number(jsRound(sampledAt / 1000 - p.ageS)),
      ]
      if let c = p.command { (r["print"], r["wrapped"]) = (c.print, c.wrapped) }
      if p.command?.ends == true { r["ends"] = true }
      return r
    }
  }

  func up(_ pid: Double, _ isMore: (Double, One) -> Bool = { _, _ in true }) -> [Double] {
    var out = [pid]
    while out.count < 64, let p = all[out.last!], p.ppid > 1, let next = all[p.ppid], isMore(p.ppid, next) { out.append(p.ppid) }
    return out
  }

  func family(_ roots: [Double]) -> [Double] {
    var kids: [Double: [Double]] = [:], seen = Set<Double>(), todo = roots
    for (pid, p) in all where p.ppid != pid { kids[p.ppid, default: []].append(pid) }
    while let pid = todo.popLast() { if all[pid] != nil, seen.insert(pid).inserted { todo += kids[pid] ?? [] } }
    return seen.sorted()
  }

  func detached(_ mine: [Double], jobs: [JSON], sids: Set<String>, sessions: (Double) -> [String] = Shell.sessions, ports: (Double) -> [Int] = Idle.listening) -> [JSON] {
    let agents = mine.filter { Procs.AGENTS[all[$0]?.name ?? ""] != nil }, terminals = Set(agents.compactMap { all[$0]?.resp })
    let taken = Set(mine + family(jobs.flatMap { [$0["pid"], $0["childPid"]] }.compactMap(\.asDouble))), groups = Set(jobs.compactMap { $0["childPid"].asDouble })
    var found: [Double: [(pid: Double, ports: [Int], sid: String?)]] = [:]
    for (pid, p) in all {
      guard !p.isHidden, p.name != "headroom", !taken.contains(pid), !groups.contains(p.pgid), let r = p.resp, r != pid, terminals.contains(r) || taken.contains(r),
            case let open = ports(pid), !open.isEmpty else { continue }
      let sid = taken.contains(r) ? nil : sessions(pid).first(where: sids.contains)
      if !taken.contains(r), sid == nil { continue }
      found[up(pid) { $0 != r && $1.resp == r }.last!, default: []].append((pid, open, sid))
    }
    return found.keys.sorted().map { root in
      let list = found[root]!.sorted { $0.pid < $1.pid }, first = list[0], pids = family([root])
      return [
        "pid": .number(root), "program": .string(Procs.cut(.string(all[first.pid]!.name))), "ports": JSON(Set(list.flatMap(\.ports)).sorted()), "project": JSON(Native.folder(pid_t(first.pid))),
        "ageS": .number(all[root]!.ageS), "mb": .number(pids.reduce(0) { $0 + all[$1]!.footMB }), "session": JSON(first.sid), "owners": first.sid == nil ? JSON(up(all[first.pid]!.resp!)) : [],
        "pids": JSON(pids),
      ]
    }
  }
}
