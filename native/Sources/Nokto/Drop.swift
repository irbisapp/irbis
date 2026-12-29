import AppKit
import NoktoCore
import UniformTypeIdentifiers

/// Files and pictures dropped or pasted into a terminal. A program there gets the path, which is what agents and shells work with.
extension TermView {
  static let takes: [NSPasteboard.PasteboardType] = [.fileURL, .string, .URL, .png, .tiff] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }

  /// Files as their paths, or a picture that is no file yet, which becomes one. Nil for text.
  private func files(_ b: NSPasteboard) throws -> [String]? {
    let files = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []).compactMap { ($0.filePathURL ?? $0 as URL).path }; if !files.isEmpty { return files.map { Dropped.stay($0) } }; if text(b) != nil { return nil }
    let png = b.data(forType: .png) ?? NSImage(pasteboard: b)?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]); return try png.map { [try Dropped.keep($0)] }
  }
  private func text(_ b: NSPasteboard) -> String? { (b.string(forType: .string) ?? b.string(forType: .URL)).flatMap { $0.isEmpty ? nil : $0 } }
  /// A program on a server cannot open a file of this Mac. So the file goes there first, see Deck.
  private func give(_ l: [String]) { if session.far != nil { carry(l) } else { put(Dropped.words(l)) } }
  /// Asks first when the shell would run it right away.
  func put(_ t: String) {
    guard Self.prefs.pasteWarning, !session.pasteIsSafe(t), let w = window else { session.paste(t); return }
    let a = NSAlert(); a.messageText = "Paste \(t.split(separator: "\n").count) lines?"; a.informativeText = "This text has line breaks, so your shell may run it right away."; a.addButton(withTitle: "Paste"); a.addButton(withTitle: "Cancel"); a.beginSheetModal(for: w) { [session] in if $0 == .alertFirstButtonReturn { session.paste(t) } }
  }
  private func take(_ b: NSPasteboard) { do { if let l = try files(b) { give(l) } else if let t = text(b) { put(t) } } catch { troubled("\(error)") } }
  @objc func paste(_ s: Any?) { touched(); take(board) }

  // ---- dragging ----

  /// Pictures from Photos or a web page that become a file only once they are dropped.
  private func promised(_ b: NSPasteboard) -> [NSFilePromiseReceiver] { (b.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []).filter { $0.fileTypes.contains { UTType($0)?.conforms(to: .image) == true || UTType($0)?.conforms(to: .audiovisualContent) == true || UTType($0)?.conforms(to: .pdf) == true } } }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation {
    guard !covered, window?.attachedSheet == nil, s.draggingSource as? TermView !== self, s.draggingPasteboard.availableType(from: Self.takes) != nil else { return [] }
    if frameMark == nil { let m = DropMark(); m.frame = bounds; m.autoresizingMask = [.width, .height]; addSubview(m); m.appear(); frameMark = m }; return s.draggingSourceOperationMask.contains(.copy) ? .copy : s.draggingSourceOperationMask.contains(.generic) ? .generic : .link
  }
  private func unmark() { frameMark?.removeFromSuperview(); frameMark = nil }
  override func draggingExited(_ s: NSDraggingInfo?) { unmark() }
  override func draggingEnded(_ s: NSDraggingInfo) { unmark() }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    unmark(); let b = s.draggingPasteboard; touched(); window?.makeFirstResponder(self); if !NSApp.isActive, NSApp.activationPolicy() == .regular { NSApp.activate() }
    if b.availableType(from: [.fileURL]) == nil, let p = Optional(promised(b)), !p.isEmpty {
      let to = URL(fileURLWithPath: Dropped.folder); do { try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) } catch { troubled("\(error)"); return false }
      for r in p { r.receivePromisedFiles(atDestination: to, options: [:], operationQueue: .init()) { u, e in DispatchQueue.main.async { [weak self] in if let e { self?.troubled(e.localizedDescription) } else { self?.give([u.path]) } } } }; return true
    }
    take(b); return true
  }
}
/// Around the terminal that takes what you drag, while it is over it.
final class DropMark: Pane {
  override func draw(_ d: NSRect) { T.white(0.05).setFill(); bounds.insetBy(dx: 6, dy: 6).round(8).fill(); Head.mark(bounds.insetBy(dx: 6, dy: 6)) }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func isAccessibilityElement() -> Bool { false }
}
