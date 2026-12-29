import Foundation
import HeadroomCore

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

let isNormalPriority = Serve.priority() == 31 && getpriority(PRIO_PROCESS, 0) == 0

let HOOK_LIMIT_S: Double = 120

private let watchdog = DispatchQueue(label: "watchdog")

func bound(_ p: Process, _ seconds: Double = HOOK_LIMIT_S) {
  let pid = p.processIdentifier
  watchdog.asyncAfter(deadline: .now() + seconds) { if p.isRunning { kill(pid, SIGKILL) } }
}
