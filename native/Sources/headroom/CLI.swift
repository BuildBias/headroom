import Foundation
import HeadroomCore

public final class CLI {
  public let cmd: String
  public let flags: [String]
  public let json: Bool
  public let here: String
  public private(set) lazy var limits = Limits.loadLimits()
  private lazy var built = Result { try Types.buildTypes(limits["types"]) }
  public var types: TypeSet { (try? built.get()) ?? Types.defaultTypes }
  public var exitCode: Int32 = 0

  public init(_ argv: [String]) {
    cmd = argv.first ?? ""
    flags = Array(argv.dropFirst())
    json = flags.contains("--json")
    here = basename(FileManager.default.currentDirectoryPath)
  }

  public var typesError: Error? {
    guard case .failure(let e) = built else { return nil }
    return JSONError(message: "headroom.config.json types are broken: \(e)")
  }

  public func out(_ s: String) { print(s) }

  public func err(_ s: String) { stderrWrite(s) }

  public func say(_ data: JSON, _ text: @autoclosure () -> String) { out(json ? data.stringify(2) : text()) }

  public func fail(_ msg: String) {
    err("headroom: \(msg)\n")
    exitCode = 2
  }

  public func opt(_ name: String) -> String? {
    guard let i = flags.firstIndex(of: name) else { return nil }
    return i + 1 < flags.count ? flags[i + 1] : nil
  }

  public func notPorted() {
    fail("\(cmd) is not ported to the native build yet")
  }
}

func row(_ k: String, _ text: String) -> String { "\(k.padEnd(9)) \(text)" }
func sid(_ s: JSON) -> String { s.truthy ? s.jsText.jsSlice(0, 8) : "-" }
func q(_ v: JSON) -> String { v.isNull ? "?" : v.jsText }
func short(_ s: String) -> String { s.jsLength > 28 ? s.jsSlice(0, 27) + "…" : s }
