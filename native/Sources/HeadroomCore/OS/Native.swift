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

  static func longName(_ pid: pid_t) -> String? {
    var bsd = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size, case let name = cString(bsd.pbi_name), !name.isEmpty else { return nil }
    return name
  }

  public static func footprint(_ pid: pid_t) -> Double? {
    var ri = rusage_info_v2()
    let rc = withUnsafeMutablePointer(to: &ri) { p in
      p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
    }
    return rc == 0 ? Double(ri.ri_phys_footprint) : nil
  }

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

  public static func ports(_ pid: pid_t) -> [Int] {
    let one = MemoryLayout<proc_fdinfo>.stride, need = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)) / one
    guard need > 0 else { return [] }
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: need), s = socket_fdinfo(), out = Set<Int>()
    let got = Int(proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(need * one))) / one, size = Int32(MemoryLayout<socket_fdinfo>.size)
    for fd in fds.prefix(max(0, got)) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
      guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &s, size) == size, s.psi.soi_kind == Int32(SOCKINFO_TCP),
            case let tcp = s.psi.soi_proto.pri_tcp, tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
      out.insert(Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport))))
    }
    return out.sorted()
  }

  static func folder(_ pid: pid_t) -> String? {
    var v = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, size) == size, case let name = basename(cString(v.pvi_cdir.vip_path)), !name.isEmpty, name != "/" else { return nil }
    return name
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

  static func threadUsage(_ pid: pid_t, _ known: Int? = nil) -> Double? {
    var task = proc_taskinfo()
    let threads = known ?? (proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size)) > 0 ? Int(task.pti_threadnum) : 0)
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

  public static func run(_ file: String, _ args: [String], timeout: Double = 3) -> (ok: Bool, out: String, err: String?) {
    var ends = [pollfd](), into: [Int32] = [], data: [[UInt8]] = [[], []], part = [UInt8](repeating: 0, count: 1 << 16)
    for _ in 0..<2 {
      var p: [Int32] = [0, 0]
      pipe(&p)
      for fd in p { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
      ends.append(pollfd(fd: p[0], events: Int16(POLLIN), revents: 0))
      into.append(p[1])
    }
    let made = Run.spawn([file] + args, ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { $1 }, into: into)
    into.forEach { close($0) }
    defer { for e in ends where e.fd >= 0 { close(e.fd) } }
    guard case .success(let child) = made else {
      if case .failure(let e) = made { return (false, "", "\(e)") }
      return (false, "", nil)
    }
    var until = nowMs() + timeout * 1000, sig = SIGTERM
    while ends.contains(where: { $0.fd >= 0 }) {
      if poll(&ends, 2, Int32(max(1, until - nowMs()))) <= 0 {
        if nowMs() >= until { kill(child.pid, sig); (sig, until) = (SIGKILL, nowMs() + 1000) }
        continue
      }
      for i in 0..<2 where ends[i].fd >= 0 && ends[i].revents != 0 {
        let n = read(ends[i].fd, &part, part.count)
        if n > 0 { data[i] += part[0..<n]; continue }
        close(ends[i].fd)
        ends[i].fd = -1
      }
    }
    var status: Int32 = 0
    while waitpid(child.pid, &status, 0) < 0 && errno == EINTR {}
    let text = String(decoding: data[0], as: UTF8.self)
    if status == 0 { return (true, text, nil) }
    let first = String(decoding: data[1], as: UTF8.self).jsTrim.components(separatedBy: "\n")[0]
    return (false, text, first.isEmpty ? "Command failed: \(([file] + args).joined(separator: " "))" : first)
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
