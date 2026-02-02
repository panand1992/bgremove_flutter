import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'bgremove_flutter_method_channel.dart';

abstract class BgremoveFlutterPlatform extends PlatformInterface {
  /// Constructs a BgremoveFlutterPlatform.
  BgremoveFlutterPlatform() : super(token: _token);

  static final Object _token = Object();

  static BgremoveFlutterPlatform _instance = MethodChannelBgremoveFlutter();

  /// The default instance of [BgremoveFlutterPlatform] to use.
  ///
  /// Defaults to [MethodChannelBgremoveFlutter].
  static BgremoveFlutterPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [BgremoveFlutterPlatform] when
  /// they register themselves.
  static set instance(BgremoveFlutterPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
