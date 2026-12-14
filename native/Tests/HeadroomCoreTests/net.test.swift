import Foundation
import Testing
@testable import HeadroomCore

@Suite struct NetTests {
  let IOREG = """
    +-o AGXAcceleratorG14X  <class AGXAcceleratorG14X, id 0x1000003a0, registered, matched, active, busy 0 (1 ms), retain 92>
        {
          "IOClass" = "AGXAcceleratorG14X"
          "PerformanceStatistics" = {"In use system memory (driver)"=0,"Alloc system memory"=2029010944,"Tiler Utilization %"=8,"recoveryCount"=0,"Renderer Utilization %"=19,"TiledSceneBytes"=1146880,"Device Utilization %"=23,"SplitSceneCount"=0}
        }

    """

  let NETSTAT = """
    Name       Mtu   Network       Address            Ipkts Ierrs     Ibytes    Opkts Oerrs     Obytes  Coll
    lo0        16384 <Link#1>                       3704100     0 6105459280  3704100     0 6105459280     0
    lo0        16384 127           127.0.0.1        3704100     - 6105459280  3704100     - 6105459280     -
    en0        1500  <Link#11>   aa:bb:cc:dd:ee:ff 90000000     0 120000000000 40000000     0 9000000000     0
    en0        1500  192.168.1     192.168.1.20    90000000     - 119000000000 40000000     - 8900000000     -

    """

  let NETTOP = """
    ,bytes_in,bytes_out,
    apsd.372,23073,288351,
    airportd.461,0,0,
    com.apple.WebKit.Networking.900,5000000,100000,
    com.apple.WebKit.Networking.901,1000000,0,
    node.1200,400,200,

    """

  func tempDir() -> String {
    let d = joinPath(NSTemporaryDirectory(), "headroom-net-\(UUID().uuidString)")
    try? mkdirp(d)
    return d
  }

  @Test("gpu utilisation comes from Device Utilization, then Renderer") func gpu() {
    #expect(Read.parseGpu(IOREG) == ["utilPercent": 23])
    #expect(Read.parseGpu(#""PerformanceStatistics" = {"Renderer Utilization %"=7}"#) == ["utilPercent": 7])
    #expect(Read.parseGpu("") == nil)
    #expect(Read.parseGpu(#""PerformanceStatistics" = {"TiledSceneBytes"=1}"#) == nil)
    let live = Native.gpu()
    #expect(live.isNull || live["utilPercent"].isNumber)
  }

  @Test("netstat gives the Link row bytes of the default interface, with or without an address") func netstat() {
    #expect(Read.parseNetstat(NETSTAT, "en0") == ["inBytes": 120000000000, "outBytes": 9000000000])
    #expect(Read.parseNetstat(NETSTAT, "lo0") == ["inBytes": 6105459280, "outBytes": 6105459280])
    #expect(Read.parseNetstat(NETSTAT, "en9") == nil)
    #expect(Read.parseNetstat(NETSTAT, nil) == nil)
    #expect(Read.parseNetstat("", "en0") == nil)
    let b = Native.ifBytes("lo0")
    #expect(b?["inBytes"].isNumber == true)
    #expect(Native.ifBytes("nope0") == nil)
  }

  @Test("nettop rows split name and pid at the last dot and keep names only") func nettop() {
    let rows = Read.parseNettop(NETTOP)
    #expect(rows.count == 5)
    #expect(rows[2] == ["pid": 900, "name": "com.apple.WebKit.Networking", "inBytes": 5000000, "outBytes": 100000])
    #expect(Read.parseNettop("/usr/bin/python3 secret.py --token x.77,10,20,") == [["pid": 77, "name": "python3", "inBytes": 10, "outBytes": 20]])
    #expect(Read.parseNettop("") == [])
    #expect(JSON(rows).stringify() == #"[{"pid":372,"name":"apsd","inBytes":23073,"outBytes":288351},{"pid":461,"name":"airportd","inBytes":0,"outBytes":0},{"pid":900,"name":"com.apple.WebKit.Networking","inBytes":5000000,"outBytes":100000},{"pid":901,"name":"com.apple.WebKit.Networking","inBytes":1000000,"outBytes":0},{"pid":1200,"name":"node","inBytes":400,"outBytes":200}]"#)
  }

  @Test("interface rate is the byte delta over the seconds between samples") func interfaceRate() {
    let prev: JSON = ["at": 1000, "iface": "en0", "inBytes": 1000, "outBytes": 500]
    let none: JSON = ["inBps": nil, "outBps": nil]
    #expect(Read.netRate(prev, ["at": 3000, "iface": "en0", "inBytes": 3001000, "outBytes": 200500]) == ["inBps": 1500000, "outBps": 100000])
    #expect(Read.netRate(nil, ["at": 3000, "iface": "en0", "inBytes": 1, "outBytes": 1]) == none)
    #expect(Read.netRate(prev, ["at": 3000, "iface": "en0", "inBytes": 10, "outBytes": 600]) == none)
    #expect(Read.netRate(prev, ["at": 3000, "iface": "en1", "inBytes": 2000, "outBytes": 600]) == none)
    #expect(Read.netRate(prev, ["at": 1100, "iface": "en0", "inBytes": 2000, "outBytes": 600]) == none)
    #expect(Read.netRate(prev, ["at": 302000, "iface": "en0", "inBytes": 2000, "outBytes": 600]) == none)
  }

