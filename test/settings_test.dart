import 'package:flutter_test/flutter_test.dart';
import 'package:qwen4_iphone/data/model_store.dart';
import 'package:qwen4_iphone/data/settings.dart';

void main() {
  test('JA-NoZhLeak applies a Min-p floor only when sampling needs it', () {
    const wideSampling = QwenSettings(topK: 80, minP: 0);
    const ja = QwenVariant.jaNoZhLeak;

    expect(wideSampling.parametersFor(ja)['minP'], 0.01);
    expect(wideSampling.parametersFor(QwenVariant.q4km)['minP'], 0);
    expect(wideSampling.parameters['minP'], 0);
    expect(wideSampling.withValues({'topK': 40}).parametersFor(ja)['minP'], 0);
    expect(
      wideSampling.withValues({'temperature': 0}).parametersFor(ja)['minP'],
      0,
    );
    expect(
      wideSampling.withValues({'minP': 0.04}).parametersFor(ja)['minP'],
      0.04,
    );
  });
}
