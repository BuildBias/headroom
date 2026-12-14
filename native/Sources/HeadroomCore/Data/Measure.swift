import Foundation

public enum Measure {
  public static let VM = "/System/Volumes/VM"

  static func elapsedMs(_ t0: Double) -> Double { (Date().timeIntervalSince1970 * 1000) - t0 }
  static func clock() -> Double { Date().timeIntervalSince1970 * 1000 }

  struct Entry {
    var name: String
    var type: UInt8
  }

  static func entries(_ dir: String) -> [Entry]? {
    guard let d = opendir(dir) else { return nil }
    defer { closedir(d) }
    var out: [Entry] = []
    while let e = readdir(d) {
      let name = withUnsafePointer(to: e.pointee.d_name) { p in
        p.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) }
      }
      if name == "." || name == ".." { continue }
      var type = e.pointee.d_type
      if type == UInt8(DT_UNKNOWN) {
        var st = stat()
        if lstat(joinPath(dir, name), &st) == 0 {
          switch st.st_mode & S_IFMT {
          case S_IFDIR: type = UInt8(DT_DIR)
          case S_IFREG: type = UInt8(DT_REG)
          case S_IFLNK: type = UInt8(DT_LNK)
          default: break
          }
        }
      }
      out.append(Entry(name: name, type: type))
    }
    return out.sorted { $0.name.utf8.lexicographicallyPrecedes($1.name.utf8) }
  }

  public static func swapMB(_ dir: String? = nil, env: [String: String] = Env.current) -> JSON {
    let dir = dir ?? Env.get("HEADROOM_VM_DIR", env) ?? VM
    guard let list = entries(dir) else { return .null }
    var bytes: Double = 0
    for e in list where e.type == UInt8(DT_REG) {
      var st = stat()
      guard stat(joinPath(dir, e.name), &st) == 0 else { return .null }
      bytes += Double(st.st_size)
    }
    return .number(jsRound(bytes / 1e6))
  }

  public static func walk(_ dir: String, maxEntries: Double = 200000, maxMs: Double = 3000) -> JSON {
    let t0 = clock()
    var bytes: Double = 0, files = 0, entries = 0, atLeast = false
    var todo = [dir]
    outer: while let d = todo.popLast() {
      guard let list = self.entries(d) else { continue }
      for e in list {
        entries += 1
        if Double(entries) > maxEntries || (entries % 500 == 0 && elapsedMs(t0) > maxMs) {
          atLeast = true
          break outer
        }
        let p = joinPath(d, e.name)
        if e.type == UInt8(DT_DIR) {
          todo.append(p)
        } else {
          files += 1
          var st = stat()
          if lstat(p, &st) == 0 { bytes += Double(st.st_size) }
        }
      }
    }
    if elapsedMs(t0) > maxMs { atLeast = true }
    return ["mb": .number(jsRound(bytes / 1e5) / 10), "files": JSON(files), "atLeast": .bool(atLeast), "ms": .number(jsRound(elapsedMs(t0)))]
  }

  public static func entrySize(_ p: String, maxEntries: Double = 200000, maxMs: Double = 3000) -> JSON {
    var st = stat()
    guard lstat(p, &st) == 0 else { return .null }
    if (st.st_mode & S_IFMT) != S_IFDIR {
      return ["mb": .number(jsRound(Double(st.st_size) / 1e5) / 10), "files": 1, "atLeast": false, "ms": 0]
    }
    return walk(p, maxEntries: maxEntries, maxMs: maxMs)
  }

  public static func du(_ dir: String, _ seconds: Double = 4, maxEntries: Double = 200000) -> JSON {
    let t0 = clock()
    func done(_ mb: JSON) -> JSON { ["mb": mb, "ms": .number(jsRound(elapsedMs(t0)))] }
    var root = stat()
    guard stat(dir, &root) == 0 else { return done(.null) }
    var blocks: Int64 = Int64(root.st_blocks)
    var seen = Set<UInt64>()
    var failed = false, entries = 0
    if (root.st_mode & S_IFMT) == S_IFDIR {
      var todo = [dir]
      while let d = todo.popLast() {
        guard let list = self.entries(d) else { failed = true; continue }
        for e in list {
          entries += 1
          if Double(entries) > maxEntries || (entries % 500 == 0 && elapsedMs(t0) > seconds * 1000) { return done(.null) }
          let p = joinPath(d, e.name)
          var st = stat()
          guard lstat(p, &st) == 0 else { failed = true; continue }
          let isDir = (st.st_mode & S_IFMT) == S_IFDIR
          if !isDir && st.st_nlink > 1 {
            let key = (UInt64(UInt32(bitPattern: st.st_dev)) << 40) ^ st.st_ino
            if seen.contains(key) { continue }
            seen.insert(key)
          }
          blocks += Int64(st.st_blocks)
          if isDir { todo.append(p) }
        }
      }
    }
    if failed || elapsedMs(t0) > seconds * 1000 { return done(.null) }
    let kb = Double((blocks + 1) / 2)
    return done(.number(jsRound(kb * 1024 / 1e5) / 10))
  }

  public static func quietFor(_ samples: [JSON], _ minCpu: Double = 1) -> Double {
    guard let last = samples.last else { return 0 }
    var i = samples.count - 1
    while i >= 0 && last["cpuS"].jsNum - samples[i]["cpuS"].jsNum < minCpu { i -= 1 }
    return (last["t"].jsNum - samples[i + 1]["t"].jsNum) / 1000
  }
}
