import Flutter
import UIKit

/// 液态玻璃底栏's glass for Dart's GlassBarSurface: a capsule of the system's glass that the bar's row is drawn over.
enum GlassBarView {
  static let viewType = "bilifast/glass_bar"

  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(GlassBarFactory(), withId: viewType,
                       gestureRecognizersBlockingPolicy: FlutterPlatformViewGestureRecognizersBlockingPolicyDoNotBlockGesture)
  }
}

final class GlassBarFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    let host: UIView = MainActor.assumeIsolated { UIView(frame: frame) }
    return GlassBarPlatformView(host: host)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class GlassBarPlatformView: NSObject, FlutterPlatformView {
  private let host: UIView

  init(host: UIView) {
    self.host = host
    super.init()
  }

  func view() -> UIView {
    host
  }
}
