import HeadroomCore

enum ProcsCommand {
  static func run(_ c: CLI) throws {
    let ps = Native.run("/bin/ps", Procs.PROCS_ARGS, timeout: 5)
    if !ps.ok { return c.fail("ps failed") }
    var rows = Procs.parseProcs(ps.out)
    let at = nowMs()
    let live = Set(rows.map { $0["pid"].jsNum })
    let sessions = Sessions.sessionFacts(Store.stateDir(), live: { live.contains($0) }, now: at)
    var jobs: [JSON] = []
    var estimates: JSON = .null
    let work = Subwork.Memory()
    do {
      let d = try Store.open()
      defer { d.close() }
      let all = try Store.queue(d)
      jobs = all["waiting"].array + all["running"].array + all["finishing"].array
      _ = try Subwork.refreshSubwork(d, live: { live.contains($0) }, now: at, memory: work)
      estimates = try Store.loadEstimates(d, c.types, c.limits)
      var marked: [Double: JSON] = [:]
      for r in try Idle.idleRows(d, Procs.agentProcs(rows), at, c.limits) { marked[r["pid"].jsNum] = r }
      rows = rows.map { r in
        guard let m = marked[r["pid"].jsNum] else { return r }
        var o = r
        for k in ["start", "idleS", "listen"] { o[k] = m[k] }
        return o
      }
    } catch {}
    var data = Procs.leftovers(rows)
    let agents = Subwork.attachNotes(Procs.agents(rows, jobs, at: at, sessions: sessions, idleLimit: Idle.limitFn(c.limits, c.types, estimates)), work.note)
    data["agents"] = .array(agents)
    c.say(data, ([Procs.procsText(data)] + Idle.idleText(agents, c.limits["queue"])).joined(separator: "\n"))
  }
}
