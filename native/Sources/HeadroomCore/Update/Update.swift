import CryptoKit
import Foundation
import Security

enum Update {
  static let repo = "BuildBias/headroom"
  static let latestURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
  static let apiHosts: Set<String> = ["api.github.com"]
  static let assetHosts: Set<String> = ["github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com"]
  static let appID = "com.buildbias.headroom"
  static let cliID = "com.buildbias.headroom.cli"
  static let day: TimeInterval = 86400

  struct Release: Equatable {
    var version: String
    var tarball: URL
    var sum: URL
  }

  static func version(_ s: String) -> [Int]? {
    let t = s.hasPrefix("v") ? String(s.dropFirst()) : s
    let parts = t.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...4).contains(parts.count) else { return nil }
    var out: [Int] = []
    for p in parts {
      guard !p.isEmpty, p.count <= 9, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
      out.append(n)
    }
    while out.count < 3 { out.append(0) }
    return out
  }

  static func newer(_ a: String, than b: String) -> Bool {
    guard let x = version(a), let y = version(b) else { return false }
    for i in 0..<max(x.count, y.count) {
      let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
      if p != q { return p > q }
    }
    return false
  }

  static func due(last: Date?, now: Date) -> Bool {
    guard let last else { return true }
    return now.timeIntervalSince(last) >= day || now < last
  }

  static func allowed(_ url: URL?, hosts: Set<String>, local: Bool = false) -> Bool {
    guard let url, let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), url.user == nil, url.password == nil else { return false }
    if local && scheme == "http" && host == "127.0.0.1" { return true }
    return scheme == "https" && url.port == nil && hosts.contains(host)
  }

  static func sha256(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  static func sumMatches(_ data: Data, sumFile: Data) -> Bool {
    guard let text = String(data: sumFile, encoding: .utf8),
          let want = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).first.map({ $0.lowercased() }),
          want.count == 64, want.allSatisfy({ $0.isHexDigit }) else { return false }
    return sha256(data) == want
  }

  static func validTeam(_ t: String) -> Bool { t.count == 10 && t.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) } }

  static func requirement(team: String, identifier: String) -> String? {
    guard validTeam(team), identifier.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }) else { return nil }
    return "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(identifier)\""
  }

  static func release(_ json: Data, local: Bool = false) -> Release? {
    guard let o = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any],
          let tag = o["tag_name"] as? String, version(tag) != nil,
          o["draft"] as? Bool != true, o["prerelease"] as? Bool != true else { return nil }
    let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
    let name = "headroom-\(v)-macos.tar.gz"
    var urls: [String: URL] = [:]
    for a in o["assets"] as? [[String: Any]] ?? [] {
      guard let n = a["name"] as? String, let s = a["browser_download_url"] as? String, let u = URL(string: s),
            allowed(u, hosts: assetHosts, local: local) else { continue }
      urls[n] = u
    }
    guard let tar = urls[name], let sum = urls[name + ".sha256"] else { return nil }
    return Release(version: v, tarball: tar, sum: sum)
  }

  static func staticCode(_ path: String) -> SecStaticCode? {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess else { return nil }
    return code
  }

  static func team(_ code: SecStaticCode) -> String? {
    var info: CFDictionary?
    guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let d = info as? [String: Any], let t = d[kSecCodeInfoTeamIdentifier as String] as? String, validTeam(t) else { return nil }
    return t
  }

  static func runningTeam() -> String? {
    var me: SecCode?
    var st: SecStaticCode?
    guard SecCodeCopySelf([], &me) == errSecSuccess, let me, SecCodeCopyStaticCode(me, [], &st) == errSecSuccess, let st else { return nil }
    return team(st)
  }

  static func team(atPath path: String) -> String? { staticCode(path).flatMap(team) }

  static func verify(_ path: String, team: String, identifier: String) -> String? {
    guard let text = requirement(team: team, identifier: identifier) else { return "no team" }
    var req: SecRequirement?
    guard SecRequirementCreateWithString(text as CFString, [], &req) == errSecSuccess, let req else { return "requirement" }
    guard let code = staticCode(path) else { return "unsigned" }
    let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
    let status = SecStaticCodeCheckValidity(code, flags, req)
    return status == errSecSuccess ? nil : "signature \(status)"
  }

  static func assess(_ path: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
    p.arguments = ["--assess", "--type", "execute", path]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
  }

  static func plain(_ path: String, dir: Bool) -> Bool {
    guard let a = try? FileManager.default.attributesOfItem(atPath: path), let t = a[.type] as? FileAttributeType else { return false }
    return t == (dir ? .typeDirectory : .typeRegular)
  }

  static func appVersion(_ app: String) -> String? {
    guard let d = FileManager.default.contents(atPath: app + "/Contents/Info.plist"),
          let p = (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any] else { return nil }
    return p["CFBundleShortVersionString"] as? String
  }

  static func unpack(_ tarball: URL, into dir: URL) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    p.arguments = ["-xzf", tarball.path, "-C", dir.path]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
  }

  static func check(_ src: String, version: String, team: String) -> String? {
    let app = src + "/Headroom.app", cli = src + "/bin/headroom"
    guard plain(app, dir: true), plain(cli, dir: false), plain(src + "/hooks", dir: true) else { return "incomplete" }
    if let e = verify(app, team: team, identifier: appID) { return "app \(e)" }
    if let e = verify(cli, team: team, identifier: cliID) { return "command \(e)" }
    guard assess(app) else { return "not notarized" }
    guard appVersion(app) == version else { return "wrong version" }
    return nil
  }

  final class Guard: NSObject, URLSessionTaskDelegate {
    let hosts: Set<String>
    let local: Bool
    init(_ hosts: Set<String>, local: Bool) { self.hosts = hosts; self.local = local }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
      completionHandler(Update.allowed(request.url, hosts: hosts, local: local) ? request : nil)
    }
  }

  static func session(_ agent: String) -> URLSession {
    let c = URLSessionConfiguration.ephemeral
    c.httpCookieStorage = nil
    c.httpShouldSetCookies = false
    c.httpCookieAcceptPolicy = .never
    c.urlCache = nil
    c.urlCredentialStorage = nil
    c.requestCachePolicy = .reloadIgnoringLocalCacheData
    c.timeoutIntervalForRequest = 30
    c.timeoutIntervalForResource = 600
    c.httpAdditionalHeaders = ["User-Agent": agent]
    return URLSession(configuration: c)
  }

  static func get(_ url: URL, _ s: URLSession, hosts: Set<String>, local: Bool, accept: String? = nil) async throws -> Data {
    guard allowed(url, hosts: hosts, local: local) else { throw Failure("host") }
    var req = URLRequest(url: url)
    if let accept { req.setValue(accept, forHTTPHeaderField: "Accept") }
    let (data, resp) = try await s.data(for: req, delegate: Guard(hosts, local: local))
    guard let h = resp as? HTTPURLResponse, allowed(h.url, hosts: hosts, local: local) else { throw Failure("host") }
    guard h.statusCode == 200 else { throw Failure("HTTP \(h.statusCode)") }
    return data
  }

  struct Failure: Error { let reason: String; init(_ r: String) { reason = r } }

  static func latest(_ s: URLSession, feed: URL?) async throws -> Release {
    let data = try await get(feed ?? latestURL, s, hosts: apiHosts, local: feed != nil, accept: "application/vnd.github+json")
    guard let r = release(data, local: feed != nil) else { throw Failure("no release") }
    return r
  }

  static func prepare(_ r: Release, _ s: URLSession, team: String?, work: URL, local: Bool) async throws -> URL {
    let fm = FileManager.default
    try? fm.removeItem(at: work)
    try fm.createDirectory(at: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let tar = try await get(r.tarball, s, hosts: assetHosts, local: local)
    let sum = try await get(r.sum, s, hosts: assetHosts, local: local)
    guard sumMatches(tar, sumFile: sum) else { throw Failure("checksum") }
    let file = work.appendingPathComponent("release.tar.gz")
    try tar.write(to: file)
    let out = work.appendingPathComponent("x")
    try fm.createDirectory(at: out, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    guard unpack(file, into: out) else { throw Failure("unpack") }
    let src = out.appendingPathComponent("headroom-\(r.version)")
    guard (try? fm.contentsOfDirectory(atPath: out.path)) == ["headroom-\(r.version)"] else { throw Failure("incomplete") }
    guard let team else { throw Failure("not signed") }
    if let e = check(src.path, version: r.version, team: team) { throw Failure(e) }
    let hooks = src.appendingPathComponent("hooks")
    try fm.removeItem(at: hooks)
    try fm.copyItem(at: src.appendingPathComponent("Headroom.app/Contents/Resources/hooks"), to: hooks)
    return src
  }
}
