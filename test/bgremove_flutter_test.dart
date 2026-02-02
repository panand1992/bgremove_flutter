import 'package:flutter_test/flutter_test.dart';
import 'package:bgremove_flutter/bgremove_flutter.dart';
import 'package:bgremove_flutter/bgremove_flutter_platform_interface.dart';
import 'package:bgremove_flutter/bgremove_flutter_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockBgremoveFlutterPlatform
    with MockPlatformInterfaceMixin
    implements BgremoveFlutterPlatform {
  @override
  Future<String?> getPlatformVersion() => Future.value('42');
}

void main() {
  final BgremoveFlutterPlatform initialPlatform =
      BgremoveFlutterPlatform.instance;

  test('$MethodChannelBgremoveFlutter is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelBgremoveFlutter>());
  });

  test('getPlatformVersion', () async {
    BgremoveFlutter bgremoveFlutterPlugin = BgremoveFlutter();
    MockBgremoveFlutterPlatform fakePlatform = MockBgremoveFlutterPlatform();
    BgremoveFlutterPlatform.instance = fakePlatform;

    expect(await bgremoveFlutterPlugin.getPlatformVersion(), '42');
  });
}
