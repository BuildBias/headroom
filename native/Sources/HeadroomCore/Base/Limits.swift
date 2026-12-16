import Foundation

public enum Limits {
  public static let RECENT: JSON = ["main": 8, "sub": 5, "hours": 2]
  public static let HOLDERS: JSON = ["top": 3]
  public static let MEMORY_HISTORY: JSON = ["keepDays": 14, "gapSeconds": 120, "floorPercentile": 90, "floorFallbackPercent": 17, "settleSeconds": 20]
  public static let SHADOW: JSON = [
    "keepDays": 14,
    "lookupSeconds": 60,
    "variants": [
      ["name": "measured", "estimate": "measured"],
      ["name": "median", "estimate": "median"],
      ["name": "reserve0", "queue": ["reserveFreePercent": 0]],
    ],
  ]

  public static let defaults: JSON = [
    "stop": ["batteryPercent": 20, "batteryMinutes": 30, "diskFreeGB": 5, "memoryFreePercent": 10, "pressureLevel": 4, "cpuSpeedLimit": 70, "diskMinutesToFloor": 10],
    "hold": ["batteryPercent": nil],
    "light": [
      "diskFreeGB": 15, "memoryFreePercent": 25, "swapUsedMB": 4096, "pressureLevel": 2, "loadPerCore": 1.0, "overbookedPerCore": 3, "load5PerCore": 4,
      "cpuSpeedLimit": 100, "diskFallGBper10min": 1,
    ],
    "queue": [
      "maxHeavy": nil, "maxLight": nil, "reserveFreePercent": 0, "pollSeconds": 5, "statusEverySeconds": 30, "readingMaxAgeSeconds": 5,
      "historyEverySeconds": 30, "historyKeepHours": 24, "sampleSeconds": 2, "measuredLastRuns": 50, "calmLoadPerCore": 1.5, "maxSlowdown": 5,
      "ownTmp": true, "stallSeconds": 120, "overdueFactor": 3, "overdueMinSeconds": 300, "heavyPatienceSeconds": 300, "duSeconds": 4, "walkMaxEntries": 200000, "walkSeconds": 3,
      "tmpKeepHours": 24, "stopGraceSeconds": 10, "instantFailSeconds": 5, "instantFailWindowMinutes": 15,
    ],
    "watch": [],
    "types": [:],
  ]

  static func spread(_ a: JSON, _ b: JSON) -> JSON {
    var o = a.asObject ?? JSONObject()
    for (k, v) in b.asObject ?? JSONObject() { o[k] = v }
    return .object(o)
  }

  public static func mergeLimits(_ base: JSON, _ over: JSON = .emptyObject) -> JSON {
    let watch: JSON
    if let w = over["watch"].asArray {
      watch = .array(w.filter { ($0.asString ?? "") != "" })
    } else {
      watch = base["watch"]
    }
    return [
      "stop": spread(base["stop"], over["stop"]),
      "hold": spread(base["hold"], over["hold"]),
      "light": spread(base["light"], over["light"]),
      "queue": spread(base["queue"], over["queue"]),
      "watch": watch,
      "types": spread(base["types"], over["types"]),
    ]
  }

  public static func loadLimits(_ file: String = Paths.configFile()) -> JSON {
    guard fileExists(file) else { return defaults }
    do {
      guard let text = readText(file) else { throw JSONError(message: "EISDIR: illegal operation on a directory, read") }
      let over = try JSON.parse(text)
      if over.isNull { throw JSONError(message: "Cannot read properties of null (reading 'stop')") }
      return mergeLimits(defaults, over)
    } catch {
      stderrWrite("headroom: ignoring headroom.config.json (Headroom's config file is broken, so the defaults apply; fix the file to use it): \(error)\n")
      return defaults
    }
  }
}