  @Test("per-process rates group by name, skip new pids, reused pids, resets and idle ones") func perProcess() {
    let prev: JSON = ["at": 0, "procs": ["372": ["apsd", 23073, 88351] as JSON, "461": ["airportd", 0, 0], "900": ["com.apple.WebKit.Networking", 1000000, 100000], "901": ["com.apple.WebKit.Networking", 0, 0], "1200": ["zsh", 0, 0]]]
    let cur: JSON = ["at": 2000, "procs": .array(Read.parseNettop(NETTOP))]
    #expect(Read.netByProcess(prev, cur) == [
      ["name": "com.apple.WebKit.Networking", "count": 2, "inBps": 2500000, "outBps": 0],
      ["name": "apsd", "count": 1, "inBps": 0, "outBps": 100000],
    ])
    #expect(Read.netByProcess(prev, cur).stringify() == #"[{"name":"com.apple.WebKit.Networking","count":2,"inBps":2500000,"outBps":0},{"name":"apsd","count":1,"inBps":0,"outBps":100000}]"#)
    #expect(Read.netByProcess(nil, cur) == nil)
    #expect(Read.netByProcess(["at": 0, "procs": ["372": ["apsd", 99999999, 0]]], cur) == [])
    let many = JSON.object(JSONObject((0..<8).map { i in ("\(i + 1)", JSON([.string("p\(i)"), 0, 0])) }))
    let now: JSON = ["at": 1000, "procs": .array((0..<8).map { i in ["pid": .number(Double(i + 1)), "name": .string("p\(i)"), "inBytes": .number(Double((i + 1) * 10)), "outBytes": 0] })]
    #expect(Read.netByProcess(["at": 0, "procs": many], now).array.map { $0["name"] } == ["p7", "p6", "p5", "p4", "p3"])
  }

  @Test("samples persist in the state folder and the first one has no previous") func samples() throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    #expect(Read.swapSample(dir, "x.json", ["at": 1, "v": 1]) == nil)
    #expect(Read.swapSample(dir, "x.json", ["at": 2, "v": 2]) == ["at": 1, "v": 1])
    #expect(try JSON.parse(readText(joinPath(dir, "x.json"))!) == ["at": 2, "v": 2])
    #expect(Read.swapSample(nil, "x.json", ["at": 3]) == nil)
    _ = Read.procSample(dir, Read.parseNettop(NETTOP), 5)
    #expect(readText(joinPath(dir, "nettop-sample.json")) == #"{"at":5,"procs":{"372":["apsd",23073,288351],"461":["airportd",0,0],"900":["com.apple.WebKit.Networking",5000000,100000],"901":["com.apple.WebKit.Networking",1000000,0],"1200":["node",400,200]}}"#)
  }

  @Test("a real reading has gpu and network rates without errors, and byNet only when asked") func realReading() throws {
    let dir = tempDir()
    defer { try? FileManager.default.removeItem(atPath: dir) }
    let a = Read.readAll(dir: dir)
    #expect(!a.readings["processes"].has("byNet"))
    #expect(!a.errors.has("gpu"))
    if a.readings["network"].truthy { #expect([a.readings["network"]["inBps"], a.readings["network"]["outBps"]] == [nil, nil]) }
    Thread.sleep(forTimeInterval: 0.3)
    let b = Read.readAll(dir: dir, net: true)
    #expect(b.readings["gpu"].isNull || b.readings["gpu"]["utilPercent"].isNumber)
    if b.readings["processes"].truthy { #expect(b.readings["processes"].has("byNet")) }
    if b.readings["network"]["interface"].truthy { #expect(b.readings["network"]["inBps"].isNumber) }
    #expect(b.readings["agentProcs"].isArray)
  }

  @Test("a missing gpu reading does not count as unknown in the verdict") func gpuVerdict() {
    let r: JSON = ["memory": ["freePercent": 60, "pressureLevel": 1], "disk": ["freeGB": 50], "gpu": nil]
    #expect(!Verdict.judge(r, Limits.defaults)["reasons"].array.contains { $0.jsText.contains("gpu") })
  }

  @Test("the default route matches /sbin/route and root processes come from ps") func nativeMatchesTools() {
    let route = Native.defaultRoute()
    let tool = Native.run("/sbin/route", ["-n", "get", "default"])
    #expect(route.ok)
    #expect(JSON(route.iface) == Read.parseRoute(tool.out)["interface"])
    let rows = Native.allProcs(pcpu: false).rows
    #expect(rows.first { $0["pid"] == 1 }?["rssMB"].jsNum ?? 0 > 0)
    #expect(Native.merge([["pid": 5, "rssMB": 0, "name": "x"], ["pid": 6, "rssMB": 1, "name": "y"]], [5], [["pid": 5, "cpuS": 1, "pcpu": 2, "rssMB": 3, "name": "z"]])
      == [["pid": 5, "rssMB": 3, "name": "z", "cpuS": 1, "pcpu": 2], ["pid": 6, "rssMB": 1, "name": "y"]])
  }
}
