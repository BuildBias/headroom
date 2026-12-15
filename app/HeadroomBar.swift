import AppKit
import WebKit
import ServiceManagement

func findHeadroomDir() -> String {
  let fm = FileManager.default
  let env = ProcessInfo.processInfo.environment
  let home = fm.homeDirectoryForCurrentUser.path
  let has = { (dir: String) in fm.fileExists(atPath: "\(dir)/headroom.mjs") || fm.isExecutableFile(atPath: "\(dir)/bin/headroom") }
  if let dir = env["HEADROOM_DIR"], has(dir) { return dir }
  var url = Bundle.main.bundleURL.deletingLastPathComponent()
  while url.path != "/" {
    if has(url.path) { UserDefaults.standard.set(url.path, forKey: "headroomDir"); return url.path }
    url = url.deletingLastPathComponent()
  }
  for dir in pluginDirs() + ["\(home)/.headroom", "\(home)/.headroom/headroom"] where has(dir) { return dir }
  if let saved = UserDefaults.standard.string(forKey: "headroomDir"), has(saved) { return saved }
  return Bundle.main.bundleURL.deletingLastPathComponent().path
}

func findNode() -> String? {
  let fm = FileManager.default
  if let env = ProcessInfo.processInfo.environment["HEADROOM_NODE"], fm.isExecutableFile(atPath: env) { return env }
  let p = Process()
  p.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
  p.arguments = ["-lc", "command -v node"]
  let out = Pipe()
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  p.standardInput = FileHandle.nullDevice
  if (try? p.run()) != nil {
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let found = String(data: data, encoding: .utf8)?.split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
    if p.terminationStatus == 0, found.hasPrefix("/"), fm.isExecutableFile(atPath: found) { return found }
  }
  let nvm = "\(fm.homeDirectoryForCurrentUser.path)/.nvm/versions/node"
  let versions = ((try? fm.contentsOfDirectory(atPath: nvm)) ?? [])
    .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    .map { "\(nvm)/\($0)/bin/node" }
  return (["/opt/homebrew/bin/node", "/usr/local/bin/node"] + versions).first { fm.isExecutableFile(atPath: $0) }
}

func pluginDirs() -> [String] {
  let fm = FileManager.default
  let env = ProcessInfo.processInfo.environment
  let plugins = env["CLAUDE_CODE_PLUGIN_CACHE_DIR"].flatMap { $0.isEmpty ? nil : $0 } ?? "\(fm.homeDirectoryForCurrentUser.path)/.claude/plugins"
  let cache = "\(plugins)/cache/headroom/headroom"
  return ((try? fm.contentsOfDirectory(atPath: cache)) ?? [])
    .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    .map { "\(cache)/\($0)" }
    .filter { !fm.fileExists(atPath: "\($0)/.orphaned_at") }
}

