import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Progress callback for background removal
typedef ProgressCallback = void Function(String phase, double progress);

/// Result of background removal operation
class BgRemoveResult {
  final Uint8List imageData;
  final String format; // 'png', 'webp', etc.

  BgRemoveResult({required this.imageData, required this.format});
}

/// Device capabilities for background removal
class BgRemoveCapabilities {
  final String device; // 'webgpu', 'wasm'
  final String dtype; // 'fp16', 'fp32'

  BgRemoveCapabilities({required this.device, required this.dtype});

  factory BgRemoveCapabilities.fromJson(Map<String, dynamic> json) {
    return BgRemoveCapabilities(
      device: json['device'] as String,
      dtype: json['dtype'] as String,
    );
  }
}

/// Main plugin class for background removal
class BgRemoveFlutter {
  static const MethodChannel _channel = MethodChannel('bgremove_flutter');
  static final Map<int, ProgressCallback> _progressCallbacks = {};
  static int _callbackId = 0;

  static bool _initialized = false;
  static bool _initializationInProgress = false;
  static Completer<void>? _initializationCompleter;

  /// Initialize the plugin (must be called before use)
  /// This will wait up to 10 seconds for the WebView to be ready
  static Future<void> initialize({Duration timeout = const Duration(seconds: 10)}) async {
    if (_initialized) return;

    // If initialization is already in progress, wait for it
    if (_initializationInProgress) {
      await _initializationCompleter?.future;
      return;
    }

    _initializationInProgress = true;
    _initializationCompleter = Completer<void>();

    try {
      _channel.setMethodCallHandler(_handleMethodCall);
      await _channel.invokeMethod('initialize');
      
      // Wait for the WebView to be fully ready
      final startTime = DateTime.now();
      while (DateTime.now().difference(startTime) < timeout) {
        try {
          await getCapabilities();
          _initialized = true;
          _initializationCompleter!.complete();
          return;
        } on PlatformException catch (e) {
          if (e.code == 'NOT_READY') {
            // WebView not ready yet, wait a bit
            await Future.delayed(const Duration(milliseconds: 500));
            continue;
          }
          rethrow;
        }
      }
      
      // Timeout - but mark as initialized anyway
      print('BgRemoveFlutter: Initialization timeout, but proceeding');
      _initialized = true;
      _initializationCompleter!.complete();
    } catch (e) {
      _initializationCompleter!.completeError(e);
      rethrow;
    } finally {
      _initializationInProgress = false;
    }
  }

  /// Handle method calls from native side
  static Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'onProgress':
        final args = call.arguments as Map;
        final callbackId = args['callbackId'] as int;
        final phase = args['phase'] as String;
        final progress = (args['progress'] as num).toDouble();

        _progressCallbacks[callbackId]?.call(phase, progress);
        break;
    }
  }

  /// Get device capabilities
  static Future<BgRemoveCapabilities> getCapabilities() async {
    if (!_initialized) await initialize();

    final result = await _channel.invokeMethod('getCapabilities');
    return BgRemoveCapabilities.fromJson(Map<String, dynamic>.from(result));
  }

  /// Remove background from image
  ///
  /// [imageData] - Image bytes (JPEG, PNG, WebP)
  /// [outputFormat] - Output format ('png' or 'webp'), defaults to 'png'
  /// [onProgress] - Optional progress callback
  /// [retries] - Number of retries if WebView not ready (default: 3)
  static Future<BgRemoveResult> removeBackground({
    required Uint8List imageData,
    String outputFormat = 'png',
    ProgressCallback? onProgress,
    int retries = 3,
  }) async {
    if (!_initialized) await initialize();

    int? callbackId;
    if (onProgress != null) {
      callbackId = _callbackId++;
      _progressCallbacks[callbackId] = onProgress;
    }

    int attempt = 0;
    while (true) {
      try {
        final result = await _channel.invokeMethod('removeBackground', {
          'imageData': imageData,
          'outputFormat': outputFormat,
          'callbackId': callbackId,
        });

        return BgRemoveResult(
          imageData: result['imageData'] as Uint8List,
          format: result['format'] as String,
        );
      } on PlatformException catch (e) {
        if (e.code == 'NOT_READY' && attempt < retries) {
          attempt++;
          print('BgRemoveFlutter: WebView not ready, retrying ($attempt/$retries)...');
          await Future.delayed(Duration(seconds: attempt)); // Exponential backoff
          continue;
        }
        rethrow;
      } finally {
        if (callbackId != null) {
          _progressCallbacks.remove(callbackId);
        }
      }
    }
  }

  /// Remove background from image file path
  static Future<BgRemoveResult> removeBackgroundFromFile({
    required String filePath,
    String outputFormat = 'png',
    ProgressCallback? onProgress,
    int retries = 3,
  }) async {
    if (!_initialized) await initialize();

    int? callbackId;
    if (onProgress != null) {
      callbackId = _callbackId++;
      _progressCallbacks[callbackId] = onProgress;
    }

    int attempt = 0;
    while (true) {
      try {
        final result = await _channel.invokeMethod('removeBackgroundFromFile', {
          'filePath': filePath,
          'outputFormat': outputFormat,
          'callbackId': callbackId,
        });

        return BgRemoveResult(
          imageData: result['imageData'] as Uint8List,
          format: result['format'] as String,
        );
      } on PlatformException catch (e) {
        if (e.code == 'NOT_READY' && attempt < retries) {
          attempt++;
          print('BgRemoveFlutter: WebView not ready, retrying ($attempt/$retries)...');
          await Future.delayed(Duration(seconds: attempt));
          continue;
        }
        rethrow;
      } finally {
        if (callbackId != null) {
          _progressCallbacks.remove(callbackId);
        }
      }
    }
  }

  /// Check if WebGPU is supported on this device
  static Future<bool> isWebGpuSupported() async {
    if (!_initialized) await initialize();
    return await _channel.invokeMethod('isWebGpuSupported');
  }
}