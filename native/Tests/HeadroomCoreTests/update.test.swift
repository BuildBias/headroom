import Foundation
import Testing
@testable import HeadroomCore

fileprivate func json(_ o: Any) -> Data { try! JSONSerialization.data(withJSONObject: o) }

fileprivate func asset(_ name: String, _ host: String = "https://github.com") -> [String: Any] {
  ["name": name, "browser_download_url": "\(host)/BuildBias/headroom/releases/download/v0.4.0/\(name)"]
}

@Suite struct UpdateTests {
  @Test("versions parse digits only and compare numerically") func versions() {
    #expect(Update.version("v0.3.6") == [0, 3, 6])
    #expect(Update.version("1.2") == [1, 2, 0])
    for bad in ["", "v", "1..2", "1.2.3-beta", "1.2.x", "１.2.3", "1.2.3.4.5", "1234567890.1"] { #expect(Update.version(bad) == nil) }
    #expect(Update.newer("0.3.10", than: "0.3.9"))
    #expect(Update.newer("v1.0.0", than: "0.99.99"))
    #expect(Update.newer("0.4", than: "0.3.6"))
    #expect(!Update.newer("0.3.6", than: "0.3.6"))
    #expect(!Update.newer("0.3.6", than: "0.3.6.0"))
    #expect(!Update.newer("0.3.5", than: "0.3.6"))
    #expect(!Update.newer("junk", than: "0.3.6"))
    #expect(!Update.newer("0.3.7", than: "junk"))
  }

  @Test("a check is due once a day, and when the clock went back") func due() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(Update.due(last: nil, now: now))
    #expect(!Update.due(last: now.addingTimeInterval(-3600), now: now))
    #expect(!Update.due(last: now.addingTimeInterval(-86399), now: now))
    #expect(Update.due(last: now.addingTimeInterval(-86400), now: now))
    #expect(Update.due(last: now.addingTimeInterval(7200), now: now))
  }

  @Test("hosts: https on the listed hosts only; 127.0.0.1 over http only in local mode") func hosts() {
    let h = Update.assetHosts
    #expect(Update.allowed(URL(string: "https://github.com/x"), hosts: h))
    #expect(Update.allowed(URL(string: "https://release-assets.githubusercontent.com/x"), hosts: h))
    #expect(Update.allowed(URL(string: "https://OBJECTS.githubusercontent.com/x"), hosts: h))
    for bad in ["http://github.com/x", "https://github.com.evil.io/x", "https://evil.io/github.com", "https://github.com:8443/x",
                "https://u:p@github.com/x", "https://api.github.com/x", "ftp://github.com/x", "http://127.0.0.1:8000/x"] {
      #expect(!Update.allowed(URL(string: bad), hosts: h), "\(bad)")
    }
    #expect(!Update.allowed(nil, hosts: h))
    #expect(Update.allowed(URL(string: "http://127.0.0.1:8000/x"), hosts: h, local: true))
    #expect(!Update.allowed(URL(string: "http://localhost:8000/x"), hosts: h, local: true))
    #expect(Update.allowed(Update.latestURL, hosts: Update.apiHosts))
  }

  @Test("checksum file: first word, 64 hex, must equal the tarball's SHA-256") func checksum() {
    let data = Data("headroom".utf8)
    let sum = Update.sha256(data)
    #expect(sum.count == 64)
    #expect(Update.sumMatches(data, sumFile: Data("\(sum)  headroom-0.4.0-macos.tar.gz\n".utf8)))
    #expect(Update.sumMatches(data, sumFile: Data(sum.uppercased().utf8)))
    #expect(!Update.sumMatches(Data("headroom!".utf8), sumFile: Data(sum.utf8)))
    #expect(!Update.sumMatches(data, sumFile: Data()))
    #expect(!Update.sumMatches(data, sumFile: Data(String(sum.dropLast()).utf8)))
  }

  @Test("requirement: Apple anchor, the team, the identifier; bad teams give none") func requirement() {
    #expect(Update.requirement(team: "ABCDE12345", identifier: Update.appID)
      == "anchor apple generic and certificate leaf[subject.OU] = \"ABCDE12345\" and identifier \"com.buildbias.headroom\"")
    for bad in ["", "abcde12345", "ABCDE1234", "ABCDE123456", "ABCDE\"1234", "ABCDE 1234"] {
      #expect(Update.requirement(team: bad, identifier: Update.appID) == nil)
    }
    #expect(Update.requirement(team: "ABCDE12345", identifier: "x\" or anchor") == nil)
  }

  @Test("release: tag and its two assets on allowed hosts; drafts, pre-releases and others refused") func release() {
    let good: [String: Any] = ["tag_name": "v0.4.0", "assets": [asset("headroom-0.4.0-macos.tar.gz"), asset("headroom-0.4.0-macos.tar.gz.sha256"), asset("notes.txt")]]
    let r = Update.release(json(good))
    #expect(r?.version == "0.4.0")
    #expect(r?.tarball.lastPathComponent == "headroom-0.4.0-macos.tar.gz")
    #expect(r?.sum.lastPathComponent == "headroom-0.4.0-macos.tar.gz.sha256")
    var o = good; o["draft"] = true
    #expect(Update.release(json(o)) == nil)
    o = good; o["prerelease"] = true
    #expect(Update.release(json(o)) == nil)
    o = good; o["tag_name"] = "v0.4.0-rc1"
    #expect(Update.release(json(o)) == nil)
    o = good; o["tag_name"] = "v0.5.0"
    #expect(Update.release(json(o)) == nil)
    o = good; o["assets"] = [asset("headroom-0.4.0-macos.tar.gz", "https://evil.io"), asset("headroom-0.4.0-macos.tar.gz.sha256")]
    #expect(Update.release(json(o)) == nil)
    o = good; o["assets"] = [asset("headroom-0.4.0-macos.tar.gz", "http://127.0.0.1:8000"), asset("headroom-0.4.0-macos.tar.gz.sha256", "http://127.0.0.1:8000")]
    #expect(Update.release(json(o)) == nil)
    #expect(Update.release(json(o), local: true)?.version == "0.4.0")
    #expect(Update.release(Data("not json".utf8)) == nil)
  }

  @Test("an unsigned or ad hoc folder fails the trust check before anything else") func unsigned() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("headroom-update-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("Headroom.app/Contents"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("bin"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: dir.appendingPathComponent("hooks"), withIntermediateDirectories: true)
    try Data("#!/bin/sh\n".utf8).write(to: dir.appendingPathComponent("bin/headroom"))
    #expect(Update.check(dir.path, version: "0.4.0", team: "ABCDE12345")?.hasPrefix("app ") == true)
    #expect(Update.check(dir.path, version: "0.4.0", team: "bad") == "app no team")
    try FileManager.default.removeItem(at: dir.appendingPathComponent("hooks"))
    try FileManager.default.createSymbolicLink(atPath: dir.appendingPathComponent("hooks").path, withDestinationPath: "/tmp")
    #expect(Update.check(dir.path, version: "0.4.0", team: "ABCDE12345") == "incomplete")
  }
}
