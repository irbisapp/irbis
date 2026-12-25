import Darwin

/// Whether starting another agent now would make this Mac struggle.
enum Memory {
  private static func value(_ n: String) -> Int? { var v: Int32 = 0, s = MemoryLayout<Int32>.size; return sysctlbyname(n, &v, &s, nil, 0) == 0 ? Int(v) : nil }
  /// macOS reports "warning" for hours on a Mac that is simply well used, so only "critical", or almost nothing left, counts. Unknown is not low.
  static func short() -> Bool { short(pressure: value("kern.memorystatus_vm_pressure_level"), free: value("kern.memorystatus_level")) }
  static func short(pressure: Int?, free: Int?) -> Bool { (pressure ?? 1) >= 4 || (free ?? 100) < 10 }
}
