import AppKit
import CryptoKit
import IrbisCore
import WebKit

/// One web page. It exists only while it is open: its memory goes when it closes.
/// It shares nothing with your real browser, and nothing of Irbis is reachable from it.
@MainActor final class Site: NSObject, AgentPage, WKNavigationDelegate, WKUIDelegate {
  private final class Ear: NSObject, WKScriptMessageHandler { weak var site: Site?; func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { MainActor.assumeIsolated { if m.frameInfo.isMainFrame, let d = m.body as? [String: Any] { site?.heard(m.name, d) } } } }
  let view: WKWebView, mine: Bool; private var window: NSWindow?; private let ear = Ear(), content = WKUserContentController(); private static let world = WKContentWorld.world(name: "irbis")
  var places: Set<String> = [], asks: (URL, Bool) async -> Bool = { _, _ in false }, changed: () -> Void = {}
  private(set) var console: [PageLine] = [], steps: [PageStep] = [], problem: String?, loading = false; private var ruled: Set<String>?, refused: String?, loads = 0, watches: [NSKeyValueObservation] = [], closed = false
  private static let scripts: [String] = ["log", "tools"].map { n in Bundle.main.resourceURL.flatMap { try? String(contentsOf: $0.appendingPathComponent("web/\(n).js"), encoding: .utf8) } ?? "" }

