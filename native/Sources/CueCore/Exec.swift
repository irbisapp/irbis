import Foundation

public struct Exec {
  public var code: Int32, out: Data, err: String
  /// Runs a program and waits for it. Never call this on the main thread.
  public static func run(_ path: String, _ args: [String], cwd: String, env: [String: String], input: Data = Data(), timeout: TimeInterval? = nil) throws -> Exec {
    let p = Process(), i = Pipe(), o = Pipe(), e = Pipe(), g = DispatchGroup(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.currentDirectoryURL = URL(fileURLWithPath: cwd); p.environment = env; p.standardInput = i; p.standardOutput = o; p.standardError = e
    _ = fcntl(i.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1); try p.run()
    var out = Data(), err = Data(); let q = DispatchQueue.global(qos: .userInitiated)
    q.async(group: g) { out = o.fileHandleForReading.readDataToEndOfFile() }; q.async(group: g) { err = e.fileHandleForReading.readDataToEndOfFile() }
    q.async(group: g) { try? i.fileHandleForWriting.write(contentsOf: input); try? i.fileHandleForWriting.close() } // the program may close its input early
    var stop: DispatchWorkItem?; if let timeout { let w = DispatchWorkItem { kill(p.processIdentifier, SIGKILL) }; stop = w; q.asyncAfter(deadline: .now() + timeout, execute: w) }
    p.waitUntilExit(); g.wait(); stop?.cancel(); return Exec(code: p.terminationReason == .uncaughtSignal ? 128 + p.terminationStatus : p.terminationStatus, out: out, err: String(decoding: err, as: UTF8.self))
  }
}

/// Regular expressions, compiled when first used.
public struct Rx {
  let re: NSRegularExpression
  public init(_ p: String, _ o: NSRegularExpression.Options = []) { re = try! NSRegularExpression(pattern: p, options: o) }
  public func test(_ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
  public func replace(_ s: String, _ template: String) -> String { re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template) }
  public func all(_ s: String) -> [[String?]] { re.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } } } }
  /// The whole match first, then the groups. Groups that took no part are nil.
  public func match(_ s: String) -> [String?]? { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).map { m in (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } } } }
}
