import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'kitten_tts_flutter_platform_interface.dart';

/// An implementation of [KittenTtsFlutterPlatform] that uses method channels.
class MethodChannelKittenTtsFlutter extends KittenTtsFlutterPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('kitten_tts_flutter');

  @override
  Future<String?> getPlatformVersion() async {
    final version =
        await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