  /// Your own page remembers logins to your apps between runs, in a place only Irbis uses. An agent's page forgets everything.
  init(mine m: Bool, store: WKWebsiteDataStore = .nonPersistent()) {
    mine = m; let c = WKWebViewConfiguration(); c.websiteDataStore = store; c.userContentController = content; c.mediaTypesRequiringUserActionForPlayback = .all; c.preferences.javaScriptCanOpenWindowsAutomatically = false; c.preferences.isTextInteractionEnabled = true
    content.addUserScript(WKUserScript(source: Self.scripts[0], injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .page)); content.addUserScript(WKUserScript(source: Self.scripts[1], injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world))
    view = WKWebView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900), configuration: c); super.init(); ear.site = self; content.add(ear, contentWorld: .page, name: "irbisLog"); if m { content.add(ear, contentWorld: Self.world, name: "irbisStep") }
    view.navigationDelegate = self; view.uiDelegate = self; view.allowsBackForwardNavigationGestures = m; view.allowsLinkPreview = false; view.isInspectable = m; view.underPageBackgroundColor = .white; view.setAccessibilityLabel("Web page")
    watches = [view.observe(\.url) { [weak self] _, _ in MainActor.assumeIsolated { self?.steps = []; self?.changed() } }, view.observe(\.title) { [weak self] _, _ in MainActor.assumeIsolated { self?.changed() } }]
    guard !m else { return }
    // An agent's page needs a window to be drawn at all. This one lies outside every screen and is never yours to see.
    let w = NSWindow(contentRect: NSRect(x: -30_000, y: -30_000, width: 1440, height: 900), styleMask: .borderless, backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.ignoresMouseEvents = true; w.isExcludedFromWindowsMenu = true; w.hasShadow = false; w.collectionBehavior = [.transient, .ignoresCycle, .stationary]; w.setAccessibilityElement(false); w.contentView = view; w.orderBack(nil); window = w
  }
  /// Where your own pages of one project keep logins and data. Tests keep nothing.
  static func memory(_ project: String) -> WKWebsiteDataStore {
    #if IRBIS_DRIVER
    return .nonPersistent()
    #else
    return WKWebsiteDataStore(forIdentifier: id(project))
    #endif
  }
  private static func id(_ project: String) -> UUID { let b = Array(SHA256.hash(data: Data(project.utf8))); return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])) }
  static func forget() async throws { for i in await WKWebsiteDataStore.allDataStoreIdentifiers { try await WKWebsiteDataStore.remove(forIdentifier: i) } }
  func close() { guard !closed else { return }; closed = true; watches = []; view.stopLoading(); view.navigationDelegate = nil; view.uiDelegate = nil; content.removeAllScriptMessageHandlers(); content.removeAllUserScripts(); view.removeFromSuperview(); window?.contentView = nil; window?.close(); window = nil }
  var address: URL? { view.url.flatMap { $0.scheme == "about" ? nil : $0 } }
  /// The processes that draw this page, for reporting memory apart from Irbis's own.
  var process: pid_t? { view.responds(to: Selector(("_webProcessIdentifier"))) ? (view.value(forKey: "_webProcessIdentifier") as? NSNumber)?.int32Value : nil }

  private func heard(_ name: String, _ d: [String: Any]) {
    let s = { (k: String) in d[k] as? String }
    if name == "irbisLog" { note(PageLine.Kind(rawValue: s("kind") ?? "") ?? .log, s("text") ?? "", s("source")) }
    else if let c = s("click") { steps.append(PageStep(click: c)) } else if let f = s("field") { if steps.last?.field == f { steps.removeLast() }; steps.append(PageStep(field: f, text: s("text"))) }; if steps.count > 40 { steps.removeFirst() }
  }
  private func note(_ k: PageLine.Kind, _ t: String, _ from: String? = nil) { console.append(PageLine(kind: k, text: t, source: from?.isEmpty == false ? from : nil, url: address?.absoluteString ?? "")); if console.count > 400 { console.removeFirst(100) }; changed() }
  func clearConsole() { console = []; changed() }

  // ---- where it may go ----

  private func fits(_ u: URL) -> Bool { mine && Address.local(u) || places.contains(Address.place(u)) }
  /// For an agent's page every request is held to the allowed places, not only the address. The page cannot reach your other servers.
  private func rules() async {
    guard !mine, ruled != places else { return }; let now = places; var l: [[String: Any]] = ["^https?://", "^wss?://", "^ftp://"].map { ["trigger": ["url-filter": $0], "action": ["type": "block"]] }
    for p in now { for h in p.hasPrefix("localhost:") ? [p, p.replacingOccurrences(of: "localhost", with: "127.0.0.1")] : [p] { for s in ["https?", "wss?"] { l.append(["trigger": ["url-filter": "^\(s)://\(h.replacingOccurrences(of: "[.\\[\\]]", with: "\\\\$0", options: .regularExpression))[/?#:]"], "action": ["type": "ignore-previous-rules"]]) } } }
    // Port 80 and 443 are not written in an address, and another port must not slip through as "host:".
    l = l.map { r in guard var t = r["trigger"] as? [String: Any], let f = t["url-filter"] as? String, f.hasSuffix("[/?#:]") else { return r }; t["url-filter"] = f.replacingOccurrences(of: ":(80|443)\\[", with: "[", options: .regularExpression).replacingOccurrences(of: "[/?#:]", with: "[/?#]"); var r = r; r["trigger"] = t; return r }
    guard let j = try? JSONSerialization.data(withJSONObject: l), let r = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "irbis-\(ObjectIdentifier(self).hashValue)", encodedContentRuleList: String(decoding: j, as: UTF8.self)) else { refused = "Irbis could not limit this page, so it was not opened."; return }
    content.removeAllContentRuleLists(); content.add(r); ruled = now; try? await WKContentRuleListStore.default().removeContentRuleList(forIdentifier: r.identifier)
  }
  func webView(_ w: WKWebView, decidePolicyFor n: WKNavigationAction, preferences p: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
    guard let u = n.request.url else { return (.cancel, p) }; let main = n.targetFrame?.isMainFrame ?? true, s = u.scheme?.lowercased() ?? ""; if u.absoluteString == "about:blank" { return (.allow, p) }; if !main, ["data", "blob", "about"].contains(s) { return (.allow, p) }
    guard ["http", "https"].contains(s), !n.shouldPerformDownload else { refused = "Irbis's browser opens web pages only."; if mine { note(.warn, "Not opened: \(u.absoluteString.prefix(200))") }; return (.cancel, p) }
    if !main { return (.allow, p) }; if !fits(u) { guard await asks(u, false), !closed else { refused = "\(Address.place(u)) is not allowed."; return (.cancel, p) }; places.insert(Address.place(u)) }
    if !mine, !Address.local(u), n.navigationType == .formSubmitted || n.navigationType == .formResubmitted || (n.request.httpMethod ?? "GET") != "GET" { guard await asks(u, true), !closed else { refused = "Sending to \(Address.place(u)) was not allowed."; return (.cancel, p) } }
    await rules(); return (!mine && ruled != places ? .cancel : .allow, p)
  }
  func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse) async -> WKNavigationResponsePolicy {
    if r.isForMainFrame, let h = r.response as? HTTPURLResponse, h.statusCode >= 400 { note(.network, "GET \(h.url?.absoluteString ?? "") \(h.statusCode)") }; if !r.canShowMIMEType { refused = "That is a download, which Irbis's browser does not do."; note(.warn, refused!); return .cancel }; return .allow
  }
  func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { loading = true; problem = nil; changed() }
  func webView(_ w: WKWebView, didCommit n: WKNavigation!) { steps = []; changed() }
  func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loading = false; loads += 1; changed() }
  func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { failed(e) }; func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { failed(e) }
  private func failed(_ e: Error) { let e = e as NSError; loading = false; loads += 1; if e.code == NSURLErrorCancelled || e.code == 102 { return changed() }; problem = e.code == NSURLErrorCannotConnectToHost ? "Nothing answers at this address. Is the server running?" : e.localizedDescription; note(.network, problem!) }
  func webViewWebContentProcessDidTerminate(_ w: WKWebView) { loading = false; problem = "This page used too much memory or crashed. Reload to try again."; note(.error, problem!) }
  /// Links that want a new window open here.
  func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for n: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? { if n.request.url != nil { w.load(n.request) }; return nil }
  /// Certificates made for local development are fine on this Mac, and nowhere else.
  func webView(_ w: WKWebView, respondTo c: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) { if Address.local(c.protectionSpace.host), let t = c.protectionSpace.serverTrust { return (.useCredential, URLCredential(trust: t)) }; return (.performDefaultHandling, nil) }
  func webView(_ w: WKWebView, decideMediaCapturePermissionsFor o: WKSecurityOrigin, initiatedBy f: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }
  private func box(_ m: String, _ no: Bool) async -> Bool { guard mine, let w = view.window else { note(.log, "The page asked: \(m)"); return !no }; let a = NSAlert(); a.messageText = "The page says"; a.informativeText = String(m.prefix(1000)); a.addButton(withTitle: "OK"); if no { a.addButton(withTitle: "Cancel") }; return await a.beginSheetModal(for: w) == .alertFirstButtonReturn }
  func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo) async { _ = await box(m, false) }
  func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo) async -> Bool { await box(m, true) }

  // ---- using it ----

  func load(_ u: URL) { console = []; refused = nil; problem = nil; view.load(URLRequest(url: u, cachePolicy: .reloadRevalidatingCacheData)) }
  @discardableResult func js(_ body: String, _ args: [String: Any] = [:]) async throws -> Any? {
    do { return try await view.callAsyncJavaScript(body, arguments: args, in: nil, contentWorld: Self.world) }
    catch { let e = error as NSError; throw Problem((e.userInfo["WKJavaScriptExceptionMessage"] as? String).map { $0.replacingOccurrences(of: "^Error: ", with: "", options: .regularExpression) } ?? "The page did not answer.") }
  }
  /// Until the page is loaded and has stopped changing.
  private func settle(_ n: Int? = nil) async throws {
    let end = Date().addingTimeInterval(20); if let n { while loads == n, refused == nil, Date() < end, !closed { try await Task.sleep(nanoseconds: 25_000_000) } } else { try await Task.sleep(nanoseconds: 60_000_000) }; while loading, refused == nil, Date() < end, !closed { try await Task.sleep(nanoseconds: 25_000_000) }
    if closed { throw Problem("The page was closed.") }; if let r = refused { refused = nil; throw Problem(r) }; if let p = problem { throw Problem(p) }; _ = try? await js("await nk.calm()")
  }
  private func summary(_ did: String = "") -> String { let bad = console.filter(\.bad).count; return did + "\"\(view.title ?? "")\" at \(address?.absoluteString ?? "no page")" + (bad == 0 ? "" : "\n\(bad) error\(bad == 1 ? "" : "s") in the console. See: irbis browser console") }
  func open(_ u: URL) async throws -> String { await rules(); let n = loads; load(u); try await settle(n); return summary() }
  func reload() async throws -> String { let n = loads; console = []; refused = nil; problem = nil; view.reload(); try await settle(n); return summary() }
  func back() async throws -> String { guard view.canGoBack else { throw Problem("There is no page before this one.") }; view.goBack(); try await settle(); return summary() }
  /// On a real site a press or typed text can order, send or delete something, so each one needs your yes.
  private func careful(_ s: String, typing: Bool) async throws { guard !mine, let u = address, !Address.local(u) else { return }; if !typing, try await js("return nk.real(nk.find(s))", ["s": s]) as? Bool == true { return }; guard await asks(u, true) else { throw Problem("The user did not allow this on \(Address.place(u)).") } }
  func click(_ s: String) async throws -> String { refused = nil; try await careful(s, typing: false); let l = try await js("const e = nk.find(s), t = nk.tell(e); nk.click(e); return t.tag + ' \"' + t.label + '\"'", ["s": s]) as? String ?? s; try await settle(); return summary("Clicked \(l). ") }
  func type(_ s: String, _ t: String, enter: Bool) async throws -> String { refused = nil; try await careful(s, typing: true); try await js("nk.type(nk.find(s), t, enter)", ["s": s, "t": t, "enter": enter]); try await settle(); return summary("Typed. ") }
  func scroll(_ to: String) async throws -> String {
    try await js("const m = { down: innerHeight * 0.8, up: -innerHeight * 0.8 }; if (to in m) scrollBy({ top: m[to], behavior: 'instant' }); else if (to === 'top' || to === 'bottom') scrollTo({ top: to === 'top' ? 0 : document.documentElement.scrollHeight, behavior: 'instant' }); else nk.near(nk.find(to))", ["to": to]); try await settle()
    return "At \(try await js("return Math.round(scrollY) + ' of ' + Math.max(0, document.documentElement.scrollHeight - innerHeight)") as? String ?? "") points down."
  }
  func wait(_ s: String) async throws -> String {
    if let ms = Int(s) { try await Task.sleep(nanoseconds: UInt64(min(max(ms, 0), 30_000)) * 1_000_000); return "Waited \(min(max(ms, 0), 30_000)) milliseconds." }
    let end = Date().addingTimeInterval(20); while Date() < end, !closed { if (try? await js("nk.find(s); return true", ["s": s])) as? Bool == true { return "It is there." }; try await Task.sleep(nanoseconds: 150_000_000) }; throw Problem("Waited 20 seconds. \(s) did not appear.")
  }
  func words() async throws -> String? { try await js("return nk.words()") as? String }
  func read(_ s: String?) async throws -> String { let t = try await js("return nk.read(w)", ["w": s ?? NSNull()]) as? String ?? ""; return "\(summary())\nPage size \(Int(view.bounds.width)) by \(Int(view.bounds.height))\n\n\(t)" }
  func size(_ w: Int, _ h: Int) { guard !mine else { return }; window?.setContentSize(NSSize(width: w, height: h)); view.frame = NSRect(x: 0, y: 0, width: w, height: h) }
  func replay(_ s: [PageStep], scroll: Int) async throws {
    for x in s { if let c = x.click { try? await { _ = try await click(c) }() } else if let f = x.field { try? await { _ = try await type(f, x.text ?? "", enter: false) }() } }; if scroll > 0 { try await js("scrollTo({ top: y, behavior: 'instant' })", ["y": scroll]) }; try await settle()
  }
  /// The whole visible page, or one element with a little room around it.
  func picture(_ s: String?) async throws -> Data {
    let c = WKSnapshotConfiguration(); c.afterScreenUpdates = true
    if let s { guard let r = try await js("const e = nk.find(s); nk.near(e); await nk.calm(); return nk.box(e)", ["s": s]) as? [NSNumber], r.count == 4 else { throw Problem("That element has no place on the page.") }; let v = crop(r.map(\.doubleValue)); guard v.width >= 1, v.height >= 1 else { throw Problem("That element is not visible.") }; c.rect = v }
    return try await shot(c)
  }
  private func crop(_ r: [Double]) -> NSRect { let z = view.pageZoom; return NSRect(x: r[0] * z, y: r[1] * z, width: r[2] * z, height: r[3] * z).insetBy(dx: -16, dy: -16).intersection(view.bounds).integral }
  private func shot(_ c: WKSnapshotConfiguration) async throws -> Data { guard let i = try? await view.takeSnapshot(configuration: c), let g = i.cgImage(forProposedRect: nil, context: nil, hints: nil), let d = NSBitmapImageRep(cgImage: g).representation(using: .png, properties: [:]) else { throw Problem("macOS gave no picture of the page.") }; return d }

  // ---- pointing ----

  /// What you point at, with the place it has in this view.
  private func item(_ d: [String: Any]) -> (Item, NSRect)? {
    guard let s = d["selector"] as? String, let r = (d["rect"] as? [NSNumber])?.map(\.doubleValue), r.count == 4 else { return nil }; let z = view.pageZoom, tag = d["tag"] as? String ?? "", l = d["label"] as? String ?? ""
    var i = Item(kind: .element, label: l.isEmpty ? "<\(tag)>" : "<\(tag)> \(l.prefix(60))", text: d["text"] as? String ?? ""); i.selector = s; i.html = d["html"] as? String; i.styles = d["styles"] as? String; i.url = address?.absoluteString; i.size = [Int((view.bounds.width / z).rounded()), Int((view.bounds.height / z).rounded())]; i.steps = steps.isEmpty ? nil : steps
    return (i, NSRect(x: r[0] * z, y: r[1] * z, width: r[2] * z, height: r[3] * z).intersection(view.bounds))
  }
  func at(_ p: NSPoint) async -> (Item, NSRect)? { let z = view.pageZoom; guard let d = try? await js("return nk.at(x, y)", ["x": p.x / z, "y": p.y / z]) as? [String: Any] else { return nil }; return item(d) }
  func all() async -> [(Item, NSRect)] { ((try? await js("return nk.all()")) as? [[String: Any]] ?? []).compactMap(item) }
  func item(_ l: PageLine) -> Item { var i = Item(kind: .console, label: String(l.text.components(separatedBy: "\n")[0].prefix(100)), text: l.text, path: l.source); i.url = l.url.isEmpty ? address?.absoluteString : l.url; i.steps = steps.isEmpty ? nil : steps; let z = view.pageZoom; i.size = [Int(view.bounds.width / z), Int(view.bounds.height / z)]; return i }
  /// The scroll position and a picture cut to the element, as it looks right now.
  func finish(_ i: Item) async -> Item {
    var i = i; i.scroll = (try? await js("return Math.round(scrollY)") as? NSNumber)?.intValue; guard i.kind == .element, let s = i.selector, let r = try? await js("return nk.box(nk.find(s))", ["s": s]) as? [NSNumber], r.count == 4 else { return i }
    let c = WKSnapshotConfiguration(); c.rect = crop(r.map(\.doubleValue)); guard c.rect.width >= 1, c.rect.height >= 1, let d = try? await shot(c) else { return i }; let f = NSTemporaryDirectory() + "irbis-\(UUID().uuidString).png"; if (try? d.write(to: URL(fileURLWithPath: f))) != nil { i.image = f }; return i
  }
}
