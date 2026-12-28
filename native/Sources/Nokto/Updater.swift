import AppKit
import NoktoCore
import Sparkle

/// Looks for a newer Nokto on GitHub, and installs it when you press the button. Sparkle checks the signature before anything is opened.
/// Every check only finds; the press looks again, so you always get the newest one.
@MainActor final class Updater: NSObject, SPUUserDriver, SPUUpdaterDelegate {
  enum State: Equatable { case none, ready(String), loading(String, Int), opening(String) }
  private(set) var state = State.none { didSet { if state != oldValue { changed(state) } } }
  var changed: (State) -> Void = { _ in }, say: (String, Bool) -> Void = { _, _ in }, leaving: () -> Void = {}
  /// You asked, so there is an answer in any case. `go` is after the press on Update.
  private var asked = false, go = false, version = "", size: UInt64 = 0, got: UInt64 = 0; private let feed: String?
  private lazy var sparkle = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
  /// `feed` is only for tests. The app has its address in Info.plist.
  init(feed f: String? = nil) { feed = f; super.init() }

  func start(_ on: Bool) {
    do { try sparkle.start() } catch { return }; sparkle.automaticallyDownloadsUpdates = false; sparkle.sendsSystemProfile = false; auto(on); if on { sparkle.checkForUpdatesInBackground() }
  }
  func auto(_ on: Bool) { if sparkle.automaticallyChecksForUpdates != on { sparkle.automaticallyChecksForUpdates = on } }
  func check() { guard !go else { return }; asked = true; look() }
  /// While the hourly check runs, yours waits for its end.
  private func look() { if sparkle.canCheckForUpdates { sparkle.checkForUpdates() } else if sparkle.sessionInProgress { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in if let self, asked || go { look() } } } else { failed("Nokto cannot look for updates right now") } }
  func install() { guard !go, case .ready(let v) = state else { return }; go = true; version = v; state = .loading(v, 0); look() }
  private func failed(_ why: String) { let back = go; if go || asked { say(why, true) }; go = false; asked = false; if back { state = .ready(version) } }

  // ---- what Sparkle tells ----

  func feedURLString(for updater: SPUUpdater) -> String? { feed }
  func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) { reply(SUUpdatePermissionResponse(automaticUpdateChecks: true, sendSystemProfile: false)) }
  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
  func showUpdateFound(with item: SUAppcastItem, state s: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
    version = item.displayVersionString; if go { state = .loading(version, 0); return reply(.install) }
    state = .ready(version); if asked { asked = false; say("Nokto \(version) is ready", false) }; reply(.dismiss)
  }
  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}
  func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) { if asked || go { say("Nokto is up to date", false) }; asked = false; go = false; state = .none; acknowledgement() }
  func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) { failed(error.localizedDescription); acknowledgement() }
  func showDownloadInitiated(cancellation: @escaping () -> Void) { size = 0; got = 0 }
  func showDownloadDidReceiveExpectedContentLength(_ n: UInt64) { size = n }
  func showDownloadDidReceiveData(ofLength n: UInt64) { got += n; if size > 0 { state = .loading(version, min(100, Int(got * 100 / size))) } }
  func showDownloadDidStartExtractingUpdate() { state = .opening(version) }
  func showExtractionReceivedProgress(_ p: Double) {}
  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { leaving(); reply(.install) }
  func showInstallingUpdate(withApplicationTerminated done: Bool, retryTerminatingApplication again: @escaping () -> Void) { if !done { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.leaving(); again() } } }
  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
  func showUpdateInFocus() {}
  func dismissUpdateInstallation() { if go { go = false; state = .ready(version) } }
}

