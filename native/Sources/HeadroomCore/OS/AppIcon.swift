import CoreGraphics
import Foundation
import ImageIO

@objc private protocol AppKitCalls {
  @objc(sharedWorkspace) static func shared() -> AnyObject
  @objc(iconForFile:) func icon(_ path: String) -> AnyObject
  @objc(graphicsContextWithCGContext:flipped:) static func context(_ c: CGContext, flipped: Bool) -> AnyObject
  @objc(setCurrentContext:) static func use(_ c: AnyObject?)
  @objc(drawInRect:) func draw(_ r: CGRect)
}

enum AppIcon {
  static let PX = 32

  private static func type(_ name: String) -> AppKitCalls.Type? { NSClassFromString(name).map { unsafeBitCast($0, to: AppKitCalls.Type.self) } }
  private static func calls(_ o: AnyObject) -> AppKitCalls { unsafeBitCast(o, to: AppKitCalls.self) }

  static func png(_ app: String, _ px: Int = PX) -> [UInt8]? {
    var dir: ObjCBool = false
    guard app.hasPrefix("/"), app.hasSuffix(".app"), !app.components(separatedBy: "/").contains(".."), FileManager.default.fileExists(atPath: app, isDirectory: &dir), dir.boolValue else { return nil }
    guard dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY) != nil, let workspace = type("NSWorkspace"), let context = type("NSGraphicsContext"),
      let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.use(context.context(ctx, flipped: false))
    calls(calls(workspace.shared()).icon(app)).draw(CGRect(x: 0, y: 0, width: px, height: px))
    context.use(nil)
    let out = NSMutableData()
    guard let img = ctx.makeImage(), let to = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(to, img, nil)
    return CGImageDestinationFinalize(to) ? [UInt8](out as Data) : nil
  }
}
