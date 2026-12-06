import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'model_store.dart';

class QwenSettings {
  const QwenSettings({
    this.systemPrompt = defaultPrompt,
    this.thinking = false,
    this.context = 2048,
    this.maxTokens = 256,
    this.imageDimension = 384,
    this.temperature = 0.7,
    this.topP = 0.9,
    this.topK = 40,
    this.minP = 0.05,
    this.repeatPenalty = 1.1,
    this.repeatWindow = 128,
  });

  static const defaultPrompt =
      "You are a helpful assistant. Reply in the user's language unless asked otherwise.";
  static const _key = 'qwen4.generationSettings';

  final String systemPrompt;
  final bool thinking;
  final int context;
  final int maxTokens;
  final int imageDimension;
  final double temperature;
  final double topP;
  final int topK;
  final double minP;
  final double repeatPenalty;
  final int repeatWindow;

  int get replyLimit => math.min(context, QwenModel.maxReplyTokens);

  Map<String, Object> get parameters => {
    'thinking': thinking,
    'context': context,
    'maxTokens': maxTokens,
    'imageDimension': imageDimension,
    'temperature': temperature,
    'topP': topP,
    'topK': topK,
    'minP': minP,
    'repeatPenalty': repeatPenalty,
    'repeatWindow': repeatWindow,
  };

  // The JA model card requires top-k of 1–40 or min-p of at least 0.01
  // when sampling. Keep the user's stored settings for the other models.
  bool needsNoZhLeakMinP(QwenVariant? variant) =>
      variant == QwenVariant.jaNoZhLeak &&
      temperature > 0 &&
      (topK <= 0 || topK > 40) &&
      minP < 0.01;

  Map<String, Object> parametersFor(QwenVariant? variant) {
    final effective = parameters;
    if (needsNoZhLeakMinP(variant)) effective['minP'] = 0.01;
    return effective;
  }

  String get encoded =>
      jsonEncode({'systemPrompt': systemPrompt, ...parameters});

  QwenSettings withValues(Map<String, Object> changes) => QwenSettings.fromMap({
    'systemPrompt': systemPrompt,
    ...parameters,
    ...changes,
  });

  factory QwenSettings.fromMap(Map<String, dynamic> values) {
    const defaults = QwenSettings();
    int integer(String key, int fallback, int minimum, int maximum) {
      final value = values[key];
      return value is num && value.isFinite
          ? value.clamp(minimum, maximum).toInt()
          : fallback;
    }

    double decimal(
      String key,
      double fallback,
      double minimum,
      double maximum,
    ) {
      final value = values[key];
      return value is num && value.isFinite
          ? value.clamp(minimum, maximum).toDouble()
          : fallback;
    }

    int option(String key, List<int> allowed, int fallback) {
      final value = values[key];
      return value is int && allowed.contains(value) ? value : fallback;
    }

    final context = option('context', QwenModel.contextSizes, defaults.context);
    return QwenSettings(
      systemPrompt: values['systemPrompt'] is String
          ? values['systemPrompt'] as String
          : defaults.systemPrompt,
      thinking: values['thinking'] == true,
      context: context,
      maxTokens: integer(
        'maxTokens',
        defaults.maxTokens,
        16,
        math.min(context, QwenModel.maxReplyTokens),
      ),
      imageDimension: option(
        'imageDimension',
        QwenModel.imageSizes,
        defaults.imageDimension,
      ),
      temperature: decimal('temperature', defaults.temperature, 0, 2),
      topP: decimal('topP', defaults.topP, 0.05, 1),
      topK: integer('topK', defaults.topK, 1, 100),
      minP: decimal('minP', defaults.minP, 0, 0.5),
      repeatPenalty: decimal('repeatPenalty', defaults.repeatPenalty, 1, 2),
      repeatWindow: integer('repeatWindow', defaults.repeatWindow, 0, 512),
    );
  }

  static Future<QwenSettings> load() async {
    final stored = (await SharedPreferences.getInstance()).getString(_key);
    if (stored == null) return const QwenSettings();
    try {
      final data = jsonDecode(stored);
      if (data is Map<String, dynamic>) return QwenSettings.fromMap(data);
    } on FormatException {
      // Treat a malformed preference as a first launch.
    }
    return const QwenSettings();
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setString(_key, encoded)) {
      throw StateError('Could not save Qwen4 settings.');
    }
  }
}