/// The pop-up that says a new Nokto is there. The white button in it is the shell's own, so it goes on as a small button when you press Later.
final class News: Pane {
  static let high: CGFloat = 104
  /// The version you do not want to hear about again until Nokto is opened anew.
  private(set) var later = "", version = ""; private var title = ""
  private lazy var wait = Button("Later", .ghost) { [unowned self] in later = version; moved() }
  private lazy var new = Button("What’s new", .ghost) { [unowned self] in if let u = URL(string: "https://github.com/nokto-app/nokto/releases/tag/v\(version)") { NSWorkspace.shared.open(u) } }
  var moved: () -> Void = {}; var words: String { isHidden ? "" : title }
  override init() { super.init(); fill = T.float; layer?.cornerRadius = 10; layer?.shadowOpacity = 0.35; layer?.shadowRadius = 14; layer?.shadowOffset = CGSize(width: 0, height: 4); isHidden = true; addSubview(new); addSubview(wait); setAccessibilityElement(true); setAccessibilityRole(.group) }
  required init?(coder: NSCoder) { fatalError() }
  func show(_ s: Updater.State) {
    let was = isHidden, old = title; switch s {
    case .none: title = ""
    case .ready(let v): version = v; title = "Nokto \(v) is ready"; wait.isHidden = false
    case .loading(let v, _), .opening(let v): version = v; title = "Updating to Nokto \(v)"; wait.isHidden = true }
    isHidden = title.isEmpty || later == version; setAccessibilityLabel(title); needsDisplay = true
    if !isHidden, was || title != old { if was { appear(scale: true) }; NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: title, .priority: NSAccessibilityPriorityLevel.medium.rawValue]) }
  }
  /// Where the white button goes, in this pop-up.
  func seat(_ b: NSSize) -> NSRect { NSRect(x: 14, y: bounds.height - 14 - b.height, width: b.width, height: b.height) }
  func lay(_ b: NSSize) { let r = seat(b), n = new.wanted, w = wait.wanted; new.frame = NSRect(x: 6, y: 32, width: n.width, height: n.height); wait.frame = NSRect(x: r.maxX + 6, y: r.midY - w.height / 2, width: w.width, height: w.height) }
  override func draw(_ d: NSRect) { T.draw(T.str(title, T.ui(13, medium: true), T.text), NSRect(x: 14, y: 12, width: bounds.width - 28, height: 20)); Head.mark(bounds) }
  override func mouseDown(with e: NSEvent) {}
}

extension Shell {
  func startUpdates(_ u: Updater) {
    updates = u; news.moved = { [weak self] in if let self, let u = updates { showUpdate(u.state) } }; u.changed = { [weak self] in self?.showUpdate($0) }; u.say = { [weak self] in self?.say($0, bad: $1) }
    u.leaving = { [weak self] in if let w = self?.window, let q = w.attachedSheet { w.endSheet(q, returnCode: .cancel) } }; u.start(store.settings.updates)
  }
  private func showUpdate(_ s: Updater.State) {
    let b = updateButton; switch s {
    case .none: b.title = ""
    case .ready(let v): b.title = "Update"; b.enabled = true; b.toolTip = "Nokto \(v) is ready. It downloads and opens again."; b.setAccessibilityLabel("Update to Nokto \(v)")
    case .loading(_, let n): b.title = "Downloading \(n)%"; b.enabled = false
    case .opening: b.title = "Opening the new Nokto"; b.enabled = false }
    b.isHidden = s == .none; news.show(s); place()
  }
  /// Updating closes Nokto for a moment. What still runs would stop, so that is your choice.
  func update() {
    let n = store.settings.projects.reduce(0) { $0 + manager.cards($1).filter { [.working, .needsMe, .queued].contains($0.state) }.count }
    let go = { [weak self] in guard let self else { return }; deck.sure { [weak self] in self?.updates?.install() } }; guard n > 0, let w = window else { return go() }
    let a = NSAlert(); a.messageText = n == 1 ? "An agent is not done yet" : "\(n) agents are not done yet"; a.informativeText = "Updating closes Nokto for a moment and stops them."; a.addButton(withTitle: "Update Anyway"); a.addButton(withTitle: "Later")
    a.beginSheetModal(for: w) { if $0 == .alertFirstButtonReturn { DispatchQueue.main.async(execute: go) } }
  }
}
