import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "blackbox/device", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    let queue = DispatchQueue(label: "blackbox.media", qos: .userInitiated)
    channel.setMethodCallHandler { call, result in
      if call.method == "settings" {
        if let url = URL(string: UIApplication.openSettingsURLString) {
          UIApplication.shared.open(url)
        }
        result(nil)
        return
      }
      queue.async {
        do {
          let value: Any
          switch call.method {
          case "freeBytes":
            var folder = URL(fileURLWithPath: call.arguments as! String, isDirectory: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            let info = try FileManager.default.attributesOfFileSystem(forPath: folder.path)
            value = info[.systemFreeSize] as? NSNumber ?? 0
          case "profiles":
            value = Self.profiles(id: call.arguments as! String)
          case "thumbnail":
            value = try Self.thumbnail(path: call.arguments as! String)
          default:
            DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
            return
          }
          DispatchQueue.main.async { result(value) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: call.method, message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  private static func profiles(id: String) -> [String] {
    guard let device = AVCaptureDevice(uniqueID: id) else { return [] }
    func supports(_ width: Int32, _ height: Int32, _ rate: Double) -> Bool {
      device.formats.contains { format in
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return size.width == width && size.height == height
          && format.videoSupportedFrameRateRanges.contains {
            $0.minFrameRate <= rate && $0.maxFrameRate >= rate
          }
      }
    }
    var modes: [String] = []
    if supports(1280, 720, 30) { modes.append("hd30") }
    if supports(1920, 1080, 30) { modes.append("fhd30") }
    if supports(1920, 1080, 60) { modes.append("fhd60") }
    return modes
  }

  private static func thumbnail(path: String) throws -> [String: Any] {
    let asset = AVURLAsset(url: URL(fileURLWithPath: path))
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 480, height: 320)
    let frame = try generator.copyCGImage(at: .zero, actualTime: nil)
    guard let data = UIImage(cgImage: frame).jpegData(compressionQuality: 0.82) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let seconds = asset.duration.seconds
    return ["bytes": FlutterStandardTypedData(bytes: data),
            "ms": seconds.isFinite ? Int(seconds * 1000) : 0]
  }
}
