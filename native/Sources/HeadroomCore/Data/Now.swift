import Foundation

public enum Now {
  public static let NOW_DIR = "now"
  public static let NAME_LEN = 80
  static let KEEP_MS: Double = 86400000
  static let FILE = dataRe("^[A-Za-z0-9_-]{1,64}$")
  static let LINE = dataRe("^(\\d{1,12}) (\\d{1,10}) ([^\\n\\r\\u2028\\u2029]*)\\t:$")
  static let LINE2 = dataRe("^(\\d{1,12}) (\\d{1,10}) ([^\\t]*)\\t: =([A-Za-z0-9_-]{1,80}) ([A-Za-z0-9_-]{1,80}) ([01])(?: ([0-9.]{1,120}))?$")
  static let TRAILING_BAD = dataRe("\u{FFFD}+$")

  public static func decode(_ raw: String) -> String {
    let n = raw.jsLength
    for k in 0...min(6, n) {
      if let v = try? JSON.parse("\"\(raw.jsSlice(0, n - k))\""), case .string(let s) = v { return s }
    }
    return raw
  }

  public static func nameOf(_ raw: String) -> String? {
    Sessions.cutText(TRAILING_BAD.replace(decode(raw), ""), NAME_LEN)
  }

  public static func parseNames(_ text: String?, from: Int = 0) -> [JSON] {
    var out: [JSON] = []
    for (k, l) in (text ?? "").jsSplit("\n").enumerated() {
      let i = from + k
      if let m = LINE.exec(l) {
        out.append(["t": .number(Double(m[1]!)!), "ppid": .number(Double(m[2]!)!), "name": JSON(nameOf(m[3]!)), "i": JSON(i)])
        continue
      }
      if let x = LINE2.exec(l) {
        var r: JSON = [
          "t": .number(Double(x[1]!)!), "ppid": .number(Double(x[2]!)!), "name": JSON(nameOf(x[3]!)), "i": JSON(i),
          "u": x[4] == "-" ? .null : .string(x[4]!), "agentId": x[5] == "-" ? .null : .string(x[5]!), "bg": .bool(x[6] == "1"),
        ]
        if let p = x[7] { r["print"] = .string(p) }
        out.append(r)
      }
    }
    return out
  }

  public static func readNames(_ dir: String) -> [JSON] {
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
    var out: [JSON] = []
    for f in files where FILE.test(f) {
      if let t = Sessions.readUTF8(joinPath(dir, f)) { out += parseNames(t) }
    }
    return out
  }

  @discardableResult
  public static func pruneNames(_ dir: String, _ live: (Double) -> Bool, _ now: Double = nowMs()) -> Int {
    guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return 0 }
    var removed = 0
    for f in files where FILE.test(f) {
      let file = joinPath(dir, f)
      guard let m = Sessions.mtime(file), let text = Sessions.readUTF8(file) else { continue }
      if now - m < KEEP_MS { continue }
      if parseNames(text).contains(where: { live($0["ppid"].jsNum) }) { continue }
      if (try? FileManager.default.removeItem(atPath: file)) != nil || !fileExists(file) { removed += 1 }
    }
    return removed
  }
}
