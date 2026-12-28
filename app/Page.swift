import WebKit

final class Page: NSObject, WKURLSchemeHandler {
  static let SCHEME = "headroom"
  static let HOME = URL(string: "headroom://panel/")!
  static let RULES = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: 'self'; connect-src 'self'"

  let ask: ([String: Any], @escaping Feed.Answer) -> Void
  private var tasks: [ObjectIdentifier: WKURLSchemeTask] = [:], held: [ObjectIdentifier] = [], icons: [String: Data] = [:]
  private var state: Data?, isLost = false

  init(ask: @escaping ([String: Any], @escaping Feed.Answer) -> Void) { self.ask = ask }

  func forget() { state = nil }

  func take(_ s: Data) -> Bool {
    (state, isLost) = (s, false)
    defer { held = [] }
    held.forEach { answer($0, s) }
    return !held.isEmpty
  }

  func lose() {
    (state, isLost) = (nil, true)
    held.forEach { answer($0, nil, 503) }
    held = []
  }

  private func answer(_ id: ObjectIdentifier, _ body: Data?, _ status: Int = 200, type: String = "application/json; charset=utf-8") {
    guard let task = tasks.removeValue(forKey: id), let url = task.request.url else { return }
    let head = ["Content-Type": type, "Cache-Control": "no-store", "Content-Security-Policy": Page.RULES, "X-Content-Type-Options": "nosniff"]
    guard let r = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: head) else { return }
    task.didReceive(r)
    task.didReceive(body ?? Data())
    task.didFinish()
  }

  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    let id = ObjectIdentifier(task), url = task.request.url
    tasks[id] = task
    let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
    func item(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
    let json: Feed.Answer = { [weak self] in self?.answer(id, $0, $0 == nil ? 404 : 200) }
    switch url?.path {
    case "/", "": answer(id, Bundle.main.url(forResource: "view", withExtension: "html").flatMap { try? Data(contentsOf: $0) }, type: "text/html; charset=utf-8")
    case "/api/state":
      if state == nil && !isLost { held.append(id) } else { answer(id, state, isLost ? 503 : 200) }
    case "/api/app": ask(["want": "app", "key": item("key")], json)
    case "/api/subagent": ask(["want": "subagent", "id": item("id")], json)
    case "/api/icon":
      let app = item("app")
      if let known = icons[app] { return answer(id, known, type: "image/png") }
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let png = AppIcon.png(app).map { Data($0) }
        DispatchQueue.main.async {
          if let png { self?.icons[app] = png }
          self?.answer(id, png, png == nil ? 404 : 200, type: "image/png")
        }
      }
    default: answer(id, nil, 404)
    }
  }

  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
    let id = ObjectIdentifier(task)
    tasks[id] = nil
    held.removeAll { $0 == id }
  }
}
