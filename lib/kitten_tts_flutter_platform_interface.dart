import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'kitten_tts_flutter_method_channel.dart';

abstract class KittenTtsFlutterPlatform extends PlatformInterface {
  /// Constructs a KittenTtsFlutterPlatform.
  KittenTtsFlutterPlatform() : super(token: _token);

  static final Object _token = Object();

  static KittenTtsFlutterPlatform _instance = MethodChannelKittenTtsFlutter();

  /// The default instance of [KittenTtsFlutterPlatform] to use.
  ///
  /// Defaults to [MethodChannelKittenTtsFlutter].
  static KittenTtsFlutterPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [KittenTtsFlutterPlatform] when
  /// they register themselves.
  static set instance(KittenTtsFlutterPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
