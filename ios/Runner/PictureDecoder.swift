import Flutter
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// Apple's decoder for the pictures Flutter's engine can't read (lib/shared/ios/picture_api.g.dart): Pigeon's
/// PictureHostApi (PictureApi.g.swift).
enum PictureDecoder {
  static func register(with messenger: FlutterBinaryMessenger) {
    PictureHostApiSetup.setUp(binaryMessenger: messenger, api: PictureHostApiImpl())
  }

  struct Pixels: Sendable {
    let bytes: Data
    let width: Int
    let height: Int
    let rowBytes: Int
    let ms: Double
  }

  /// ImageIO's thumbnail path decodes straight to the target size, so a 1920×1080 cover is never held whole.
  static func decodeCover(_ encoded: Data, boxWidth: Int, boxHeight: Int) -> Pixels? {
    let start = DispatchTime.now().uptimeNanoseconds
    let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
    guard let source = CGImageSourceCreateWithData(encoded as CFData, sourceOptions as CFDictionary),
          CGImageSourceGetCount(source) > 0,
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let pixelWidth = (properties[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue,
          let pixelHeight = (properties[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue,
          pixelWidth > 0, pixelHeight > 0 else {
      return nil
    }
    let orientation = (properties[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
    let turned = (5...8).contains(orientation)
    let width = Double(turned ? pixelHeight : pixelWidth)
    let height = Double(turned ? pixelWidth : pixelHeight)

    var scale = 1.0
    if boxWidth > 0, boxHeight > 0 {
      scale = min(1, max(Double(boxWidth) / width, Double(boxHeight) / height))
    }
    let maxPixelSize = max(1, Int((max(width, height) * scale).rounded(.up)))

    let thumbnailOptions: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
      return nil
    }
    let outWidth = image.width
    let outHeight = image.height
    guard outWidth > 0, outHeight > 0,
          let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil,
            width: outWidth,
            height: outHeight,
            bitsPerComponent: 8,
            // Tight rows: Dart hands rowBytes on, but no padding leaves nothing for the engine's upload to misread.
            bytesPerRow: outWidth * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
          ) else {
      return nil
    }
    // Copy, not source-over: the context's memory isn't promised to start clear, and a cover may have alpha.
    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))

    let rowBytes = context.bytesPerRow
    let bytes: Data? = withExtendedLifetime(context) {
      guard let base = context.data else { return nil }
      return Data(bytes: base, count: rowBytes * outHeight)
    }
    guard let bytes else { return nil }
    let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    return Pixels(bytes: bytes, width: outWidth, height: outHeight, rowBytes: rowBytes, ms: ms)
  }

  /// The file itself becomes the asset, so its bytes stay as they are and a GIF keeps moving. Nil once it is there,
  /// else the error's domain and code.
  static func addToPhotos(_ file: URL) async -> String? {
    do {
      try await PHPhotoLibrary.shared().performChanges {
        PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: file, options: nil)
      }
      return nil
    } catch {
      let failure = error as NSError
      return "\(failure.domain) \(failure.code)"
    }
  }

  /// A WebP's or AVIF's copy in the temporary folder that Photos takes: PNG with alpha, else JPEG. Nil for the formats
  /// Photos always takes, which it refused for another reason.
  static func convertedForPhotos(_ file: URL) -> URL? {
    let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
    guard let source = CGImageSourceCreateWithURL(file as CFURL, sourceOptions as CFDictionary),
          let type = CGImageSourceGetType(source) as String?,
          ![UTType.jpeg, .png, .gif, .heic].contains(where: { $0.identifier == type }) else {
      return nil
    }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
    let hasAlpha = (properties?[kCGImagePropertyHasAlpha as String] as? NSNumber)?.boolValue ?? false
    let target: UTType = hasAlpha ? .png : .jpeg
    let copy = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(hasAlpha ? "png" : "jpg")
    guard let destination = CGImageDestinationCreateWithURL(
      copy as CFURL, target.identifier as CFString, 1, nil
    ) else {
      return nil
    }
    let quality: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.95]
    CGImageDestinationAddImageFromSource(destination, source, 0, quality as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      try? FileManager.default.removeItem(at: copy)
      return nil
    }
    return copy
  }
}

final class PictureHostApiImpl: PictureHostApi {
  func mayAddToPhotos() async throws -> Bool {
    await FrameCapture.photosRefusal() == nil
  }

  func saveToPhotos(path: String) async throws -> PictureSaved {
    let file = URL(fileURLWithPath: path)
    guard let refusal = await PictureDecoder.addToPhotos(file) else {
      return PictureSaved(saved: true, converted: false, errors: [])
    }
    let converted = await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(returning: PictureDecoder.convertedForPhotos(file))
      }
    }
    guard let converted else { return PictureSaved(saved: false, converted: false, errors: [refusal]) }
    let failure = await PictureDecoder.addToPhotos(converted)
    try? FileManager.default.removeItem(at: converted)
    return PictureSaved(saved: failure == nil, converted: true, errors: [refusal, failure].compactMap { $0 })
  }

  func decodeCover(data: FlutterStandardTypedData, boxWidth: Int64, boxHeight: Int64) async throws -> DecodedPicture? {
    let encoded = data.data
    let width = Int(boxWidth)
    let height = Int(boxHeight)
    // Pigeon calls in on the main actor; several covers decode at once on GCD's pool instead.
    let pixels = await withCheckedContinuation { (continuation: CheckedContinuation<PictureDecoder.Pixels?, Never>) in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(returning: PictureDecoder.decodeCover(encoded, boxWidth: width, boxHeight: height))
      }
    }
    guard let pixels else { return nil }
    return DecodedPicture(
      pixels: FlutterStandardTypedData(bytes: pixels.bytes),
      width: Int64(pixels.width),
      height: Int64(pixels.height),
      rowBytes: Int64(pixels.rowBytes),
      decodeMs: pixels.ms
    )
  }
}
