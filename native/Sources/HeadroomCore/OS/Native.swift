import Darwin
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

public enum Native {
  public static func sysctlNum(_ name: String) -> Int64? {
    var buf = [UInt8](repeating: 0, count: 8)
    var size = 8
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
    if size == 4 { return Int64(buf.withUnsafeBytes { $0.load(as: Int32.self) }) }
    if size == 8 { return buf.withUnsafeBytes { $0.load(as: Int64.self) } }
    return nil
  }

  static func vmStats() -> vm_statistics64? {
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let kr = withUnsafeMutablePointer(to: &stats) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
    }
    return kr == KERN_SUCCESS ? stats : nil
  }

  static func pageMB() -> Double? {
    var size: vm_size_t = 0
    return host_page_size(mach_host_self(), &size) == KERN_SUCCESS && size > 0 ? Double(size) / 1048576 : nil
  }

  public static func memory() -> JSON {
    var swapUsed: JSON = .null, swapTotal: JSON = .null
    var sw = xsw_usage()
    var size = MemoryLayout<xsw_usage>.size
    if sysctlbyname("vm.swapusage", &sw, &size, nil, 0) == 0 {
      swapTotal = .number(roundTo(Double(sw.xsu_total) / 1048576, 2))
      swapUsed = .number(roundTo(Double(sw.xsu_used) / 1048576, 2))
    }
    let v = vmStats(), page = pageMB()
    func mb(_ pages: (vm_statistics64) -> UInt64) -> JSON {
      guard let v, let page else { return .null }
      return .number(roundTo(Double(pages(v)) * page, 1))
    }
    return [
      "totalBytes": JSON(sysctlNum("hw.memsize")),
      "freePercent": JSON(sysctlNum("kern.memorystatus_level")),
      "availableMB": mb { UInt64($0.free_count) + UInt64($0.external_page_count) + UInt64($0.purgeable_count) },
      "compressedMB": mb { UInt64($0.compressor_page_count) },
      "pressureLevel": JSON(sysctlNum("kern.memorystatus_vm_pressure_level")),
      "swapUsedMB": swapUsed,
      "swapTotalMB": swapTotal,
      "swapouts": JSON(v.map { Int64($0.swapouts) }),
      "pageouts": JSON(v.map { Int64($0.pageouts) }),
    ]
  }

  public static func startTime(_ pid: pid_t) -> Double? {
    var bsd = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else { return nil }
    return Double(bsd.pbi_start_tvsec) * 1000 + Double(bsd.pbi_start_tvusec) / 1000
  }

  public static func footprint(_ pid: pid_t) -> Double? {
    var ri = rusage_info_v2()
    let rc = withUnsafeMutablePointer(to: &ri) { p in
      p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
    }
    return rc == 0 ? Double(ri.ri_phys_footprint) : nil
  }

  public static func energy(_ pid: pid_t) -> Double? { usage(pid)?.nj }

  public static func usage(_ pid: pid_t) -> (nj: Double, foot: Double)? {
    var ri = rusage_info_v6()
    let rc = withUnsafeMutablePointer(to: &ri) { p in
      p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
    }
    return rc == 0 ? (Double(ri.ri_energy_nj), Double(ri.ri_phys_footprint)) : nil
  }

  typealias RespFn = @convention(c) (pid_t) -> pid_t
  static let respFn: RespFn? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: RespFn.self) }

  public static func responsible(_ pid: pid_t) -> pid_t? {
    guard let f = respFn else { return nil }
    let r = f(pid)
    return r > 0 ? r : nil
  }

  public static func exePath(_ pid: pid_t) -> String? {
    var path = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
    return proc_pidpath(pid, &path, UInt32(path.count)) > 0 ? String(cString: path) : nil
  }

  public static func cpu() -> JSON {
    let cores = Double(sysctlNum("hw.ncpu") ?? Int64(ProcessInfo.processInfo.processorCount))
    var l = [Double](repeating: 0, count: 3)
    _ = getloadavg(&l, 3)
    let load = l.map { roundTo($0, 2) }
    return [
      "cores": .number(cores),
      "performanceCores": JSON(sysctlNum("hw.perflevel0.physicalcpu")),
      "efficiencyCores": JSON(sysctlNum("hw.perflevel1.physicalcpu")),
      "load": JSON(load),
      "perCore": .number(roundTo(load[0] / cores, 2)),
    ]
  }

  public static func battery() -> JSON? {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
    let source = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
    let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] ?? []
    for ps in list {
      guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
            d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType, d[kIOPSIsPresentKey] as? Bool != false else { continue }
      let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0, max = d[kIOPSMaxCapacityKey] as? Int ?? 100
      let percent = max > 0 ? Int(jsRound(Double(cur) * 100 / Double(max))) : cur
      let charging = d[kIOPSIsChargingKey] as? Bool ?? false
      let charged = d[kIOPSIsChargedKey] as? Bool ?? false
      let onAC = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
      let state: String, minutes: Int?
      let toEmpty = d[kIOPSTimeToEmptyKey] as? Int ?? -1, toFull = d[kIOPSTimeToFullChargeKey] as? Int ?? -1
      if charging { state = "charging"; minutes = toFull >= 0 ? toFull : nil }
      else if charged && onAC { state = "charged"; minutes = 0 }
      else if onAC { state = "on AC"; minutes = nil }
      else { state = "discharging"; minutes = toEmpty >= 0 ? toEmpty : nil }
      return ["present": true, "percent": JSON(percent), "state": JSON(state), "source": JSON(source), "minutesRemaining": JSON(minutes)]
    }
    return ["present": false, "source": JSON(source)]
  }

  public static func thermal() -> JSON {
    var dict: Unmanaged<CFDictionary>?
    guard IOPMCopyCPUPowerStatus(&dict) == kIOReturnSuccess, let d = dict?.takeRetainedValue() as? [String: Any] else { return ["speedLimit": nil] }
    return ["speedLimit": JSON(d[kIOPMCPUPowerLimitProcessorSpeedKey] as? Int)]
  }

  static let timebase: Double = {
    var t = mach_timebase_info_data_t()
    mach_timebase_info(&t)
    return Double(t.numer) / Double(t.denom)
  }()

  static func cString<T>(_ tuple: T) -> String {
    withUnsafeBytes(of: tuple) { raw in
      let b = raw.bindMemory(to: UInt8.self)
      let n = b.firstIndex(of: 0) ?? b.count
      return String(decoding: b[..<n], as: UTF8.self)
    }
  }

  static func threadUsage(_ pid: pid_t, _ threads: Int) -> Double? {
    guard threads > 0 else { return 0 }
    var ids = [UInt64](repeating: 0, count: threads + 8)
    let got = proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, &ids, Int32(ids.count * 8))
    guard got > 0 else { return nil }
    var sum = 0.0
    var ti = proc_threadinfo()
    let size = Int32(MemoryLayout<proc_threadinfo>.size)
    for id in ids.prefix(Int(got) / 8) where proc_pidinfo(pid, PROC_PIDTHREADINFO, id, &ti, size) == size {
      sum += Double(ti.pth_cpu_usage)
    }
    return sum * 100 / Double(TH_USAGE_SCALE)
  }

  public static func procRows(pcpu: Bool = true) -> [JSON] { procList(pcpu: pcpu).rows }

  public static func procList(pcpu: Bool = true) -> (rows: [JSON], blind: Set<Double>) {
    var blind = Set<Double>()
    let n = proc_listallpids(nil, 0)
    guard n > 0 else { return ([], blind) }
    var pids = [pid_t](repeating: 0, count: Int(n) + 64)
    let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    guard got > 0 else { return ([], blind) }
    let now = Date().timeIntervalSince1970
    var out: [JSON] = []
    out.reserveCapacity(Int(got))
    var bsd = proc_bsdinfo(), task = proc_taskinfo()
    let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size), taskSize = Int32(MemoryLayout<proc_taskinfo>.size)
    var path = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
    for pid in pids.prefix(Int(got)).sorted() {
      guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else { continue }
      let start = Double(bsd.pbi_start_tvsec) + Double(bsd.pbi_start_tvusec) / 1e6
      var rss = 0.0, cpuS: JSON = .null, pc = 0.0
      if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, taskSize) == taskSize {
        rss = jsRound(Double(task.pti_resident_size / 1024) / 1024)
        cpuS = .number(roundTo(Double(task.pti_total_user + task.pti_total_system) * timebase / 1e9, 2))
        if pcpu { pc = roundTo(threadUsage(pid, Int(task.pti_threadnum)) ?? 0, 1) }
      } else { blind.insert(Double(pid)) }
      var name = ""
      if proc_pidpath(pid, &path, UInt32(path.count)) > 0 { name = basename(String(cString: path)) }
      if name.isEmpty { name = cString(bsd.pbi_name) }
      if name.isEmpty { name = cString(bsd.pbi_comm) }
      var row: JSON = [
        "pid": .number(Double(pid)), "ppid": .number(Double(bsd.pbi_ppid)), "pgid": .number(Double(bsd.pbi_pgid)),
        "ageS": .number(max(0, (now - start).rounded(.down))), "cpuS": cpuS, "pcpu": .number(pc), "rssMB": .number(rss), "name": .string(name),
      ]
      if let u = usage(pid) {
        row["nj"] = .number(u.nj)
        row["footMB"] = .number(jsRound(u.foot / 1048576))
        if let r = responsible(pid) { row["resp"] = .number(Double(r)) }
      }
      out.append(row)
    }
    return (out, blind)
  }

  public static func run(_ file: String, _ args: [String], timeout: Double = 3) -> (ok: Bool, out: String, err: String?) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: file)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["LC_ALL"] = "C"
    p.environment = env
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return (false, "", "\(error)") }
    var outData = Data(), errData = Data()
    let g = DispatchGroup()
    g.enter()
    DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); g.leave() }
    g.enter()
    DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); g.leave() }
    let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    g.wait()
    p.waitUntilExit()
    timer.cancel()
    let text = String(decoding: outData, as: UTF8.self)
    if p.terminationReason == .exit && p.terminationStatus == 0 { return (true, text, nil) }
    let first = String(decoding: errData, as: UTF8.self).jsTrim.components(separatedBy: "\n")[0]
    return (false, text, first.isEmpty ? "Command failed: \(([file] + args).joined(separator: " "))" : first)
  }

  public static func allProcs(pcpu: Bool = true) -> (rows: [JSON], ok: Bool, err: String?) {
    let ps = DispatchQueue.global()
    var res: (ok: Bool, out: String, err: String?) = (false, "", nil)
    let g = DispatchGroup()
    g.enter()
    ps.async { res = run("/bin/ps", Procs.PROCS_ARGS); g.leave() }
    let (native, blind) = procList(pcpu: pcpu)
    g.wait()
    return (merge(native, blind, res.ok ? Procs.parseProcs(res.out) : []), res.ok || !native.isEmpty, res.ok || !native.isEmpty ? nil : res.err)
  }

  public static func merge(_ native: [JSON], _ blind: Set<Double>, _ ps: [JSON]) -> [JSON] {
    var by: [Double: JSON] = [:]
    for r in native { by[r["pid"].jsNum] = r }
    for r in ps {
      let pid = r["pid"].jsNum
      guard let mine = by[pid] else { by[pid] = r; continue }
      if blind.contains(pid) {
        var x = mine
        for k in ["cpuS", "pcpu", "rssMB", "name"] { x[k] = r[k] }
        by[pid] = x
      }
    }
    let live = Set(ps.map { $0["pid"].jsNum })
    return by.keys.sorted().compactMap { pid in
      if blind.contains(pid) && !ps.isEmpty && !live.contains(pid) { return nil }
      return by[pid]
    }
  }

  public static func defaultRoute() -> (ok: Bool, iface: String?, err: String?) {
    let s = socket(PF_ROUTE, SOCK_RAW, 0)
    guard s >= 0 else { return (false, nil, String(cString: strerror(errno))) }
    defer { close(s) }
    var tv = timeval(tv_sec: 1, tv_usec: 0)
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    let hdr = MemoryLayout<rt_msghdr>.size, sin = MemoryLayout<sockaddr_in>.size, sdl = MemoryLayout<sockaddr_dl>.size
    let len = hdr + 2 * sin + sdl
    var buf = [UInt8](repeating: 0, count: 2048)
    let seq: Int32 = 1
    buf.withUnsafeMutableBytes { raw in
      let m = raw.baseAddress!.assumingMemoryBound(to: rt_msghdr.self)
      m.pointee.rtm_msglen = UInt16(len)
      m.pointee.rtm_version = UInt8(RTM_VERSION)
      m.pointee.rtm_type = UInt8(RTM_GET)
      m.pointee.rtm_addrs = RTA_DST | RTA_NETMASK | RTA_IFP
      m.pointee.rtm_pid = getpid()
      m.pointee.rtm_seq = seq
      m.pointee.rtm_flags = RTF_UP | RTF_GATEWAY | RTF_STATIC
      for i in 0..<2 {
        let a = (raw.baseAddress! + hdr + i * sin).assumingMemoryBound(to: sockaddr_in.self)
        a.pointee.sin_len = UInt8(sin)
        a.pointee.sin_family = sa_family_t(AF_INET)
      }
      let d = (raw.baseAddress! + hdr + 2 * sin).assumingMemoryBound(to: sockaddr_dl.self)
      d.pointee.sdl_len = UInt8(sdl)
      d.pointee.sdl_family = sa_family_t(AF_LINK)
    }
    if write(s, buf, len) < 0 {
      let e = errno
      return e == ESRCH ? (true, nil, nil) : (false, nil, String(cString: strerror(e)))
    }
    for _ in 0..<64 {
      let n = read(s, &buf, buf.count)
      if n < 0 { return (false, nil, String(cString: strerror(errno))) }
      guard n >= hdr else { continue }
      let m = buf.withUnsafeBytes { $0.load(as: rt_msghdr.self) }
      guard m.rtm_pid == getpid(), m.rtm_seq == seq, m.rtm_type == UInt8(RTM_GET) else { continue }
      if m.rtm_errno != 0 { return m.rtm_errno == ESRCH ? (true, nil, nil) : (false, nil, String(cString: strerror(m.rtm_errno))) }
      var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
      guard m.rtm_index > 0, if_indextoname(UInt32(m.rtm_index), &name) != nil else { return (true, nil, nil) }
      return (true, String(cString: name), nil)
    }
    return (false, nil, "no route reply")
  }

  public static func ifBytes(_ iface: String) -> JSON? {
    let index = if_nametoindex(iface)
    guard index > 0 else { return nil }
    var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
    var d = ifmibdata()
    var size = MemoryLayout<ifmibdata>.size
    guard sysctl(&mib, 6, &d, &size, nil, 0) == 0 else { return nil }
    return ["inBytes": .number(Double(d.ifmd_data.ifi_ibytes)), "outBytes": .number(Double(d.ifmd_data.ifi_obytes))]
  }

  public static func gpu() -> JSON {
    var it: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return .null }
    defer { IOObjectRelease(it) }
    var best: Double? = nil
    while case let s = IOIteratorNext(it), s != 0 {
      defer { IOObjectRelease(s) }
      guard let p = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
      let v = (p["Device Utilization %"] as? NSNumber) ?? (p["Renderer Utilization %"] as? NSNumber)
      if let v { best = max(best ?? 0, v.doubleValue) }
    }
    return best.map { ["utilPercent": .number($0)] } ?? .null
  }
}
