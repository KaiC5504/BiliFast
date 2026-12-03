import Flutter
import UIKit

/// 液态玻璃底栏's glass for Dart's GlassBarSurface: a capsule of the system's glass that the bar's row is drawn over.
enum GlassBarView {
  static let viewType = "bilifast/glass_bar"

  static func register(with registrar: FlutterPluginRegistrar) {
    // Touchless, and IgnorePointer in Dart: nothing to block, and no delaying recognizer over the bar's row.
    registrar.register(GlassBarFactory(), withId: viewType,
                       gestureRecognizersBlockingPolicy: FlutterPlatformViewGestureRecognizersBlockingPolicyDoNotBlockGesture)
  }
}

final class GlassBarFactory: NSObject, FlutterPlatformViewFactory {
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    let params = args as? [String: Any]
    let inset = CGFloat((params?["inset"] as? NSNumber)?.doubleValue ?? 0)
    let host: GlassBarHostView = MainActor.assumeIsolated { GlassBarHostView(frame: frame, inset: inset) }
    return GlassBarPlatformView(host: host)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }
}

final class GlassBarPlatformView: NSObject, FlutterPlatformView {
  private let host: GlassBarHostView

  init(host: GlassBarHostView) {
    self.host = host
    super.init()
  }

  func view() -> UIView {
    host
  }
}

/// The capsule sits `inset` inside the view on every side: UIKit draws the glass's rim a little outside it, and
/// Flutter clips a platform view to its bounds. It sets no interface style, so it follows the window's (深色模式).
final class GlassBarHostView: UIView {
  private let glass: UIVisualEffectView
  private let inset: CGFloat

  init(frame: CGRect, inset: CGFloat) {
    glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
    self.inset = max(inset, 0)
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
    clipsToBounds = false
    isUserInteractionEnabled = false
    glass.isUserInteractionEnabled = false
    glass.cornerConfiguration = .capsule()
    addSubview(glass)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override func layoutSubviews() {
    super.layoutSubviews()
    // The first layout can come at a zero size, smaller than the insets.
    glass.frame = CGRect(x: bounds.minX + inset, y: bounds.minY + inset,
                         width: max(bounds.width - 2 * inset, 0), height: max(bounds.height - 2 * inset, 0))
  }
}
