import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// lib/ui/desktop_window.dart: the fullscreen button asks here, and every
  /// change is reported back, including the green button and Ctrl+Cmd+F.
  private var windowChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // The game's background runs under a transparent title bar; the app keeps its
    // controls below the window buttons (main.dart, _belowTitleBar).
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.styleMask.insert(.fullSizeContentView)

    let channel = FlutterMethodChannel(
      name: "monkey_fist/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "toggleFullscreen" else { return result(FlutterMethodNotImplemented) }
      self?.toggleFullScreen(nil)
      result(nil)
    }
    windowChannel = channel
    for (name, full) in [(NSWindow.didEnterFullScreenNotification, true), (NSWindow.didExitFullScreenNotification, false)] {
      NotificationCenter.default.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
        self?.windowChannel?.invokeMethod("fullscreen", arguments: full)
      }
    }

    RegisterGeneratedPlugins(registry: flutterViewController)
    MusicStream.register(with: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// The `monkey_fist/music` channel, as ios/Runner/AppDelegate.swift's MusicChannel
/// (MainActivity.kt on Android): plays the synthesized bars, 22.05 kHz mono
/// 16-bit PCM, through AVAudioEngine. A write is answered once the bar before it
/// has played, so one bar plays while the next waits.
final class MusicStream: NSObject {
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let format = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 22050, channels: 1, interleaved: false)!
  private var session = -1
  private var queued = 0
  private var waiting: FlutterResult?
  private static var instance: MusicStream?

  static func register(with messenger: FlutterBinaryMessenger) {
    let stream = MusicStream()
    instance = stream
    FlutterMethodChannel(name: "monkey_fist/music", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in stream.handle(call, result: result) }
  }

  override init() {
    super.init()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["id"] as? Int ?? -1
    switch call.method {
    case "start":
      stop(nil)
      do {
        try engine.start()
        player.volume = Float(args["volume"] as? Double ?? 0.55)
        player.play()
        session = id
        result(nil)
      } catch {
        result(FlutterError(code: "music", message: error.localizedDescription, details: nil))
      }
    case "write":
      write(id, pcm: (args["pcm"] as? FlutterStandardTypedData)?.data, result: result)
    case "volume":
      if id == session { player.volume = Float(args["volume"] as? Double ?? 0) }
      result(nil)
    case "stop":
      stop(id)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func write(_ id: Int, pcm: Data?, result: @escaping FlutterResult) {
    guard id == session, engine.isRunning, let pcm = pcm, pcm.count >= 2,
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count / 2))
    else {
      result(false)
      return
    }
    let frames = pcm.count / 2
    buffer.frameLength = AVAudioFrameCount(frames)
    let out = buffer.floatChannelData![0]
    pcm.withUnsafeBytes { raw in
      for i in 0..<frames {
        out[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768
      }
    }
    queued += 1
    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      DispatchQueue.main.async { self?.played(id) }
    }
    if queued < 2 { result(true) } else { waiting = result }
  }

  private func played(_ id: Int) {
    guard id == session else { return }
    queued -= 1
    if queued < 2, let result = waiting {
      waiting = nil
      result(true)
    }
  }

  private func stop(_ id: Int?) {
    if let id = id, id != session { return }
    session = -1
    queued = 0
    if let result = waiting {
      waiting = nil
      result(false)
    }
    player.stop()
    engine.stop()
  }
}
