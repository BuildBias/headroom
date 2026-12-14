import HeadroomCore

enum LedgerCommand {
  static func run(_ c: CLI) throws {
    let only = c.opt("--type")
    let db = try Store.open()
    let estimates = try Store.loadEstimates(db, c.types, c.limits)
    var keys: [String] = []
    var by: [String: (type: String, project: JSON, list: [JSON])] = [:]
    for r in try Store.rows(db).reversed() {
      if let only, !only.isEmpty, r["type"].jsText != only { continue }
      let k = Estimate.projectKey(r["type"].jsText, r["project"])
      if by[k] == nil {
        by[k] = (r["type"].jsText, r["project"], [])
        keys.append(k)
      }
      by[k]!.list.append(r)
    }
    let groups = jsSort(keys.map { by[$0]! }) { a, b in
      let t = localeCompare(a.type, b.type)
      return t != 0 ? t : localeCompare(a.project.isNull ? "" : a.project.jsText, b.project.isNull ? "" : b.project.jsText)
    }
    let data = groups.map { g in Report.typeSummary(g.type, g.list, Estimate.estimateOf(estimates, g.type, g.project), g.project) }
    c.say(.array(data), Report.ledgerText(data))
  }
}
