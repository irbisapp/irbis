import AppKit
import IrbisCore
import UserNotifications

/// Hands grouped news to macOS. macOS asks you for permission when you start an agent or send a test.
final class Banner: NSObject, UNUserNotificationCenterDelegate {
  private let open: (String?) -> Void; init(open f: @escaping (String?) -> Void) { open = f; super.init(); UNUserNotificationCenter.current().delegate = self }
  func ask(_ then: @escaping (Bool) -> Void = { _ in }) { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in DispatchQueue.main.async { then(ok) } } }
  /// You said no, or macOS did.
  func blocked(_ then: @escaping (Bool) -> Void) { UNUserNotificationCenter.current().getNotificationSettings { s in let no = s.authorizationStatus == .denied || (s.authorizationStatus == .authorized && s.alertSetting == .disabled); DispatchQueue.main.async { then(no) } } }
  static func settings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")!) }
  /// News is only sent while Irbis is in the background. What still arrives in front, such as a test, is shown.
  func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) { done([.banner, .list, .sound]) }
  func show(_ n: Note) {
    let c = UNMutableNotificationContent(); c.title = n.title; c.body = n.body; c.sound = [.needsMe, .stuck].contains(n.kind) ? .default : nil; if let id = n.card { c.userInfo = ["card": id] }; let r = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
    ask { if $0 { UNUserNotificationCenter.current().add(r) } }
  }
  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) { let id = r.notification.request.content.userInfo["card"] as? String; DispatchQueue.main.async { NSApp.activate(); self.open(id); done() } }
}
extension Note {
  init(_ c: Card, _ a: Manager.Attention) {
    let why = c.ask?.reason ?? ""; switch a {
    case .ways: self.init(.needsMe, c.fork?.note == nil ? "Both answers are ready" : "Neither answer passed", "\(c.name). \(c.ask?.questions.first?.question ?? "")", card: c.id)
    case .raced: self.init(.done, "The race is over", c.name, card: c.id)
    case .done: self.init(.done, c.look.1, c.name, card: c.id); case .failed: self.init(.failed, "Failed", "\(c.name). \(c.failure?.message ?? "")", card: c.id)
    case .needsMe: self.init(.needsMe, "Needs you", c.ask?.command.isEmpty == false ? "\(c.name): \(c.ask!.command)" : why.isEmpty ? c.name : "\(c.name). \(why)", card: c.id)
    case .stuck: self.init(.stuck, "May be stuck", "\(c.name). \(why)", card: c.id); case .budget: self.init(.budget, "80% of its budget used", c.name, card: c.id) }
  }
}
extension Note.Kind { var title: String { switch self { case .done: return "Done"; case .failed: return "Failed"; case .needsMe: return "Needs you"; case .stuck: return "Stuck"; case .budget: return "Budget"; case .limits: return "Limits" } } }
