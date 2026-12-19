import Foundation
import Testing
@testable import HeadroomCore

fileprivate let OWNERS: [Double: JSON] = [
  10: ["key": "/Applications/Claude.app", "name": "Claude", "app": "/Applications/Claude.app"],
  20: ["key": "/Applications/Utilities/Terminal.app", "name": "Terminal", "app": "/Applications/Utilities/Terminal.app"],
  30: ["key": "launchd-thing", "name": "launchd-thing", "app": nil],
]
fileprivate func owner(_ pid: Double) -> JSON? { OWNERS[pid] }

fileprivate let ROWS: [JSON] = [
  ["pid": 10, "ppid": 1, "name": "Claude", "rssMB": 400, "nj": 0, "resp": 10],
  ["pid": 11, "ppid": 10, "name": "Claude Helper", "rssMB": 300, "nj": 0, "resp": 10],
  ["pid": 12, "ppid": 10, "name": "Claude Helper (GPU)", "rssMB": 100, "nj": 0, "resp": 10],
  ["pid": 13, "ppid": 12, "name": "node", "rssMB": 50, "nj": 0, "resp": 10],
  ["pid": 20, "ppid": 1, "name": "Terminal", "rssMB": 200, "nj": 0, "resp": 20],
  ["pid": 21, "ppid": 20, "name": "zsh", "rssMB": 5, "nj": 0, "resp": 20],
  ["pid": 30, "ppid": 1, "name": "launchd-thing", "rssMB": 10, "nj": 0, "resp": 30],
  ["pid": 40, "ppid": 1, "name": "gone", "rssMB": 10, "nj": 0, "resp": 99],
  ["pid": 50, "ppid": 0, "name": "kernel_task", "rssMB": 900],
]

@Suite struct AppsTests {
  @Test("apps: billed per second from two energy readings") func power() {
    let prev: JSON = ["at": 1000, "procs": ["10": ["Claude", 1e9], "11": ["Claude Helper", 5e9], "12": ["other", 0], "13": ["node /x/y.js --secret", 9e9]]]
    let rows: [JSON] = [
      ["pid": 10, "name": "Claude", "nj": 5e9], ["pid": 11, "name": "Claude Helper", "nj": 6e9], ["pid": 12, "name": "Claude Helper (GPU)", "nj": 1e9],
      ["pid": 13, "name": "node /x/y.js --secret", "nj": 1e9], ["pid": 14, "name": "new", "nj": 1e9], ["pid": 15, "name": "ps row"],
    ]
    #expect(Apps.power(prev, rows, 3000) == [10: 2, 11: 0.5])
    #expect(Apps.power(.null, rows, 3000) == [:])
    #expect(Apps.power(prev, rows, 1000) == [:])
  }

  @Test("apps: the energy sample is kept between readings") func sample() throws {
    let dir = NSTemporaryDirectory() + "headroom-apps-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: dir) }
    #expect(Apps.sample(dir, [["pid": 10, "name": "Claude", "nj": 1e9], ["pid": 50, "name": "kernel_task"]], 1000) == [:])
    #expect(Apps.sample(dir, [["pid": 10, "name": "Claude", "nj": 4e9]], 2000) == [10: 3])
    let (procs, ok) = Apps.lastWatts(dir)
    #expect(ok)
    #expect(procs == ["10": ["Claude", 4e9, 3]])
    #expect(Apps.sample(nil, [["pid": 10, "name": "Claude", "nj": 1e9]], 3000) == [:])
  }

  @Test("apps: processes group under the app responsible for them") func group() {
    let list = Apps.list(ROWS, [10: 0.5, 11: 2, 13: 0.25, 21: 3, 30: 0], owner: owner)
    #expect(list == [
      ["key": "/Applications/Utilities/Terminal.app", "name": "Terminal", "app": "/Applications/Utilities/Terminal.app", "w": 3, "mb": 205, "count": 2],
      ["key": "/Applications/Claude.app", "name": "Claude", "app": "/Applications/Claude.app", "w": 2.75, "mb": 850, "count": 4],
      ["key": "-kernel_task", "name": "kernel_task", "app": nil, "w": nil, "mb": 900, "count": 1],
    ])
    #expect(Apps.list(ROWS, [:], owner: owner).map { $0["w"] } == [nil, nil, nil])
    #expect(Apps.list(ROWS, [:], owner: owner).map { $0["name"] } == ["kernel_task", "Claude", "Terminal"])
    #expect(Apps.list(ROWS, [:], owner: owner, all: true).map { $0["name"] } == ["kernel_task", "Claude", "Terminal", "launchd-thing"])
    #expect(Apps.list(ROWS, [:], owner: owner, top: 1).count == 1)
    let quiet: [JSON] = [
      ["pid": 60, "ppid": 1, "name": "idle", "rssMB": 19, "pcpu": 0.5, "nj": 0, "resp": 30],
      ["pid": 61, "ppid": 1, "name": "rootbusy", "rssMB": 1, "pcpu": 0.1],
      ["pid": 62, "ppid": 1, "name": "rootidle", "rssMB": 19, "pcpu": 0],
      ["pid": 63, "ppid": 1, "name": "Terminal", "rssMB": 1, "nj": 0, "resp": 20],
    ]
    #expect(Apps.list(quiet, [60: 0.004, 63: 0.005], owner: owner).map { $0["name"] } == ["Terminal", "rootbusy"])
  }

  @Test("apps: the tree nests an app's processes by parent, most power first") func tree() {
    let t = Apps.tree(ROWS, [10: 0.5, 11: 0.1, 12: 2, 13: 1.5], key: "/Applications/Claude.app", owner: owner)!
    #expect(t["name"] == "Claude")
    #expect(t["app"] == "/Applications/Claude.app")
    #expect(t["procs"].stringify() == ([
      ["name": "Claude", "pid": 10, "w": 0.5, "mb": 400, "kids": [
        ["name": "Claude Helper (GPU)", "pid": 12, "w": 2, "mb": 100, "kids": [["name": "node", "pid": 13, "w": 1.5, "mb": 50, "kids": []]]],
        ["name": "Claude Helper", "pid": 11, "w": 0.1, "mb": 300, "kids": []],
      ]],
    ] as JSON).stringify())
    #expect(Apps.tree(ROWS, [:], key: "nothing", owner: owner) == nil)
    #expect(Apps.tree(ROWS, [:], key: "-kernel_task", owner: owner)!["procs"].stringify() == #"[{"name":"kernel_task","pid":50,"w":null,"mb":900,"kids":[]}]"#)
    #expect(Apps.tree(ROWS, [:], key: "/Applications/Utilities/Terminal.app", owner: owner)!["procs"][0]["kids"][0]["w"] == nil)
  }

  @Test("apps: an app's name comes from its bundle, others from the executable") func names() {
    let calc = Apps.owner("/System/Applications/Calculator.app/Contents/MacOS/Calculator")
    #expect(calc["key"] == "/System/Applications/Calculator.app")
    #expect(calc["app"] == "/System/Applications/Calculator.app")
    #expect(calc["name"].jsText.count > 0)
    #expect(Apps.owner("/usr/local/bin/node") == ["key": "node", "name": "node", "app": nil])
  }
}
