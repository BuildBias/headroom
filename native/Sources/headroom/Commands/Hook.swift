import Foundation
import HeadroomCore

enum HookCommand {
  static let tellRe = try! JSRegExp("^headroom: [\\w .,;:()'+?-]{1,200}$")

  static func run(_ c: CLI) throws {
    let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    let tell = (Env.get("HEADROOM_TELL") ?? "").components(separatedBy: "\\n").filter { tellRe.test($0) }
    let out: JSON?
    do { out = try Hook.answer(input, c.limits, c.types, tell: tell) } catch { out = Hook.context(tell) }
    if let out { c.out(out.stringify()) }
    c.exitCode = 0
  }
}
