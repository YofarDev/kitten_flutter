import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'kitten_flutter_platform_interface.dart';

/// An implementation of [KittenFlutterPlatform] that uses method channels.
class MethodChannelKittenFlutter extends KittenFlutterPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('kitten_flutter');

  @override
  Future<String?> getPlatformVersion() async {
    final version =
        await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
