import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    let controller = window!.rootViewController as! FlutterViewController
    let channel = FlutterMethodChannel(name: "panel/frames", binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "sample", let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let data = try AppDelegate.extract(path)
          DispatchQueue.main.async { result(data) }
        } catch {
          DispatchQueue.main.async { result(FlutterError(code: "decode", message: "无法读取此视频", details: nil)) }
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private static func extract(_ path: String) throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let seconds = asset.duration.seconds
    guard seconds.isFinite, seconds >= 1 else { throw CocoaError(.fileReadCorruptFile) }
    let duration = min(seconds, 10.0)
    let count = Int(ceil(duration * (duration <= 4 ? 10 : 6)))
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 1080, height: 1080)
    generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 40)
    generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 40)
    var frames = [FlutterStandardTypedData]()
    for i in 0..<count {
      try autoreleasepool {
        let t = CMTime(seconds: (Double(i) + 0.3) * duration / Double(count), preferredTimescale: 600)
        let image = try generator.copyCGImage(at: t, actualTime: nil)
        guard let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.92) else {
          throw CocoaError(.fileReadCorruptFile)
        }
        frames.append(FlutterStandardTypedData(bytes: jpeg))
      }
    }
    return ["ms": Int(duration * 1000), "frames": frames]
  }
}
