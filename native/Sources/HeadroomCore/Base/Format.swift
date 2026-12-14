import Foundation

public enum Format {
  public static func span(_ s0: Double?) -> String {
    guard let s0 else { return "unknown" }
    let s = jsRound(s0)
    if s < 60 { return "\(s.js)s" }
    if s < 3600 { return "\((s / 60).rounded(.down).js)m\(s.truncatingRemainder(dividingBy: 60).js.padStart(2, "0"))s" }
    return "\((s / 3600).rounded(.down).js)h\((s / 60).rounded(.down).truncatingRemainder(dividingBy: 60).js.padStart(2, "0"))m"
  }

  public static func span(_ s: JSON) -> String { span(s.asDouble) }

  public static func roughSpan(_ s: Double?) -> String {
    guard let s else { return "unknown" }
    if s < 60 { return "\(jsRound(s).js)s" }
    if s < 3600 { return "\(jsRound(s / 60).js)m" }
    if s < 172800 { return "\(jsRound(s / 3600).js)h" }
    return "\(jsRound(s / 86400).js)d"
  }

  public static func roughSpan(_ s: JSON) -> String { roughSpan(s.asDouble) }

  public static func size(_ mb: Double?) -> String {
    guard let mb else { return "unknown" }
    return abs(mb) >= 1000 ? "\(toFixed(mb / 1000, 1)) GB" : "\(jsRound(mb).js) MB"
  }

  public static func size(_ mb: JSON) -> String { size(mb.asDouble) }

  public static func gb(_ mb: Double?) -> String { "\(toFixed(max(0, mb ?? 0) / 1000, 1)) GB" }

  public static func gb(_ mb: JSON) -> String { gb(mb.asDouble) }

  public static func who(_ j: JSON, _ extra: String? = nil) -> String {
    let more = [j["session"].truthy ? "session \(j["session"].jsText.jsSlice(0, 8))" : nil, extra].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    return "\(j["type"])\(j["label"].truthy ? " \"\(j["label"])\"" : "") in \(j["project"].or("?"))\(more.isEmpty ? "" : " (\(more))")"
  }

  public static func plural(_ n: Double, _ w: String) -> String { "\(n.js) \(w)\(n == 1 ? "" : "s")" }
  public static func plural(_ n: Int, _ w: String) -> String { plural(Double(n), w) }
  public static func plural(_ n: JSON, _ w: String) -> String { "\(n) \(w)\(n.asDouble == 1 ? "" : "s")" }
}
