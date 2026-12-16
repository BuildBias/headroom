import Testing
import HeadroomCore

@Suite struct GaugeTests {
  let defaults = Limits.defaults

  func healthy() -> JSON {
    [
      "memory": ["totalBytes": 8589934592, "freePercent": 60, "availableMB": 4915, "pressureLevel": 1, "swapUsedMB": 100, "swapTotalMB": 1024],
      "cpu": ["cores": 8, "performanceCores": 4, "efficiencyCores": 4, "load": [2, 2, 2], "perCore": 0.25],
      "disk": ["freeBytes": 50e9, "totalBytes": 245e9, "freeGB": 50, "usedPercent": 80],
      "battery": ["present": true, "percent": 90, "state": "discharging", "source": "Battery Power", "minutesRemaining": 300],
      "thermal": ["speedLimit": nil],
      "network": ["defaultRoute": true, "interface": "en0"],
      "processes": ["topMemory": [], "topCpu": [], "heavy": [:]],
    ]
  }

  func with_(_ patch: JSON) -> JSON {
    var r = healthy()
    for (k, v) in patch.entries {
      if v.isNull { r[k] = .null; continue }
      var x = r[k].asObject.map(JSON.object) ?? .emptyObject
      for (pk, pv) in v.entries { x[pk] = pv }
      r[k] = x
    }
    return r
  }

  func judge(_ r: JSON, _ l: JSON? = nil) -> JSON { Verdict.judge(r, l ?? defaults) }

  @Test("sysctl keys and values") func sysctlKeys() {
    let s = Read.parseSysctl("hw.memsize: 8589934592\nvm.swapusage: total = 9216.00M  used = 8059.56M  free = 1156.44M  (encrypted)\nkern.memorystatus_vm_pressure_level: 2\nhw.ncpu: 8\nhw.perflevel0.physicalcpu: 4\nhw.perflevel1.physicalcpu: 4\n")
    #expect(s["hw.memsize"] == "8589934592")
    #expect(s["kern.memorystatus_vm_pressure_level"] == "2")
    #expect(s["hw.perflevel1.physicalcpu"] == "4")
    #expect(Read.parseSwap(s["vm.swapusage"].asString) == ["totalMB": 9216, "usedMB": 8059.56])
    #expect(Read.parseSysctl("") == .emptyObject)
  }

  @Test("swap") func swap() {
    #expect(Read.parseSwap("total = 9216.00M  used = 8059.56M  free = 1156.44M  (encrypted)") == ["totalMB": 9216, "usedMB": 8059.56])
    #expect(Read.parseSwap("total = 0.00M  used = 0.00M  free = 0.00M  (encrypted)") == ["totalMB": 0, "usedMB": 0])
    #expect(Read.parseSwap(nil) == nil)
    #expect(Read.parseSwap("garbage") == nil)
  }

  @Test("memory_pressure free percent") func memoryFree() {
    #expect(Read.parseMemoryFree("Pages free: 3000\nSwapouts: 12\nSystem-wide memory free percentage: 30%\n") == 30)
    #expect(Read.parseMemoryFree("nothing here") == nil)
    #expect(Read.parseCounter("Pages free: 3000\nSwapouts: 12\n", "Swapouts") == 12)
  }

  func BATT(_ source: String, _ line: String? = nil) -> String { "Now drawing from '\(source)'\n\(line.map { $0 + "\n" } ?? "")" }

