import Foundation
import Testing
@testable import HeadroomCore

@Suite struct LimitsTests {
  func tempDir() throws -> String {
    let d = NSTemporaryDirectory() + "headroom-test-" + UUID().uuidString
    try mkdirp(d)
    return d
  }

  @Test("state folder and config lookup order") func lookup() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    #expect(Paths.stateDir(["HOME": "/Users/x"]) == "/Users/x/Library/Application Support/Headroom")
    #expect(Paths.stateDir(["HOME": "/Users/x", "HEADROOM_STATE": "/s"]) == "/s")
    #expect(Paths.stateDir(["HOME": "/Users/x", "HEADROOM_STATE": ""]) == "/Users/x/Library/Application Support/Headroom")
    let env = ["HEADROOM_STATE": dir]
    #expect(Paths.configFiles(env) == [joinPath(dir, "headroom.config.json"), joinPath(Paths.ROOT, "headroom.config.json")])
    #expect(Paths.configFile(["HEADROOM_CONFIG": "/c.json", "HEADROOM_STATE": dir]) == "/c.json")
    try writeText(joinPath(dir, "headroom.config.json"), "{}")
    #expect(Paths.configFile(env) == joinPath(dir, "headroom.config.json"))
    #expect(Store.tmpRoot(["HEADROOM_TMP_ROOT": "/t"]) == "/t")
    #expect(Store.tmpRoot(["TMPDIR": "/var/x/"]) == "/var/x/headroom")
  }

  @Test("root: the repo with headroom.mjs, else bin's parent when it has hooks, else the app's Resources") func root() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try mkdirp(dir + "/home/.headroom/bin")
    try mkdirp(dir + "/home/.headroom/hooks")
    #expect(Paths.findRoot([:], exe: dir + "/home/.headroom/bin/headroom") == dir + "/home/.headroom")
    try mkdirp(dir + "/loose/bin")
    #expect(Paths.findRoot([:], exe: dir + "/loose/bin/headroom") == dir + "/loose/bin")
    try mkdirp(dir + "/repo/native/build")
    try mkdirp(dir + "/repo/hooks")
    try writeText(dir + "/repo/headroom.mjs", "")
    #expect(Paths.findRoot([:], exe: dir + "/repo/native/build/headroom") == dir + "/repo")
    try mkdirp(dir + "/Headroom.app/Contents/Helpers")
    try mkdirp(dir + "/Headroom.app/Contents/Resources/hooks")
    #expect(Paths.findRoot([:], exe: dir + "/Headroom.app/Contents/Helpers/headroom") == dir + "/Headroom.app/Contents/Resources")
    #expect(Paths.findRoot(["HEADROOM_ROOT": "/r"], exe: dir + "/loose/bin/headroom") == "/r")
  }

  @Test("config merges per section, watch keeps non-empty strings") func merge() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let file = joinPath(dir, "headroom.config.json")
    try writeText(file, #"{"queue":{"maxHeavy":2},"hold":{"batteryPercent":40},"watch":["a","",3,"b"],"types":{"verify":{"heavy":true}}}"#)
    let l = Limits.loadLimits(file)
    #expect(l.keys == ["stop", "hold", "light", "queue", "watch", "types"])
    #expect(l.queue.maxHeavy == 2 && l.queue.maxLight == 4 && l.hold.batteryPercent == 40)
    #expect(l.watch == ["a", "b"])
    #expect(l.types.verify.heavy == true)
    #expect(Limits.mergeLimits(Limits.defaults, ["watch": "x"]).watch == [])
    try writeText(file, "{ not json")
    #expect(Limits.loadLimits(file) == Limits.defaults)
    try writeText(file, "null")
    #expect(Limits.loadLimits(file) == Limits.defaults)
  }

  @Test("defaults equal Node's") func defaults() {
    let node = #"{"stop":{"batteryPercent":20,"batteryMinutes":30,"diskFreeGB":5,"memoryFreePercent":10,"pressureLevel":4,"cpuSpeedLimit":70,"diskMinutesToFloor":10},"hold":{"batteryPercent":null},"light":{"diskFreeGB":15,"memoryFreePercent":25,"swapUsedMB":4096,"pressureLevel":2,"loadPerCore":1,"overbookedPerCore":3,"load5PerCore":4,"cpuSpeedLimit":100,"diskFallGBper10min":1},"queue":{"maxHeavy":1,"maxLight":4,"reserveFreePercent":15,"rampSeconds":90,"pollSeconds":5,"statusEverySeconds":30,"readingMaxAgeSeconds":5,"historyEverySeconds":30,"historyKeepHours":24,"sampleSeconds":2,"measuredLastRuns":50,"calmLoadPerCore":1.5,"maxSlowdown":5,"ownTmp":true,"stallSeconds":120,"overdueFactor":3,"overdueMinSeconds":300,"heavyPatienceSeconds":300,"duSeconds":4,"walkMaxEntries":200000,"walkSeconds":3,"tmpKeepHours":24,"stopGraceSeconds":10,"instantFailSeconds":5,"instantFailWindowMinutes":15},"watch":[],"types":{}}"#
    #expect(Limits.defaults.stringify() == node)
    #expect(Limits.SHADOW.stringify() == #"{"keepDays":14,"lookupSeconds":60,"variants":[{"name":"measured","estimate":"measured"},{"name":"median","estimate":"median"},{"name":"reserve0","queue":{"reserveFreePercent":0}}]}"#)
  }
}