func findBinary() -> String? {
  let fm = FileManager.default
  let home = fm.homeDirectoryForCurrentUser.path
  var list = [Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/headroom").path, "\(home)/.headroom/bin/headroom"]
  let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/bin"]
  list += path.map { "\($0)/headroom" }
  return list.first { !$0.isEmpty && fm.isExecutableFile(atPath: $0) }
}

if CommandLine.arguments.contains("--unregister") {
  try? SMAppService.mainApp.unregister()
  exit(0)
}

var headroomDir = findHeadroomDir()

struct Vitals { var mem: Double; var memLevel: Int; var cpu: Double; var cpuLevel: Int; var disk: Double; var diskLevel: Int }
struct Task { var symbol: String; var count: Int; var level: Int }

let typeSymbol: [String: String] = [
  "test-file": "testtube.2", "test-suite": "testtube.2", "rust-build": "hammer", "xcode": "hammer",
  "browser-sweep": "safari", "bench": "gauge.with.needle", "seed": "tray.and.arrow.down", "install": "shippingbox", "other": "terminal",
]
let symbolOrder = ["testtube.2", "hammer", "gauge.with.needle", "safari", "tray.and.arrow.down", "shippingbox", "terminal"]

final class HeadroomPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

final class HeadroomBar: NSObject, NSApplicationDelegate, NSWindowDelegate {
  var item: NSStatusItem!
  var panel: NSPanel!
  var web: WKWebView!
  var server: Process?
  var base: URL?
  var quitting = false
  var loaded = false
  var pinned = false
  var animating = false
  var hoverTimer: Timer?
  var outsideSince: Date?
  var onTop: Bool {
    get { UserDefaults.standard.object(forKey: "onTop") as? Bool ?? true }
    set { UserDefaults.standard.set(newValue, forKey: "onTop"); applyLevel() }
  }

  func applicationDidFinishLaunching(_ note: Notification) {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let b = item.button {
      b.target = self
      b.action = #selector(clicked(_:))
      b.sendAction(on: [.leftMouseUp, .rightMouseUp])
      b.imagePosition = .imageLeading
    }
    let watch = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in self?.moved() }
    watch.tolerance = 0.01
    RunLoop.main.add(watch, forMode: .common)
    render(nil, [], waitingForYou: false, queued: 0, loops: 0)
    openAtLoginOnce()
    makePanel()
    startServer()
    Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.poll() }
  }

  func applicationWillTerminate(_ note: Notification) {
    quitting = true
    server?.terminate()
  }

  func makePanel() {
    panel = HeadroomPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 620),
                    styleMask: [.borderless, .resizable, .nonactivatingPanel],
                    backing: .buffered, defer: true)
    panel.title = "Headroom"
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.minSize = NSSize(width: 260, height: 240)
    panel.animationBehavior = .none
    panel.becomesKeyOnlyIfNeeded = false
    panel.acceptsMouseMovedEvents = true
    panel.delegate = self
    let config = WKWebViewConfiguration()
    config.userContentController.addUserScript(WKUserScript(source: HeadroomBar.iconScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
    web = WKWebView(frame: panel.contentView!.bounds, configuration: config)
    web.autoresizingMask = [.width, .height]
    web.setValue(false, forKey: "drawsBackground")
    panel.contentView!.wantsLayer = true
    panel.contentView!.layer?.cornerRadius = 10
    panel.contentView!.layer?.masksToBounds = true
    panel.contentView!.layer?.borderWidth = 1
    panel.contentView!.layer?.borderColor = NSColor.separatorColor.cgColor
    panel.contentView!.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    panel.contentView!.addSubview(web)
    if let s = UserDefaults.standard.string(forKey: "panelSize") { let z = NSSizeFromString(s); if z.width > 0 { panel.setContentSize(z) } }
    applyLevel()
  }

  func windowDidResize(_ note: Notification) {
    if animating { return }
    UserDefaults.standard.set(NSStringFromSize(panel.contentView!.frame.size), forKey: "panelSize")
  }

  func windowWillClose(_ note: Notification) { pinned = false }

  func place() {
    guard let b = item.button, let w = b.window, let screen = w.screen ?? NSScreen.main else { panel.center(); return }
    let r = w.convertToScreen(b.convert(b.bounds, to: nil))
    let size = panel.frame.size
    var x = r.minX
    x = min(max(x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - size.width - 8)
    panel.setFrameOrigin(NSPoint(x: x, y: screen.visibleFrame.maxY - size.height - 2))
  }

  func applyLevel() {
    guard let p = panel else { return }
    p.isFloatingPanel = onTop
    p.level = onTop ? .floating : .normal
  }

  var fullFrame: NSRect?
  func reveal(_ show: Bool, duration: Double, done: @escaping () -> Void) {
    guard let layer = panel.contentView?.layer else { done(); return }
    let b = layer.bounds
    let mask = CALayer()
    mask.backgroundColor = NSColor.black.cgColor
    mask.anchorPoint = CGPoint(x: 0.5, y: 1)
    mask.position = CGPoint(x: b.midX, y: b.maxY)
    let open = CGRect(x: 0, y: 0, width: b.width, height: b.height), shut = CGRect(x: 0, y: 0, width: b.width, height: 0)
    mask.bounds = show ? open : shut
    layer.mask = mask
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in
      layer.mask = nil
      done()
    }
    let a = CABasicAnimation(keyPath: "bounds")
    a.fromValue = NSValue(rect: show ? shut : open)
    a.toValue = NSValue(rect: show ? open : shut)
    a.duration = duration
    a.timingFunction = show ? CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0) : CAMediaTimingFunction(controlPoints: 0.7, 0.0, 0.84, 0.0)
    a.fillMode = .forwards
    a.isRemovedOnCompletion = false
    mask.add(a, forKey: "reveal")
    CATransaction.commit()
  }
  func hide() {
    guard panel.isVisible, !closing else { return }
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.orderOut(nil); return }
    closing = true
    reveal(false, duration: 0.22) { [weak self] in
      guard let self else { return }
      if self.closing { self.panel.orderOut(nil) }
      self.closing = false
    }
  }
  var closing = false
  func open() {
    if closing { closing = false }
    if !loaded, let u = base { web.load(URLRequest(url: u)); loaded = true }
    let opening = !panel.isVisible
    if opening { place(); web.evaluateJavaScript("window.scrollTo(0,0)", completionHandler: nil) }
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    if opening && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { reveal(true, duration: 0.34) {} }
    panel.makeKey()
    panel.makeFirstResponder(web)
  }

  var overSince: Date?
  func moved() {
    guard !pinned, !panel.isVisible else { return }
    if !mouseOverItem() { overSince = nil; return }
    if overSince != nil { return }
    overSince = Date()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
      guard let self, self.overSince != nil, !self.pinned, self.mouseOverItem() else { self?.overSince = nil; return }
      self.overSince = nil
      self.outsideSince = nil
      self.open()
      self.watchHover()
    }
  }

  func mouseOverItem() -> Bool {
    guard let b = item.button, let w = b.window else { return false }
    return w.convertToScreen(b.convert(b.bounds, to: nil)).insetBy(dx: -2, dy: -4).contains(NSEvent.mouseLocation)
  }

  func watchHover() {
    hoverTimer?.invalidate()
    hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] t in
      guard let self else { t.invalidate(); return }
      if self.pinned || !self.panel.isVisible { t.invalidate(); return }
      let p = NSEvent.mouseLocation
      if self.mouseOverItem() || self.panel.frame.insetBy(dx: -6, dy: -6).contains(p) { self.outsideSince = nil; return }
      if self.outsideSince == nil { self.outsideSince = Date(); return }
      if Date().timeIntervalSince(self.outsideSince!) > 0.15 { self.hide(); self.outsideSince = nil; t.invalidate() }
    }
  }

  @objc func clicked(_ sender: NSStatusBarButton) {
    if NSApp.currentEvent?.type == .rightMouseUp { showMenu(); return }
    if pinned { pinned = false; hide(); return }
    pinned = true
    hoverTimer?.invalidate()
    open()
  }

  func showMenu() {
    let m = NSMenu()
    let top = NSMenuItem(title: "Keep on Top", action: #selector(toggleTop), keyEquivalent: "")
    top.state = onTop ? .on : .off
    top.target = self
    m.addItem(top)
    let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    login.target = self
    m.addItem(login)
    let hold = NSMenuItem(title: "Hold Heavy Work on Battery", action: nil, keyEquivalent: "")
    let sub = NSMenu()
    let current = HeadroomBar.holdPercent()
    for v in [0, 5, 10, 20, 30, 40, 50] {
      let it = NSMenuItem(title: v == 0 ? "Off" : "Below \(v)%", action: #selector(setHold(_:)), keyEquivalent: "")
      it.tag = v
      it.target = self
      it.state = (current ?? 0) == v ? .on : .off
      sub.addItem(it)
    }
    hold.submenu = sub
    m.addItem(hold)
    let margin = NSMenuItem(title: "Memory Margin", action: nil, keyEquivalent: "")
    let msub = NSMenu()
    let mcur = HeadroomBar.marginPercent()
    for v in [0, 10, 15, 25] {
      let it = NSMenuItem(title: "\(v)%", action: #selector(setMargin(_:)), keyEquivalent: "")
      it.tag = v
      it.target = self
      it.state = mcur == v ? .on : .off
      msub.addItem(it)
    }
    margin.submenu = msub
    m.addItem(margin)
    let browser = NSMenuItem(title: "Open in Browser", action: #selector(openBrowser), keyEquivalent: "")
    browser.target = self
    browser.isEnabled = base != nil
    m.addItem(browser)
    m.addItem(.separator())
    let remove = NSMenuItem(title: "Uninstall Headroom…", action: #selector(uninstall), keyEquivalent: "")
    remove.target = self
    remove.isEnabled = progress == nil
    m.addItem(remove)
    m.addItem(NSMenuItem(title: "Quit Headroom", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    item.menu = m
    item.button?.performClick(nil)
    item.menu = nil
  }

  @objc func toggleTop() { onTop.toggle() }
  static var configURL: URL {
    let env = ProcessInfo.processInfo.environment
    if let c = env["HEADROOM_CONFIG"], !c.isEmpty { return URL(fileURLWithPath: c) }
    let state = env["HEADROOM_STATE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Headroom")
    let inState = state.appendingPathComponent("headroom.config.json")
    let beside = URL(fileURLWithPath: "\(headroomDir)/headroom.config.json")
    let fm = FileManager.default
    return !fm.fileExists(atPath: inState.path) && fm.fileExists(atPath: beside.path) ? beside : inState
  }
  static let stopFloor = 20
  static let marginDefault = 15
  static func marginPercent() -> Int {
    guard let d = try? Data(contentsOf: configURL), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let q = j["queue"] as? [String: Any], let v = q["reserveFreePercent"] as? Int else { return marginDefault }
    return v
  }
  @objc func setMargin(_ sender: NSMenuItem) {
    let url = HeadroomBar.configURL
    var j: [String: Any] = [:]
    if let d = try? Data(contentsOf: url) {
      guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { NSSound.beep(); return }
      j = o
    }
    var q = j["queue"] as? [String: Any] ?? [:]
    if sender.tag == HeadroomBar.marginDefault { q.removeValue(forKey: "reserveFreePercent") } else { q["reserveFreePercent"] = sender.tag }
    if q.isEmpty { j.removeValue(forKey: "queue") } else { j["queue"] = q }
    guard let out = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let tmp = url.appendingPathExtension("tmp")
    do { try out.write(to: tmp); _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } catch {
      do { try FileManager.default.moveItem(at: tmp, to: url) } catch { NSSound.beep() }
    }
  }
  static func holdPercent() -> Int? {
    guard let d = try? Data(contentsOf: configURL), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
          let h = j["hold"] as? [String: Any], let v = h["batteryPercent"] as? Int else { return nil }
    return v
  }
  @objc func setHold(_ sender: NSMenuItem) {
    let url = HeadroomBar.configURL
    var j: [String: Any] = [:]
    if let d = try? Data(contentsOf: url) {
      guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { NSSound.beep(); return }
      j = o
    }
    var h = j["hold"] as? [String: Any] ?? [:]
    h["batteryPercent"] = sender.tag == 0 ? NSNull() : sender.tag
    j["hold"] = h
    var st = j["stop"] as? [String: Any] ?? [:]
    if sender.tag > 0 && sender.tag < HeadroomBar.stopFloor { st["batteryPercent"] = sender.tag } else { st.removeValue(forKey: "batteryPercent") }
    if st.isEmpty { j.removeValue(forKey: "stop") } else { j["stop"] = st }
    guard let out = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .sortedKeys]) else { return }
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let tmp = url.appendingPathExtension("tmp")
    do { try out.write(to: tmp); _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } catch {
      do { try FileManager.default.moveItem(at: tmp, to: url) } catch { NSSound.beep() }
    }
  }
  @objc func toggleLogin() {
    do {
      if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
    } catch { NSSound.beep() }
  }
  func openAtLoginOnce() {
    let key = "openAtLoginSet"
    guard !UserDefaults.standard.bool(forKey: key) else { return }
    if SMAppService.mainApp.status != .enabled { guard (try? SMAppService.mainApp.register()) != nil else { return } }
    UserDefaults.standard.set(true, forKey: key)
  }
  @objc func openBrowser() { if let u = base { NSWorkspace.shared.open(u) } }

  var progress: NSPanel?

  @objc func uninstall() {
    let a = NSAlert()
    a.messageText = "Uninstall Headroom?"
    a.informativeText = "Hooks, plugin, app and the headroom command."
    let box = NSButton(checkboxWithTitle: "Also delete history", target: nil, action: nil)
    a.accessoryView = box
    a.addButton(withTitle: "Uninstall")
    a.addButton(withTitle: "Cancel")
    NSApp.activate(ignoringOtherApps: true)
    guard a.runModal() == .alertFirstButtonReturn else { return }
    runUninstall(purge: box.state == .on)
  }

  func showProgress() -> NSTextField {
    let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 64), styleMask: [.titled], backing: .buffered, defer: false)
    p.title = "Uninstalling Headroom"
    p.isReleasedWhenClosed = false
    p.level = .floating
    let spin = NSProgressIndicator(frame: NSRect(x: 16, y: 22, width: 20, height: 20))
    spin.style = .spinning
    spin.controlSize = .small
    spin.startAnimation(nil)
    let label = NSTextField(labelWithString: "…")
    label.frame = NSRect(x: 44, y: 22, width: 300, height: 20)
    label.lineBreakMode = .byTruncatingMiddle
    label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    p.contentView?.addSubview(spin)
    p.contentView?.addSubview(label)
    p.center()
    p.orderFrontRegardless()
    progress = p
    return label
  }

  func runUninstall(purge: Bool) {
    let fm = FileManager.default
    let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/headroom").path
    guard let bin = fm.isExecutableFile(atPath: bundled) ? bundled : findBinary() else { NSSound.beep(); return }
    quitting = true
    server?.terminate()
    pinned = false
    panel.orderOut(nil)
    web.loadHTMLString("", baseURL: nil)
    loaded = false
    let label = showProgress()
    let home = fm.homeDirectoryForCurrentUser.path
    let p = Process()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = ["uninstall", "--all", "--yes"] + (purge ? ["--purge"] : [])
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin") + ":\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin"
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    let out = Pipe()
    p.standardOutput = out
    p.standardError = out
    var lines: [String] = []
    out.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData
      guard !d.isEmpty, let text = String(data: d, encoding: .utf8) else { return }
      DispatchQueue.main.async {
        lines += text.split(separator: "\n").map(String.init)
        if let last = lines.last { label.stringValue = last }
      }
    }
    p.terminationHandler = { [weak self] done in
      let status = done.terminationStatus
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
        out.fileHandleForReading.readabilityHandler = nil
        let rest = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        lines += rest.split(separator: "\n").map(String.init)
        self?.finishUninstall(status, lines)
      }
    }
    do { try p.run() } catch {
      finishUninstall(-1, ["failed: \(bin): \(error.localizedDescription)"])
    }
  }

  func finishUninstall(_ status: Int32, _ lines: [String]) {
    progress?.close()
    progress = nil
    if status != 0 {
      let a = NSAlert()
      a.messageText = "Uninstall stopped"
      a.informativeText = (lines.filter { $0.hasPrefix("failed") }.suffix(5) + (lines.contains { $0.hasPrefix("failed") } ? [] : lines.suffix(3))).joined(separator: "\n")
      NSApp.activate(ignoringOtherApps: true)
      a.runModal()
      quitting = false
      startServer()
      return
    }
    try? SMAppService.mainApp.unregister()
    let id = Bundle.main.bundleIdentifier ?? "com.buildbias.headroom"
    UserDefaults.standard.removePersistentDomain(forName: id)
    let fm = FileManager.default
    let library = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    for sub in ["Preferences", "Caches", "HTTPStorages", "WebKit", "Saved Application State"] {
      let dir = library.appendingPathComponent(sub)
      for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name == id || name.hasPrefix(id + ".") {
        try? fm.removeItem(at: dir.appendingPathComponent(name))
      }
    }
    if let brew = lines.first(where: { $0.contains("brew uninstall --cask headroom") }) {
      let a = NSAlert()
      a.messageText = "Homebrew"
      a.informativeText = brew
      NSApp.activate(ignoringOtherApps: true)
      a.runModal()
    } else {
      try? fm.trashItem(at: Bundle.main.bundleURL, resultingItemURL: nil)
    }
    exit(0)
  }

  func startServer() {
    headroomDir = findHeadroomDir()
    let p = Process()
    if let bin = findBinary() { p.executableURL = URL(fileURLWithPath: bin); p.arguments = ["view", "--port", "0"] }
    else if let node = findNode() { p.executableURL = URL(fileURLWithPath: node); p.arguments = ["\(headroomDir)/headroom.mjs", "view", "--port", "0"] }
    else { p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["node", "\(headroomDir)/headroom.mjs", "view", "--port", "0"] }
    p.currentDirectoryURL = URL(fileURLWithPath: headroomDir)
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    out.fileHandleForReading.readabilityHandler = { [weak self] h in
      let data = h.availableData
      guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
      for line in text.split(separator: "\n") where line.hasPrefix("http") {
        DispatchQueue.main.async {
          guard let self, let u = URL(string: String(line)) else { return }
          self.base = u
          self.web.load(URLRequest(url: u))
          self.loaded = true
          self.poll()
        }
      }
    }
    p.terminationHandler = { [weak self] _ in
      DispatchQueue.main.async {
        guard let self, !self.quitting else { return }
        self.base = nil
        self.render(nil, [], waitingForYou: false, queued: 0, loops: 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.startServer() }
      }
    }
    do { try p.run(); server = p } catch {
      DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.startServer() }
    }
  }

  func poll() {
    guard let b = base, let u = URL(string: "api/state", relativeTo: b) else { return }
    var req = URLRequest(url: u)
    req.cachePolicy = .reloadIgnoringLocalCacheData
    req.timeoutInterval = 10
    URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
      guard let data, let s = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
      let parsed = HeadroomBar.parse(s)
      DispatchQueue.main.async { self?.render(parsed.vitals, parsed.tasks, waitingForYou: parsed.waiting, queued: parsed.queued, loops: parsed.loops) }
    }.resume()
  }

  static func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

  static func parse(_ s: [String: Any]) -> (vitals: Vitals?, tasks: [Task], waiting: Bool, queued: Int, loops: Int) {
    let r = s["readings"] as? [String: Any] ?? [:]
    let limits = s["limits"] as? [String: Any] ?? [:]
    let L = limits["light"] as? [String: Any] ?? [:], S = limits["stop"] as? [String: Any] ?? [:]
    let m = r["memory"] as? [String: Any] ?? [:], c = r["cpu"] as? [String: Any] ?? [:], d = r["disk"] as? [String: Any] ?? [:]
    var vitals: Vitals?
    if let free = num(m["freePercent"]), let per = num(c["perCore"]), let dfree = num(d["freeGB"]), let dtotal = num(d["totalBytes"]) {
      let pressure = num(m["pressureLevel"]) ?? 0
      let memLevel = free < (num(S["memoryFreePercent"]) ?? 10) || pressure >= 4 ? 2 : free < (num(L["memoryFreePercent"]) ?? 25) || pressure >= 2 ? 1 : 0
      let cpuLevel = per > (num(L["overbookedPerCore"]) ?? 3) ? 2 : per > (num(L["loadPerCore"]) ?? 1) ? 1 : 0
      let diskLevel = dfree < (num(S["diskFreeGB"]) ?? 5) ? 2 : dfree < (num(L["diskFreeGB"]) ?? 15) ? 1 : 0
      vitals = Vitals(mem: 1 - free / 100, memLevel: memLevel, cpu: min(1, per / 2), cpuLevel: cpuLevel, disk: 1 - dfree * 1e9 / dtotal, diskLevel: diskLevel)
    }
    var counts: [String: Int] = [:], levels: [String: Int] = [:]
    let headroom = s["headroom"] as? [String: Any] ?? [:]
    for j in headroom["running"] as? [[String: Any]] ?? [] {
      let sym = typeSymbol[j["type"] as? String ?? "other"] ?? "terminal"
      counts[sym, default: 0] += 1
      let overdue = (j["overdue"] as? Bool ?? false) && !(j["usualIsGuess"] as? Bool ?? true)
      if overdue { levels[sym] = 1 }
    }
    let queued = (headroom["waiting"] as? [Any])?.count ?? 0
    var waiting = false, loops = 0, plain = 0
    for a in s["agents"] as? [[String: Any]] ?? [] {
      if a["waiting"] as? String != nil { waiting = true }
      loops += ((a["loops"] as? [String: Any])?["count"] as? Int) ?? 0
      var cmds = a["commands"] as? [[String: Any]] ?? []
      for sub in a["subagents"] as? [[String: Any]] ?? [] { cmds += sub["commands"] as? [[String: Any]] ?? [] }
      for cmd in cmds where cmd["headroom"] == nil || cmd["headroom"] is NSNull {
        if cmd["loop"] as? Bool == true { continue }
        plain += 1
      }
    }
    if plain > 0 { counts["terminal", default: 0] += plain }
    let tasks = symbolOrder.compactMap { sym in counts[sym].map { Task(symbol: sym, count: $0, level: levels[sym] ?? 0) } }
    return (vitals, tasks, waiting, queued, loops)
  }

  static let iconNames = ["terminal", "testtube.2", "hammer", "gauge.with.needle", "safari", "tray.and.arrow.down", "shippingbox",
                          "hourglass", "arrow.triangle.2.circlepath", "hand.raised.fill", "memorychip", "clock.arrow.circlepath", "clock", "square.stack.3d.up", "arrow.up.arrow.down"]

  static func iconScript() -> String {
    var parts: [String] = []
    for name in iconNames {
      let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [.black]))
      guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg),
            let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:]) else { continue }
      parts.append("\"\(name)\":\"data:image/png;base64,\(png.base64EncodedString())\"")
    }
    return "window.headroomIcons={" + parts.joined(separator: ",") + "};"
  }

  static func colour(_ level: Int) -> NSColor { level >= 2 ? .systemRed : level == 1 ? .systemOrange : .labelColor }

  func barsImage(_ v: Vitals?) -> NSImage {
    let img = NSImage(size: NSSize(width: 15, height: 16), flipped: false) { _ in
      let values: [(Double, Int)] = v.map { [($0.mem, $0.memLevel), ($0.cpu, $0.cpuLevel), ($0.disk, $0.diskLevel)] } ?? [(0, 0), (0, 0), (0, 0)]
      for (i, (frac, level)) in values.enumerated() {
        let x = CGFloat(i) * 5 + 1
        NSColor.labelColor.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 2, width: 3, height: 12), xRadius: 1, yRadius: 1).fill()
        (level > 0 ? HeadroomBar.colour(level) : NSColor.labelColor.withAlphaComponent(0.85)).setFill()
        let h = max(1.5, CGFloat(min(1, max(0, frac))) * 12)
        NSBezierPath(roundedRect: NSRect(x: x, y: 2, width: 3, height: h), xRadius: 1, yRadius: 1).fill()
      }
      return true
    }
    img.isTemplate = false
    return img
  }

  func symbol(_ name: String, _ color: NSColor) -> NSAttributedString {
    let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: name)?.withSymbolConfiguration(cfg) else { return NSAttributedString(string: "") }
    let a = NSTextAttachment()
    a.image = img
    a.bounds = NSRect(x: 0, y: -2, width: img.size.width, height: img.size.height)
    return NSAttributedString(attachment: a)
  }

  func render(_ v: Vitals?, _ tasks: [Task], waitingForYou: Bool, queued: Int, loops: Int) {
    guard let b = item.button else { return }
    b.image = barsImage(v)
    let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    let s = NSMutableAttributedString()
    func text(_ t: String, _ c: NSColor = .labelColor) { s.append(NSAttributedString(string: t, attributes: [.font: font, .foregroundColor: c])) }
    func group(_ sym: String, _ n: Int, _ c: NSColor) { text("  "); s.append(symbol(sym, c)); text(n > 1 ? "\(n)" : "", c) }
    if v == nil { text(" —", .secondaryLabelColor) }
    if waitingForYou { group("hand.raised.fill", 1, .systemRed) }
    for t in tasks.prefix(5) { group(t.symbol, t.count, HeadroomBar.colour(t.level)) }
    if tasks.count > 5 { text("  +\(tasks.dropFirst(5).reduce(0) { $0 + $1.count })", .secondaryLabelColor) }
    if queued > 0 { group("hourglass", queued, .systemOrange) }
    if loops > 0 { group("arrow.triangle.2.circlepath", loops, .systemOrange) }
    b.attributedTitle = s
    b.toolTip = nil
  }
}

let app = NSApplication.shared
let delegate = HeadroomBar()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