  @Test("battery discharging") func batteryDischarging() {
    #expect(Read.parseBattery(BATT("Battery Power", " -InternalBattery-0 (id=22544483)\t32%; discharging; 0:53 remaining present: true"))
      == ["present": true, "percent": 32, "state": "discharging", "source": "Battery Power", "minutesRemaining": 53])
  }

  @Test("battery no estimate") func batteryNoEstimate() {
    let b = Read.parseBattery(BATT("Battery Power", " -InternalBattery-0 (id=22544483)\t87%; discharging; (no estimate) present: true"))
    #expect(b["percent"] == 87)
    #expect(b["minutesRemaining"] == nil)
    #expect(b.has("minutesRemaining"))
  }

  @Test("battery on AC power") func batteryOnAC() {
    #expect(Read.parseBattery(BATT("AC Power", " -InternalBattery-0 (id=22544483)\t32%; charging; 3:28 remaining present: true"))
      == ["present": true, "percent": 32, "state": "charging", "source": "AC Power", "minutesRemaining": 208])
    #expect(Read.parseBattery(BATT("AC Power", " -InternalBattery-0 (id=1)\t100%; charged; 0:00 remaining present: true"))["state"] == "charged")
    #expect(Read.parseBattery(BATT("AC Power", " -InternalBattery-0 (id=1)\t80%; AC attached; not charging present: true"))["state"] == "on AC")
    #expect(Read.parseBattery(BATT("AC Power", " -InternalBattery-0 (id=1)\t98%; finishing charge; 0:10 remaining present: true"))["state"] == "charging")
  }

  @Test("no battery") func noBattery() {
    #expect(Read.parseBattery(BATT("AC Power")) == ["present": false, "source": "AC Power"])
    #expect(Read.parseBattery("")["present"] == false)
  }

  @Test("thermal") func thermal() {
    #expect(Read.parseThermal("Note: No thermal warning level has been recorded\n2024 CPU Power notify\n\tCPU_Scheduler_Limit \t= 100\n\tCPU_Available_CPUs \t= 8\n\tCPU_Speed_Limit \t= 65\n") == ["speedLimit": 65])
    #expect(Read.parseThermal("\tCPU_Speed_Limit \t= 100\n") == ["speedLimit": 100])
    #expect(Read.parseThermal("Note: No thermal warning level has been recorded\nNote: No performance warning level has been recorded\nNote: No CPU power status has been recorded\n") == ["speedLimit": nil])
  }

  @Test("default route") func defaultRoute() {
    #expect(Read.parseRoute("   route to: default\ndestination: default\n       mask: default\n    gateway: 192.168.1.1\n  interface: en0\n      flags: <UP,GATEWAY,DONE,STATIC,PRCLONING,GLOBAL>\n") == ["defaultRoute": true, "interface": "en0"])
    #expect(Read.parseRoute("") == ["defaultRoute": false, "interface": nil])
  }

  let PS = """
      PID  %CPU    RSS COMM
        1   0.5  20480 /sbin/launchd
      200  95.0 409600 /Users/me/.nvm/versions/node/v24.11.1/bin/node
      201  10.0 102400 node
      300  40.0 512000 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)
      301   1.0  51200 /Applications/Chromium.app/Contents/MacOS/Chromium
      400  80.0 307200 /Users/me/.cargo/bin/cargo
      401  70.0 204800 /Users/me/.rustup/toolchains/stable/bin/rustc
      500   2.0  30720 /opt/homebrew/opt/postgresql@16/bin/postgres
      600   5.0 1048576 /opt/homebrew/bin/qemu-system-aarch64
      601   0.1  10240 /opt/homebrew/bin/limactl
      700   0,7   4096 /usr/bin/ssh

    """

  @Test("processes") func processes() {
    let p = Read.parsePs(PS)
    #expect(p["topMemory"].array.map { $0["pid"] } == [600, 300, 200, 400, 401])
    #expect(p["topCpu"].array.map { $0["pid"] } == [200, 400, 401, 300, 201])
    #expect(p["topMemory"][0] == ["pid": 600, "cpu": 5, "rssMB": 1024, "name": "qemu-system-aarch64"])
    #expect(p["topMemory"][1]["name"] == "Google Chrome Helper (Renderer)")
    #expect(p["heavy"] == ["node": 2, "cargo": 2, "postgres": 1, "chrome": 2, "vm": 2])
    #expect((p["topMemory"].array + p["topCpu"].array).allSatisfy { !$0["name"].jsText.contains("/") })
    #expect(Read.parsePs("  PID  %CPU    RSS COMM\n") == ["topMemory": [], "topCpu": [], "heavy": ["node": 0, "cargo": 0, "postgres": 0, "chrome": 0, "vm": 0]])
    #expect(Read.parsePs(PS)["topMemory"].stringify() == #"[{"pid":600,"cpu":5,"rssMB":1024,"name":"qemu-system-aarch64"},{"pid":300,"cpu":40,"rssMB":500,"name":"Google Chrome Helper (Renderer)"},{"pid":200,"cpu":95,"rssMB":400,"name":"node"},{"pid":400,"cpu":80,"rssMB":300,"name":"cargo"},{"pid":401,"cpu":70,"rssMB":200,"name":"rustc"}]"#)
  }

  @Test("verdict go") func verdictGo() {
    #expect(judge(healthy()) == ["verdict": "go", "reasons": []])
    #expect(judge(with_(["battery": ["present": false, "source": "AC Power"]]))["verdict"] == "go")
    #expect(judge(with_(["battery": ["percent": 10, "state": "charging"]]))["verdict"] == "go")
    #expect(judge(with_(["thermal": ["speedLimit": 100]]))["verdict"] == "go")
  }

  @Test("verdict light") func verdictLight() {
    let cases: [(JSON, String)] = [
      (["disk": ["freeGB": 11.7]], "disk 11.7 GB free"),
      (["memory": ["freePercent": 20]], "memory 20% free"),
      (["memory": ["swapUsedMB": 8059.56]], "swap 8060 MB used"),
      (["memory": ["pressureLevel": 2]], "memory pressure warning"),
      (["cpu": ["load": [12.1, 9, 8], "perCore": 1.51]], "load 12.1 on 8 cores"),
      (["thermal": ["speedLimit": 80]], "CPU speed limited to 80%"),
    ]
    for (patch, reason) in cases { #expect(judge(with_(patch)) == ["verdict": "light", "reasons": [.string(reason)]]) }
  }

  @Test("verdict stop") func verdictStop() {
    let cases: [(JSON, String)] = [
      (["battery": ["percent": 15]], "battery 15% and discharging"),
      (["battery": ["percent": 40, "minutesRemaining": 20]], "battery 20 min left"),
      (["disk": ["freeGB": 3.2]], "disk 3.2 GB free"),
      (["memory": ["freePercent": 8]], "memory 8% free"),
      (["memory": ["pressureLevel": 4]], "memory pressure critical"),
      (["thermal": ["speedLimit": 60]], "CPU speed limited to 60%"),
    ]
    for (patch, reason) in cases { #expect(judge(with_(patch)) == ["verdict": "stop", "reasons": [.string(reason)]]) }
    let many = judge(with_(["disk": ["freeGB": 3], "memory": ["swapUsedMB": 9000]]))
    #expect(many == ["verdict": "stop", "reasons": ["disk 3 GB free", "swap 9000 MB used"]])
  }

  @Test("verdict with unknown readings") func verdictUnknown() {
    #expect(judge(with_(["battery": nil])) == ["verdict": "go", "reasons": ["battery unknown"]])
    #expect(judge(with_(["thermal": nil, "network": nil])) == ["verdict": "go", "reasons": ["thermal unknown", "network unknown"]])
    #expect(judge(with_(["memory": nil])) == ["verdict": "light", "reasons": ["memory unknown"]])
    #expect(judge(with_(["disk": nil])) == ["verdict": "light", "reasons": ["disk unknown"]])
    #expect(judge(with_(["memory": ["freePercent": nil]])) == ["verdict": "light", "reasons": ["memory free unknown"]])
    #expect(judge(with_(["memory": nil, "disk": ["freeGB": 2]])) == ["verdict": "stop", "reasons": ["disk 2 GB free", "memory unknown"]])
    #expect(judge(with_(["battery": ["percent": nil, "minutesRemaining": nil]]))["verdict"] == "go")
    #expect(judge(with_(["cpu": ["perCore": nil]]))["verdict"] == "go")
  }

  @Test("limits override") func limitsOverride() {
    let l = Limits.mergeLimits(defaults, ["light": ["diskFreeGB": 10]])
    #expect(l["light"]["diskFreeGB"] == 10)
    #expect(l["light"]["swapUsedMB"] == 4096)
    #expect(l["stop"]["diskFreeGB"] == 5)
    #expect(judge(with_(["disk": ["freeGB": 11.7]]), l)["verdict"] == "go")
    #expect(Limits.loadLimits("/nonexistent/headroom.config.json") == defaults)
  }

  @Test("battery above the stop floor does not strain the verdict") func batteryAboveFloor() {
    #expect(judge(with_(["battery": ["percent": 32, "minutesRemaining": 160]]))["verdict"] == "go")
  }
}
