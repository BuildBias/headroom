import Foundation
import HeadroomCore

enum RunCommand {
  struct Args {
    var env: [String] = []
    var priority: String? = nil
    var force = false
    var keepTmp = false
    var ownTmp: Bool? = nil
    var quiet = Env.get("HEADROOM_QUIET") == "1"
    var type: String? = nil
    var label: String? = nil
    var maxWait: String? = nil
    var session: String? = nil
    var argv: [String] = []
  }

  static func runArgs(_ args: [String]) -> Args {
    var o = Args()
    var i = 0
    while i < args.count {
      let a = args[i]
      if a == "--" { i += 1; break }
      if a == "--force" { o.force = true }
      else if a == "--quiet" { o.quiet = true }
      else if a == "--keep-tmp" { o.keepTmp = true }
      else if a == "--no-own-tmp" { o.ownTmp = false }
      else if ["--type", "--label", "--priority", "--max-wait", "--session", "--env"].contains(a) {
        i += 1
        let v = i < args.count ? args[i] : nil
        switch a {
        case "--type": o.type = v
        case "--label": o.label = v
        case "--priority": o.priority = v
        case "--max-wait": o.maxWait = v
        case "--env": if let v { o.env.append(v) }
        default: o.session = v
        }
      } else { break }
      i += 1
    }
    o.argv = i < args.count ? Array(args[i...]) : []
    return o
  }

  static func typeOf(_ name: String?, _ cmd: String, _ types: TypeSet) -> JobType? {
    if let name, !name.isEmpty { return types.named(name) }
    return Types.locate(cmd, types)?.type ?? types.other
  }

  static func run(_ c: CLI) throws {
    let o = runArgs(c.flags)
    var type: JobType? = nil
    let broken = c.typesError
    if broken == nil { type = typeOf(o.type, o.argv.joined(separator: " "), c.types) }
    let maxWait = o.maxWait.map { JSON.string($0).jsNum }
    let priority = o.priority.map { JSON.string($0).jsNum } ?? 0
    if o.argv.isEmpty { c.fail("run needs a command after --") }
    else if broken == nil && type == nil { c.fail("unknown type \(o.type ?? "undefined"); known: \((c.types.list.map(\.name) + ["other"]).joined(separator: ", "))") }
    else if let m = maxWait, !(m >= 0) { c.fail("--max-wait needs a number of seconds") }
    else if !(priority.isFinite && priority.rounded() == priority) { c.fail("--priority needs a whole number") }
    else {
      var fallback = c.types.other
      fallback.heavy = false
      fallback.name = "other"
      var options = Run.Options(
        type: type ?? fallback, argv: o.argv, label: o.label, priority: priority, maxWait: maxWait, force: o.force, session: o.session,
        keepTmp: o.keepTmp, ownTmp: o.ownTmp ?? (c.limits["queue"]["ownTmp"] != .bool(false)), quiet: o.quiet, broken: broken)
      options.env = o.env
      c.exitCode = Run.run(c.limits, c.types, options)
    }
  }
}
