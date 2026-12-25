import AppKit
import NoktoCore
import UserNotifications

/// Hands grouped news to macOS. macOS asks you for permission the first time there is something to say.
final class Banner: NSObject, UNUserNotificationCenterDelegate {
  private let open: (String) -> Void; init(open f: @escaping (String) -> Void) { open = f; super.init(); UNUserNotificationCenter.current().delegate = self }
  func show(_ n: Note) {
    let c = UNMutableNotificationContent(); c.title = n.title; c.body = n.body; c.sound = [.needsMe, .stuck].contains(n.kind) ? .default : nil; if let id = n.card { c.userInfo = ["card": id] }; let r = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { UNUserNotificationCenter.current().add(r) } }
  }
  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) { let id = r.notification.request.content.userInfo["card"] as? String; DispatchQueue.main.async { NSApp.activate(); if let id { self.open(id) }; done() } }
}
extension Note {
  init(_ c: Card, _ a: Manager.Attention) {
    let why = c.ask?.reason ?? ""; switch a {
    case .done: self.init(.done, c.look.1, c.name, card: c.id); case .failed: self.init(.failed, "Failed", "\(c.name). \(c.failure?.message ?? "")", card: c.id)
    case .needsMe: self.init(.needsMe, "Needs you", c.ask?.command.isEmpty == false ? "\(c.name): \(c.ask!.command)" : why.isEmpty ? c.name : "\(c.name). \(why)", card: c.id)
    case .stuck: self.init(.stuck, "May be stuck", "\(c.name). \(why)", card: c.id); case .budget: self.init(.budget, "80% of its budget used", c.name, card: c.id) }
  }
}
extension Note.Kind { var title: String { switch self { case .done: return "Done"; case .failed: return "Failed"; case .needsMe: return "Needs you"; case .stuck: return "Stuck"; case .budget: return "Budget"; case .limits: return "Limits" } } }
