import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Picture {
  /// The picture alone, at most 2000 pixels wide or tall, without place, time or camera.
  static func clean(_ d: Data) -> Data? {
    guard let s = CGImageSourceCreateWithData(d as CFData, nil), let t = CGImageSourceGetType(s) as String?, ["public.jpeg", "public.png", "public.heic"].contains(t), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0, w <= 20_000, h <= 20_000, w * h <= 120_000_000,
      let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2000] as CFDictionary) else { return nil }
    let o = NSMutableData(); guard let x = CGImageDestinationCreateWithData(o, UTType.png.identifier as CFString, 1, nil) else { return nil }; CGImageDestinationAddImage(x, i, nil); return CGImageDestinationFinalize(x) ? o as Data : nil
  }
  /// The same as a small JPEG for the way to your phone.
  static func small(_ file: String) -> Data? {
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: file) as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary) else { return nil }
    let o = NSMutableData(); guard let x = CGImageDestinationCreateWithData(o, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }; CGImageDestinationAddImage(x, i, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary); return CGImageDestinationFinalize(x) ? o as Data : nil
  }
}
