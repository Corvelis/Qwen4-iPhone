import 'package:flutter/services.dart';

/// Access to the iPhone runtime. Keep one instance per app.
class QwenRuntime {
  QwenRuntime() {
    _channel.setMethodCallHandler(_handleCallback);
  }

  static const _channel = MethodChannel('qwen_runtime');
  void Function(String)? _onToken;
  int _requestId = 0;

  Future<Map<String, dynamic>> deviceInfo(String directory) async =>
      await _channel.invokeMapMethod<String, dynamic>('deviceInfo', {
        'directory': directory,
      }) ??
      {};

  Future<void> prepare(Map<String, Object> request) =>
      _channel.invokeMethod<void>('prepare', request);

  Future<List<Map<String, String>>?> pickGguf({required bool projector}) async {
    final files = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'pickGGUF',
      {'projector': projector},
    );
    return files?.map(Map<String, String>.from).toList();
  }

  Future<Map<String, dynamic>> generate(
    Map<String, Object> request,
    void Function(String) onToken,
  ) async {
    final requestId = ++_requestId;
    _onToken = onToken;
    try {
      return (await _channel.invokeMapMethod<String, dynamic>('generate', {
        ...request,
        'requestId': requestId,
      }))!;
    } finally {
      if (_requestId == requestId) _onToken = null;
    }
  }

  Future<void> cancel() => _channel.invokeMethod<void>('cancel');

  Future<void> release() => _channel.invokeMethod<void>('release');

  Future<void> _handleCallback(MethodCall call) async {
    if (call.method != 'token') return;
    final arguments = call.arguments as Map;
    if (arguments['requestId'] == _requestId) {
      _onToken?.call(arguments['text'] as String);
    }
  }
}
