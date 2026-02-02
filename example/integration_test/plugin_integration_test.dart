// This is a basic Flutter integration test.
//
// Since integration tests run in a full Flutter application, they can interact
// with the host side of a plugin implementation, unlike Dart unit tests.
//
// For more information about Flutter integration tests, please see
// https://flutter.dev/to/integration-testing

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:bgremove_flutter/bgremove_flutter.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('initialize and get capabilities', (WidgetTester tester) async {
    await BgRemoveFlutter.initialize();
    final caps = await BgRemoveFlutter.getCapabilities();
    
    // Verify that we get valid capabilities
    expect(caps.device, isNotEmpty);
    expect(caps.dtype, isNotEmpty);
  });

  testWidgets('check WebGPU support', (WidgetTester tester) async {
    await BgRemoveFlutter.initialize();
    final isSupported = await BgRemoveFlutter.isWebGpuSupported();
    
    // This will be true or false depending on device
    expect(isSupported, isA<bool>());
  });
}