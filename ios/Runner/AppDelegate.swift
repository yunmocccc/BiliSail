import AVFoundation
import Flutter
import MediaPlayer
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private lazy var downloads = BackgroundDownloads()
  private var downloadPhotos: DownloadPhotosHandler?
  private var deviceOrientation: DeviceOrientationHandler?
  private var liveNetworkChannel: FlutterMethodChannel?
  private var appIconChannel: FlutterMethodChannel?
  private var windowBrightnessChannel: FlutterMethodChannel?
  private var systemVolumeChannel: FlutterMethodChannel?
  private var screenWakeChannel: FlutterMethodChannel?
  private var volumeView: MPVolumeView?
  private var volumeSlider: UISlider?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                            completionHandler: @escaping () -> Void) {
    if identifier == BackgroundDownloads.identifier {
      downloads.handleEvents(completion: completionHandler)
    } else {
      super.application(application, handleEventsForBackgroundURLSession: identifier, completionHandler: completionHandler)
    }
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    downloads.attach(to: engineBridge.applicationRegistrar.messenger())
    downloadPhotos = DownloadPhotosHandler(messenger: engineBridge.applicationRegistrar.messenger())
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(name: "bilisail/app_icon", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { call, result in
      let application = UIApplication.shared
      if call.method == "getIcon" {
        result(application.alternateIconName == "BilibiliIcon" ? "bilibili" : "bilisail")
      } else if call.method == "setIcon" {
        guard let arguments = call.arguments as? [String: Any],
              let icon = arguments["icon"] as? String,
              icon == "bilisail" || icon == "bilibili" else {
          result(FlutterError(code: "invalid_icon", message: "Unknown application icon.", details: nil))
          return
        }
        let name: String? = icon == "bilibili" ? "BilibiliIcon" : nil
        if application.alternateIconName == name { result(nil); return }
        guard application.supportsAlternateIcons else {
          result(FlutterError(code: "unsupported", message: "Alternate icons are unavailable.", details: nil))
          return
        }
        application.setAlternateIconName(name) { error in
          DispatchQueue.main.async {
            if error != nil {
              result(FlutterError(code: "icon_change_failed", message: "Cannot change the application icon.", details: nil))
            } else { result(nil) }
          }
        }
      } else { result(FlutterMethodNotImplemented) }
    }
    let network = FlutterMethodChannel(name: "dev.bilisail/live_network", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    network.setMethodCallHandler { call, result in
      guard call.method == "preferOriginal" else { result(FlutterMethodNotImplemented); return }
      let monitor = NWPathMonitor()
      var completed = false
      func finish(_ preferOriginal: Bool) {
        guard !completed else { return }
        completed = true
        monitor.pathUpdateHandler = nil
        monitor.cancel()
        result(preferOriginal)
      }
      monitor.pathUpdateHandler = { path in finish(path.usesInterfaceType(.wifi)) }
      monitor.start(queue: .main)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { finish(true) }
    }
    liveNetworkChannel = network
    appIconChannel = channel
    deviceOrientation = DeviceOrientationHandler(messenger: engineBridge.applicationRegistrar.messenger())

    let brightness = FlutterMethodChannel(
      name: "bilisail/window_brightness",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    brightness.setMethodCallHandler { call, result in
      DispatchQueue.main.async {
        switch call.method {
        case "get":
          let current = UIScreen.main.brightness
          result(Double(current))
        case "set":
          guard let arguments = call.arguments as? [String: Any],
                let value = arguments["value"] as? NSNumber else {
            result(FlutterError(code: "invalid_value", message: "Missing brightness value.", details: nil))
            return
          }
          let level = max(CGFloat(0), min(CGFloat(1), CGFloat(truncating: value)))
          UIScreen.main.brightness = level
          result(nil)
        case "reset":
          // Brightness is a system setting on iPad; never undo it on exit.
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    windowBrightnessChannel = brightness

    let volume = FlutterMethodChannel(
      name: "bilisail/system_volume",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    volume.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.main.async {
        switch call.method {
        case "get":
          result(Double(AVAudioSession.sharedInstance().outputVolume))
        case "set":
          guard let arguments = call.arguments as? [String: Any],
                let value = arguments["value"] as? NSNumber else {
            result(FlutterError(code: "invalid_value", message: "Missing volume value.", details: nil))
            return
          }
          guard let slider = self.systemVolumeSlider() else {
            result(FlutterError(code: "volume_unavailable", message: "System volume control is unavailable.", details: nil))
            return
          }
          let level = max(Float(0), min(Float(1), value.floatValue))
          slider.setValue(level, animated: false)
          slider.sendActions(for: .valueChanged)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    systemVolumeChannel = volume

    let screenWake = FlutterMethodChannel(
      name: "bilisail/screen_wake",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    screenWake.setMethodCallHandler { call, result in
      DispatchQueue.main.async {
        guard call.method == "set" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let arguments = call.arguments as? [String: Any] else {
          result(FlutterError(code: "invalid_value", message: "Missing screen wake value.", details: nil))
          return
        }
        let enabled: Bool
        if let value = arguments["enabled"] as? Bool {
          enabled = value
        } else if let value = arguments["enabled"] as? NSNumber {
          enabled = value.boolValue
        } else {
          result(FlutterError(code: "invalid_value", message: "Missing screen wake value.", details: nil))
          return
        }
        UIApplication.shared.isIdleTimerDisabled = enabled
        result(nil)
      }
    }
    screenWakeChannel = screenWake
  }

  private func systemVolumeSlider() -> UISlider? {
    if let slider = volumeSlider, slider.window != nil { return slider }
    guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
          let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first else {
      return nil
    }
    let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
    view.showsVolumeSlider = true
    view.alpha = 0.01
    window.addSubview(view)
    view.layoutIfNeeded()
    volumeView = view
    volumeSlider = findVolumeSlider(in: view)
    return volumeSlider
  }

  private func findVolumeSlider(in view: UIView) -> UISlider? {
    if let slider = view as? UISlider { return slider }
    for child in view.subviews {
      if let slider = findVolumeSlider(in: child) { return slider }
    }
    return nil
  }
}
