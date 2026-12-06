import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qwen4_iphone/app_controller.dart';
import 'package:qwen4_iphone/data/model_store.dart';
import 'package:qwen4_iphone/data/settings.dart';
import 'package:qwen4_iphone/main.dart';
import 'package:qwen4_iphone/ui/answer_markdown.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PhoneStorage extends ModelStore {
  PhoneStorage([
    this.snapshot = const ModelStorage(
      text: {},
      sharedShardBytes: 0,
      visionPath: null,
      visionBytes: 0,
      availableBytes: 41000000000,
      supported: true,
    ),
  ]) : super(deviceInfo: (_) async => {});

  final ModelStorage snapshot;

  @override
  Future<ModelStorage> inspect() async => snapshot;
}

void main() {
  testWidgets(
    'shows chat, model controls, and persistent generation settings',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const runtime = MethodChannel('qwen_runtime');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(runtime, (_) async => null);
      final app = AppController(modelStore: PhoneStorage());
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() {
        app.dispose();
        messenger.setMockMethodCallHandler(runtime, null);
      });

      await tester.pumpWidget(PocketQwen4(controller: app));
      await tester.pumpAndSettle();
      expect(find.text('Pocket Qwen4'), findsOneWidget);
      expect(find.text('New conversation'), findsOneWidget);
      await tester.tap(find.text('Get the model'));
      await tester.pumpAndSettle();
      expect(find.text('Get text and vision').first, findsOneWidget);
      expect(find.text('29.81 GB'), findsOneWidget);
      expect(find.text('UD-Q4_K_M'), findsOneWidget);
      expect(find.text('35.18 GB'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('JA-NoZhLeak'), 240);
      expect(find.text('JA-NoZhLeak'), findsOneWidget);
      expect(find.text('32.04 GB'), findsOneWidget);

      await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
      await tester.pumpAndSettle();
      expect(find.text('System prompt'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).first,
        'Always answer briefly.',
      );
      await tester.pump();
      final longContext = find.widgetWithText(
        ChoiceChip,
        '128K (8-bit KV, experimental)',
      );
      final settingsList = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        longContext,
        260,
        scrollable: settingsList,
      );
      await tester.drag(settingsList, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(longContext);
      await tester.pump();
      expect(tester.widget<ChoiceChip>(longContext).selected, isTrue);
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.scrollUntilVisible(save, -280, scrollable: settingsList);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Settings saved'), findsOneWidget);
      expect(
        (await QwenSettings.load()).systemPrompt,
        'Always answer briefly.',
      );
      expect((await QwenSettings.load()).context, 131072);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('uses and remembers the selected Q4 model', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const runtime = MethodChannel('qwen_runtime');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(runtime, (call) async {
      calls.add(call);
      if (call.method == 'generate') return {'text': 'OK'};
      return null;
    });
    const iq3Shards = ['/models/iq3-first.gguf', '/models/shared.gguf'];
    const q4Shards = ['/models/q4-first.gguf', '/models/shared.gguf'];
    const projector = '/models/mmproj-F16.gguf';
    final models = PhoneStorage(
      const ModelStorage(
        text: {
          QwenVariant.iq3s: TextModelStorage(iq3Shards, 48),
          QwenVariant.q4km: TextModelStorage(q4Shards, 64),
        },
        sharedShardBytes: 36,
        visionPath: projector,
        visionBytes: 12,
        availableBytes: 21000000000,
        supported: true,
      ),
    );
    final app = AppController(modelStore: models);
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      app.dispose();
      messenger.setMockMethodCallHandler(runtime, null);
    });

    await tester.pumpWidget(PocketQwen4(controller: app));
    await tester.pumpAndSettle();
    expect(
      calls.lastWhere((call) => call.method == 'prepare').arguments['model'],
      iq3Shards,
    );
    await tester.tap(find.widgetWithText(NavigationDestination, 'Models'));
    await tester.pumpAndSettle();
    final useQ4 = find.widgetWithText(FilledButton, 'Use this model');
    await tester.ensureVisible(useQ4);
    await tester.tap(useQ4);
    await tester.pumpAndSettle();
    expect(app.activeModel, QwenVariant.q4km);
    expect(calls.any((call) => call.method == 'release'), isTrue);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Qwen4 35B-A3B · UD-Q4_K_M'), findsOneWidget);
    app.attachPhoto('/photos/fixture.jpg');
    await tester.pumpAndSettle();
    await app.send('Describe the photo.');
    final request = calls
        .lastWhere((call) => call.method == 'generate')
        .arguments;
    expect(request['model'], q4Shards);
    expect(request['projector'], projector);

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = AppController(modelStore: models);
    addTearDown(reopened.dispose);
    await reopened.start();
    expect(reopened.activeModel, QwenVariant.q4km);
  });

  testWidgets('renders streaming Japanese Markdown in the chat reply', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const runtime = MethodChannel('qwen_runtime');
    final messenger = tester.binding.defaultBinaryMessenger;
    final result = Completer<Map<String, Object>>();
    late int requestId;
    messenger.setMockMethodCallHandler(runtime, (call) async {
      if (call.method != 'generate') return null;
      requestId = call.arguments['requestId'] as int;
      return result.future;
    });
    final app = AppController(
      modelStore: PhoneStorage(
        const ModelStorage(
          text: {
            QwenVariant.iq3s: TextModelStorage(['/first', '/second'], 1),
          },
          sharedShardBytes: 1,
          visionPath: null,
          visionBytes: 0,
          availableBytes: 21000000000,
          supported: true,
        ),
      ),
    );
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      app.dispose();
      messenger.setMockMethodCallHandler(runtime, null);
    });

    await tester.pumpWidget(PocketQwen4(controller: app));
    await tester.pumpAndSettle();
    final generation = app.send('Explain **rainbows**.');
    await tester.pump();
    const intro =
        '## 虹の仕組み\n\n**光の屈折（refraction） **と**反射（reflection）**による現象です。';
    await messenger.handlePlatformMessage(
      runtime.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('token', {'requestId': requestId, 'text': intro}),
      ),
      (_) {},
    );
    await tester.pump();
    expect(find.text('Explain **rainbows**.'), findsOneWidget);
    expect(find.text('虹の仕組み'), findsOneWidget);
    expect(
      find.text('光の屈折（refraction）と反射（reflection）による現象です。'),
      findsOneWidget,
    );

    const ending = '''

| 項目 | 波長の説明 | 光が水滴の中で曲がる角度 |
| --- | --- | --- |
| 赤 | 長い | 曲がる角度が紫より小さい |

```text
**コード内の記号はそのまま**
```

![画像の代替テキスト](https://example.invalid/generated.png)

- 太陽との角度が約**42度
''';
    result.complete({
      'text': intro + ending,
      'outputTokens': 40,
      'limitReached': true,
    });
    await generation;
    await tester.pumpAndSettle();
    expect(find.byType(Table), findsOneWidget);
    expect(find.textContaining('**コード内の記号はそのまま**'), findsOneWidget);
    expect(find.text('画像の代替テキスト'), findsOneWidget);
    expect(find.text('太陽との角度が約42度'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    final horizontalScrollViews = find.byWidgetPredicate(
      (widget) =>
          widget is SingleChildScrollView &&
          widget.scrollDirection == Axis.horizontal,
    );
    expect(horizontalScrollViews, findsNWidgets(2));
    expect(app.turns.single.answer, intro + ending);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preserves code and valid bold when a reply is truncated', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AnswerMarkdown('```text\n**42度', truncated: true)),
      ),
    );
    expect(find.text('**42度'), findsOneWidget);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AnswerMarkdown('**ready**です。', truncated: true)),
      ),
    );
    expect(find.text('readyです。'), findsOneWidget);
  });

  testWidgets('links GGUF shards and a projector through Files', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const runtime = MethodChannel('qwen_runtime');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var cancelPicker = false;
    messenger.setMockMethodCallHandler(runtime, (call) async {
      calls.add(call);
      if (call.method == 'pickGGUF') {
        if (cancelPicker) return null;
        return call.arguments['projector'] == true
            ? [
                {'name': 'mmproj.gguf', 'bookmark': 'vision-bookmark'},
              ]
            : [
                {'name': 'personal-first.gguf', 'bookmark': 'first-bookmark'},
                {'name': 'personal-second.gguf', 'bookmark': 'second-bookmark'},
              ];
      }
      if (call.method == 'generate') return {'text': 'OK'};
      return null;
    });
    final models = PhoneStorage();
    final app = AppController(modelStore: models);
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() {
      app.dispose();
      messenger.setMockMethodCallHandler(runtime, null);
    });

    await tester.pumpWidget(PocketQwen4(controller: app));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Models'));
    await tester.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    final choose = find.text('Choose GGUF files');
    await tester.scrollUntilVisible(choose, 260, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(app.activeModel, QwenVariant.custom);
    expect(find.text('personal-first.gguf'), findsOneWidget);
    final chooseProjector = find.text('Choose mmproj');
    await tester.scrollUntilVisible(chooseProjector, 210, scrollable: list);
    await tester.pumpAndSettle();
    await tester.tap(chooseProjector);
    await tester.pumpAndSettle();
    expect(app.customGguf?.projector?.name, 'mmproj.gguf');

    cancelPicker = true;
    await app.pickGguf();
    expect(app.customGguf?.projector?.name, 'mmproj.gguf');

    await tester.tap(find.widgetWithText(NavigationDestination, 'Chat'));
    await tester.pumpAndSettle();
    app.attachPhoto('/photos/fixture.jpg');
    await tester.pumpAndSettle();
    await app.send('Describe the photo.');
    final request = calls
        .lastWhere((call) => call.method == 'generate')
        .arguments;
    expect(request['modelBookmarks'], ['first-bookmark', 'second-bookmark']);
    expect(request['projectorBookmark'], 'vision-bookmark');
    expect(request.containsKey('model'), isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = AppController(modelStore: models);
    addTearDown(reopened.dispose);
    await reopened.start();
    expect(reopened.activeModel, QwenVariant.custom);
    expect(reopened.customGguf?.shards.length, 2);
    expect(reopened.customGguf?.projector?.name, 'mmproj.gguf');
    await reopened.disconnectGguf();
    expect(reopened.activeModel, isNull);
    expect(reopened.customGguf, isNull);
  });
}
