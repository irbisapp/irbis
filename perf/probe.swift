// probe window <pid> <timeout s>   waits for the first on-screen window of a process, prints epoch seconds
// probe mem <pid>...               prints physical footprint in bytes per pid (the number Activity Monitor shows)
// probe cpu <pid>...               prints CPU seconds used so far per pid, and idle wakeups
import AppKit
import CoreGraphics
import Darwin
import Foundation
let a = CommandLine.arguments
func usage(_ pid: pid_t) -> rusage_info_v4? {
  var r = rusage_info_v4()
  let ok = withUnsafeMutablePointer(to: &r) { p in p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
  return ok == 0 ? r : nil
}
switch a[1] {
case "window":
  let pid = Int(a[2])!, end = Date().addingTimeInterval(Double(a[3])!)
  while Date() < end {
    let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in l where w[kCGWindowOwnerPID as String] as? Int == pid && (w[kCGWindowLayer as String] as? Int) == 0 {
      if let b = w[kCGWindowBounds as String] as? [String: Double], (b["Height"] ?? 0) > 200 { print(Date().timeIntervalSince1970, Int(b["Width"]!), Int(b["Height"]!)); exit(0) }
    }
    usleep(4000)
  }
  exit(1)
case "front": print(NSRunningApplication(processIdentifier: pid_t(a[2])!)?.activate(options: [.activateAllWindows]) ?? false)
case "covered": // how much of a process's window lies under other windows, in percent
  let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []; var above: [CGRect] = [], out = -1
  for w in l where (w[kCGWindowLayer as String] as? Int) == 0 {
    guard let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { continue }
    if w[kCGWindowOwnerPID as String] as? Int == Int(a[2])!, r.height > 200 { out = Int(100 * (above.map { let i = $0.intersection(r); return i.isNull ? 0 : i.width * i.height }.max() ?? 0) / (r.width * r.height)); break }; above.append(r)
  }
  print(out)
case "mem": for p in a.dropFirst(2) { print(p, usage(pid_t(p)!)?.ri_phys_footprint ?? 0) }
case "energy": // nanojoules used so far, as macOS counts them for this process
  var r = rusage_info_v6(); _ = withUnsafeMutablePointer(to: &r) { p in p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid_t(a[2])!, RUSAGE_INFO_V6, $0) } }; print(r.ri_energy_nj)
default:
  var tb = mach_timebase_info(); mach_timebase_info(&tb)
  for p in a.dropFirst(2) { if let u = usage(pid_t(p)!) { print(p, Double(u.ri_user_time + u.ri_system_time) * Double(tb.numer) / Double(tb.denom) / 1e9, u.ri_pkg_idle_wkups + u.ri_interrupt_wkups) } }
}
