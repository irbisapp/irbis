import AppKit
import IrbisCore

/// Several lines you can type in. It is as high as it is made, and scrolls when the text is longer.
final class Area: Pane, NSTextViewDelegate {
  private let scroll = NSScrollView(), view: NSTextView, hint: String
  /// Keys it does not use itself go here first, as in `Field`.
  var key: ((Selector, NSEvent.ModifierFlags) -> Bool)?, typed: () -> Void = {}
  init(_ h: String, label: String) {
    hint = h; view = NSTextView(usingTextLayoutManager: false); super.init(); scroll.drawsBackground = false;  scroll.scrollerStyle = .overlay; scroll.automaticallyAdjustsContentInsets = false; scroll.documentView = view; addSubview(scroll)
    view.delegate = self; view.drawsBackground = false; view.isRichText = false; view.importsGraphics = false; view.allowsUndo = true; view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false; view.isAutomaticTextReplacementEnabled = false; view.textContainerInset = .zero; view.textContainer?.lineFragmentPadding = 0; view.textContainer?.widthTracksTextView = true; view.isVerticallyResizable = true; view.isHorizontallyResizable = false; view.autoresizingMask = [.width]; view.maxSize = NSSize(width: 1e6, height: 1e6); view.setAccessibilityLabel(label)
    let p = NSMutableParagraphStyle(); p.minimumLineHeight = 20; p.maximumLineHeight = 20; view.defaultParagraphStyle = p; view.font = T.ui(); view.textColor = T.text; view.insertionPointColor = T.text; view.typingAttributes = [.font: T.ui(), .foregroundColor: T.text, .paragraphStyle: p, .baselineOffset: 2]
  }
  required init?(coder: NSCoder) { fatalError() }
  var text: String { get { view.string } set { guard newValue != view.string else { return }; view.textStorage?.setAttributedString(NSAttributedString(string: newValue, attributes: view.typingAttributes)); view.setSelectedRange(NSRange(location: newValue.utf16.count, length: 0)); needsDisplay = true } }
  var enabled = true { didSet { view.isEditable = enabled } }
  func focus() { window?.makeFirstResponder(view) }
  var focused: Bool { window?.firstResponder === view }
  /// How high all of the text is at this width.
  func tall(_ w: CGFloat) -> CGFloat { max(20, T.size(T.str(text.isEmpty || text.hasSuffix("\n") ? text + " " : text, T.ui(), T.text, wrap: true), w).height) }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); scroll.frame = bounds; bar(); view.minSize = NSSize(width: 0, height: n.height); view.setFrameSize(NSSize(width: n.width, height: max(n.height, view.frame.height))) }
  /// Only when there is more than fits.
  private func bar() { let on = bounds.width > 0 && tall(bounds.width) > bounds.height; if scroll.hasVerticalScroller != on { scroll.hasVerticalScroller = on } }
  override func draw(_ d: NSRect) { if text.isEmpty { T.draw(T.str(hint, T.ui(), T.dim), NSRect(x: 0, y: 0, width: bounds.width, height: 20)) } }
  func textDidChange(_ n: Notification) { needsDisplay = true; typed(); bar() }
  func textView(_ v: NSTextView, doCommandBy s: Selector) -> Bool { key?(s, NSApp.currentEvent?.modifierFlags ?? []) ?? false }
}

/// Where you write a note, under the line it is about.
final class Writer: Pane {
  private let area = Area("What should change here?", label: "Note on this line"); private lazy var add = Button("Add note", .main) { [weak self] in self?.end() }; private lazy var no = Button("Cancel") { [weak self] in self?.cancel() }
  var done: (String) -> Void = { _ in }, cancel: () -> Void = {}, grown: () -> Void = {}; private var lines: CGFloat = 20
  override init() {
    super.init(); [area, add, no].forEach(addSubview); area.typed = { [weak self] in guard let self else { return }; add.enabled = !words.isEmpty; if area.tall(area.bounds.width) != lines { grown() } }
    area.key = { [weak self] s, f in guard let self else { return false }; switch s { case #selector(insertNewline(_:)) where !f.contains(.shift) && !f.contains(.option): end(); return true; case #selector(cancelOperation(_:)): cancel(); return true; default: return false } }
  }
  required init?(coder: NSCoder) { fatalError() }
  private var words: String { area.text.trimmingCharacters(in: .whitespacesAndNewlines) }
  private func end() { if !words.isEmpty { done(words) } }
  func begin(_ t: String) { area.text = t; add.title = t.isEmpty ? "Add note" : "Save note"; add.enabled = !t.isEmpty; area.focus() }
  func high(_ w: CGFloat) -> CGFloat { lines = min(160, area.tall(w - 24)); return lines + 12 + 8 + 28 + 8 }
  override func setFrameSize(_ n: NSSize) { super.setFrameSize(n); area.frame = NSRect(x: 12, y: 10, width: max(0, n.width - 24), height: max(20, n.height - 56)); let a = add.wanted, b = no.wanted; add.frame = NSRect(x: 8, y: n.height - 36, width: a.width, height: a.height); no.frame = NSRect(x: 12 + a.width, y: n.height - 36, width: b.width, height: b.height); needsDisplay = true }
  override func draw(_ d: NSRect) { T.white(0.07).setFill(); bounds.round(8).fill(); T.border.setStroke(); bounds.insetBy(dx: 0.5, dy: 0.5).round(8).stroke() }
  override func mouseDown(with e: NSEvent) { area.focus() }; override func mouseUp(with e: NSEvent) {}
}
