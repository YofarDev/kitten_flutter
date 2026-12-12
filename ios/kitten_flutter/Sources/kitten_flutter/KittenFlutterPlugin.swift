import Flutter
import UIKit
// The keep-alive C code is its own SwiftPM target; under CocoaPods it is part
// of this pod's module, whose C headers Swift already sees.
#if SWIFT_PACKAGE
import kitten_flutter_keepalive
#endif

public class KittenFlutterPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    // Pulls in the espeak-ng symbols that Dart looks up with
    // DynamicLibrary.process().
    _ = kitten_espeak_keepalive_anchor()
    let channel = FlutterMethodChannel(name: "kitten_flutter", binaryMessenger: registrar.messenger())
    let instance = KittenFlutterPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getPlatformVersion":
      result("iOS " + UIDevice.current.systemVersion)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
