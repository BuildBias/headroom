import Foundation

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

let HOOK_LIMIT_S: Double = 120

func bound(_ p: Process, _ seconds: Double = HOOK_LIMIT_S) {
  let pid = p.processIdentifier
  DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { if p.isRunning { kill(pid, SIGKILL) } }
}
