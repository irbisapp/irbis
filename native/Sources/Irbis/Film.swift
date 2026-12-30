// Only in the test build: ./build.sh driver. The app you use has none of this. ReleaseTests checks that.
#if IRBIS_DRIVER
import AppKit
import AVFoundation
import ScreenCaptureKit

/// Films its own window over a picture, 60 times a second at full resolution. macOS lets an app film its own windows, and only those, without asking you.
final class Film: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
  private let out: String, writer: AVAssetWriter, input: AVAssetWriterInput; private var stream: SCStream?, first: (() -> Void)?, last: CVPixelBuffer?, got = 0, lost = 0; private let queue = DispatchQueue(label: "irbis.film"); @MainActor private static var wall: NSWindow?
  private init(_ o: String, _ w: Int, _ h: Int) throws {
    out = o; try? FileManager.default.removeItem(atPath: o); writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: o), fileType: .mov)
    input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.proRes422HQ, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]]); input.expectsMediaDataInRealTime = true; writer.add(input); super.init(); writer.startWriting()
  }
  /// `first` is called once the first picture is there. `edge` is how much of the picture behind the window is in the film.
  @MainActor static func start(_ w: NSWindow, _ o: String, wall: String, edge: CGFloat, _ first: @escaping () -> Void) async throws -> Film {
    guard #available(macOS 14.4, *) else { throw NSError(domain: "film", code: 2, userInfo: [NSLocalizedDescriptionKey: "needs macOS 14.4"]) }; let n = w.screen!, b = NSWindow(contentRect: n.frame, styleMask: .borderless, backing: .buffered, defer: false); b.isReleasedWhenClosed = false; b.hasShadow = false; b.ignoresMouseEvents = true; let v = NSView(); v.wantsLayer = true; v.layer!.contents = NSImage(contentsOfFile: wall)?.cgImage(forProposedRect: nil, context: nil, hints: nil); v.layer!.contentsGravity = .resizeAspectFill; b.contentView = v; b.setFrame(n.frame, display: true); b.level = w.level; b.order(.below, relativeTo: w.windowNumber); Self.wall = b
    // A change nobody can see keeps the pictures coming at an even pace.
    let dot = CALayer(); dot.frame = CGRect(x: 0, y: 0, width: 2, height: 2); dot.backgroundColor = NSColor.gray.cgColor; v.layer!.addSublayer(dot); let k = CABasicAnimation(keyPath: "opacity"); k.fromValue = 0.0; k.toValue = 0.12; k.duration = 0.4; k.autoreverses = true; k.repeatCount = .infinity; dot.add(k, forKey: "k"); try await Task.sleep(nanoseconds: 700_000_000)
    let all = try await SCShareableContent.currentProcess, two = all.windows.filter { [CGWindowID(b.windowNumber), CGWindowID(w.windowNumber)].contains($0.windowID) }; guard two.count == 2, let id = n.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32, let d = all.displays.first(where: { $0.displayID == id }) else { throw NSError(domain: "film", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(two.count) windows, \(all.displays.count) displays"]) }
    let box = NSRect(x: w.frame.minX - n.frame.minX, y: n.frame.maxY - w.frame.maxY, width: w.frame.width, height: w.frame.height).insetBy(dx: -edge, dy: -edge), c = SCStreamConfiguration(); c.sourceRect = box; c.width = Int(box.width * 2); c.height = Int(box.height * 2); c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.showsCursor = false; c.colorSpaceName = CGColorSpace.sRGB; c.captureResolution = .best; c.queueDepth = 8; c.pixelFormat = kCVPixelFormatType_32BGRA
    let f = try Film(o, c.width, c.height); f.first = first; let s = SCStream(filter: SCContentFilter(display: d, including: two), configuration: c, delegate: f); try s.addStreamOutput(f, type: .screen, sampleHandlerQueue: f.queue); f.stream = s; try await s.startCapture(); return f
  }
  func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
    guard let a = (CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first, a[.status] as? Int == SCFrameStatus.complete.rawValue else { return }; got += 1; if let f = first { first = nil; writer.startSession(atSourceTime: b.presentationTimeStamp); DispatchQueue.main.async(execute: f) }
    if input.isReadyForMoreMediaData { if !input.append(b) { lost += 1000 } } else { lost += 1 }
    last = b.imageBuffer
  }
  /// Saves what was on screen last. Nothing new comes while nothing moves.
  func picture(_ to: String) { queue.async { if let q = self.last { try? CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: q), to: URL(fileURLWithPath: to), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) } } }
  func stop() async -> [String: Any] { try? await stream?.stopCapture(); queue.sync {}; input.markAsFinished(); await writer.finishWriting(); return ["film": out, "pictures": got, "lost": lost, "fine": writer.status == .completed] }
}
#endif
