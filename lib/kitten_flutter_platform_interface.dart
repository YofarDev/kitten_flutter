import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'kitten_flutter_method_channel.dart';

abstract class KittenFlutterPlatform extends PlatformInterface {
  /// Constructs a KittenFlutterPlatform.
  KittenFlutterPlatform() : super(token: _token);

  static final Object _token = Object();

  static KittenFlutterPlatform _instance = MethodChannelKittenFlutter();

  /// The default instance of [KittenFlutterPlatform] to use.
  ///
  /// Defaults to [MethodChannelKittenFlutter].
  static KittenFlutterPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [KittenFlutterPlatform] when
  /// they register themselves.
  static set instance(KittenFlutterPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
