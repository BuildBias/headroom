import Foundation
@testable import HeadroomCore

private final class Marker {}

let builtBinary: String = {
  var info = Dl_info()
  let here = unsafeBitCast(Marker.self as AnyClass, to: UnsafeRawPointer.self)
  guard dladdr(here, &info) != 0, let name = info.dli_fname else { fatalError("test bundle path not found") }
  var url = URL(fileURLWithPath: String(cString: name))
  while url.path != "/" && url.pathExtension != "xctest" { url = url.deletingLastPathComponent() }
  let exe = url.deletingLastPathComponent().appendingPathComponent("headroom").path
  guard url.pathExtension == "xctest", FileManager.default.isExecutableFile(atPath: exe) else { fatalError("headroom binary not built next to \(url.path)") }
  return exe
}()

func looked(_ db: Database, _ env: [String: String], _ depth: Scan.Depth = .status) throws -> JSON {
  let w = Watch(db, env: ["HEADROOM_CONFIG": "/none"].merging(env) { $1 })
  _ = try Book.apply(db, try w.look(depth, nil))
  return w.seen.result
}

extension Idle {
  static func tellIdle(_ db: Database, _ c: TellCtx) throws -> [JSON] { try say(db, try left(db, c)) }
}

extension Recent {
  static func recordPeaks(_ db: Database, _ rows: [JSON], _ at: Double, _ sessions: JSON) throws -> Int {
    var seen: [JSON] = []
    _ = Procs.agents(rows, [], at: at, sessions: sessions.array, recent: { f, now in
      seen += running(f, now)
      return .null
    })
    try save(db, seen, at)
    return seen.count
  }

  static func recentFn(_ db: Database, _ now: Double) throws -> (JSON, JSON) -> JSON {
    let look = Lookup(peaks: try peaks(db, now), runs: try runs(db, now), names: names(db, now))
    return { f, running in recentOf(f, running, look, now) }
  }
}

let isNormalPriority = Serve.priority() == 31 && getpriority(PRIO_PROCESS, 0) == 0

let isVirtualMac: Bool = {
  var v: Int32 = 0, n = MemoryLayout<Int32>.size
  return sysctlbyname("kern.hv_vmm_present", &v, &n, nil, 0) == 0 && v == 1
}()

let HOOK_LIMIT_S: Double = 120

private let watchdog = DispatchQueue(label: "watchdog")

func bound(_ p: Process, _ seconds: Double = HOOK_LIMIT_S) {
  let pid = p.processIdentifier
  watchdog.asyncAfter(deadline: .now() + seconds) { if p.isRunning { kill(pid, SIGKILL) } }
}
