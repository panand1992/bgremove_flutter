import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'bgremove_flutter_platform_interface.dart';

/// An implementation of [BgremoveFlutterPlatform] that uses method channels.
class MethodChannelBgremoveFlutter extends BgremoveFlutterPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('bgremove_flutter');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>(
      'getPlatformVersion',
    );
    return version;
  }
}
