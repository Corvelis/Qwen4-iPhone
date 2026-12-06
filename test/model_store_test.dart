import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:qwen4_iphone/data/model_store.dart';

void main() {
  late Directory directory;
  late HttpServer server;
  late ModelStore store;
  final hits = <String>[];
  final requestPaths = <String>[];
  final payloads = {
    'shard1.gguf': List.generate(32, (i) => i),
    'shard2.gguf': List.generate(18, (i) => i + 7),
    'q4-shard1.gguf': List.generate(40, (i) => i + 3),
    'ja-shard1.gguf': List.generate(36, (i) => i + 5),
    'vision.gguf': List.generate(24, (i) => i + 12),
  };
  ModelFile spec(String name, [String? source]) {
    final payload = payloads[name]!;
    return ModelFile(
      name,
      payload.length,
      sha256.convert(payload).toString(),
      source,
    );
  }

  var available = 2000000000;
  var shortOnce = false;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qwen4-store-');
    hits.clear();
    requestPaths.clear();
    available = 2000000000;
    shortOnce = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      requestPaths.add(request.uri.path);
      final payload = payloads[name]!;
      final range = request.headers.value(HttpHeaders.rangeHeader);
      hits.add('$name ${range ?? 'full'}');
      final response = request.response;
      if (shortOnce) {
        shortOnce = false;
        response.bufferOutput = false;
        response.add(payload.take(7).toList());
      } else if (range != null) {
        final start = int.parse(range.split('=')[1].split('-')[0]);
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-${payload.length - 1}/${payload.length}',
        );
        response.contentLength = payload.length - start;
        response.add(payload.sublist(start));
      } else {
        response.contentLength = payload.length;
        response.add(payload);
      }
      await response.close();
    });
    store = ModelStore(
      deviceInfo: (_) async => {'supported': true, 'availableBytes': available},
      modelDirectory: () async => directory,
      firstShards: {
        QwenVariant.iq3s: spec('shard1.gguf'),
        QwenVariant.q4km: spec('q4-shard1.gguf'),
        QwenVariant.jaNoZhLeak: spec(
          'ja-shard1.gguf',
          'http://127.0.0.1:${server.port}/ja/pinned/ja-shard1.gguf',
        ),
      },
      sharedShard: spec('shard2.gguf'),
      visionFile: spec('vision.gguf'),
      baseUrl: 'http://127.0.0.1:${server.port}/unsloth',
    );
  });

  tearDown(() async {
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  File asset(String name) => File(path.join(directory.path, name));

  test(
    'adds and removes vision without touching the downloaded text shards',
    () async {
      await store.download(ModelDownload.text, (_) {});
      expect((await store.inspect()).pathsFor(QwenVariant.iq3s), isNotNull);
      expect((await store.inspect()).visionPath, isNull);
      await store.download(ModelDownload.vision, (_) {});
      expect((await store.inspect()).usedBytes, 74);
      expect((await store.inspect()).visionPath, isNotNull);
      expect(hits, [
        'shard1.gguf full',
        'shard2.gguf full',
        'vision.gguf full',
      ]);
      await store.remove(variant: null);
      expect((await store.inspect()).usedBytes, 50);
      expect((await store.inspect()).pathsFor(QwenVariant.iq3s), isNotNull);
      expect((await store.inspect()).visionPath, isNull);
      await store.remove(variant: QwenVariant.iq3s);
      expect((await store.inspect()).usedBytes, 0);
      expect((await store.inspect()).pathsFor(QwenVariant.iq3s), isNull);
    },
  );

  test('resumes both text shards and verifies each before use', () async {
    await asset(
      'shard1.gguf.part',
    ).writeAsBytes(payloads['shard1.gguf']!.sublist(0, 7));
    await asset(
      'shard2.gguf.part',
    ).writeAsBytes(payloads['shard2.gguf']!.sublist(0, 5));
    final progress = <DownloadProgress>[];
    await store.download(ModelDownload.text, progress.add);
    expect(hits, ['shard1.gguf bytes=7-', 'shard2.gguf bytes=5-']);
    expect(await asset('shard1.gguf').readAsBytes(), payloads['shard1.gguf']);
    expect(progress.last.bytes, 50);
    expect(progress.any((update) => update.verifying), true);
    expect((await store.inspect()).pathsFor(QwenVariant.iq3s), isNotNull);
  });

  test('keeps partial bytes when a reliable transfer ends early', () async {
    shortOnce = true;
    await expectLater(
      store.download(ModelDownload.text, (_) {}),
      throwsA(isA<HttpException>()),
    );
    expect(await asset('shard1.gguf.part').length(), 7);
    await store.download(ModelDownload.text, (_) {});
    expect(hits, [
      'shard1.gguf full',
      'shard1.gguf bytes=7-',
      'shard2.gguf full',
    ]);
  });

  test('rejects corrupt bytes, and does not count them as installed', () async {
    final partial = asset('shard1.gguf.part');
    await partial.writeAsBytes(List.filled(32, 5));
    await expectLater(
      store.download(ModelDownload.text, (_) {}),
      throwsA(
        isA<HttpException>().having(
          (error) => error.message,
          'message',
          contains('checksum'),
        ),
      ),
    );
    expect(await partial.exists(), false);
    expect(await asset('shard1.gguf').exists(), false);
    expect((await store.inspect()).pathsFor(QwenVariant.iq3s), isNull);
    expect(hits, isEmpty);
  });

  test(
    'rejects a download before opening a connection when space is too low',
    () async {
      available = ModelStore.reserveBytes + 18;
      final partial = asset('shard1.gguf.part');
      await partial.writeAsBytes(payloads['shard1.gguf']!.sublist(0, 20));
      await expectLater(
        store.download(ModelDownload.text, (_) {}),
        throwsA(isA<StorageTooSmall>()),
      );
      expect(hits, isEmpty);
      expect(await partial.length(), 20);
    },
  );

  test(
    'Q4 reuses the verified shard and projector and owns its first file',
    () async {
      await store.download(ModelDownload.both, (_) {});
      final before = await store.inspect();
      final iq3 = before.pathsFor(QwenVariant.iq3s)!;
      expect(before.pathsFor(QwenVariant.q4km), isNull);
      final q4First = asset('q4-shard1.gguf');
      await File(
        '${q4First.path}.part',
      ).writeAsBytes(payloads['q4-shard1.gguf']!.sublist(0, 7));
      available = ModelStore.reserveBytes + 33;
      hits.clear();

      await store.download(
        ModelDownload.both,
        (_) {},
        variant: QwenVariant.q4km,
      );

      final installed = await store.inspect();
      final q4 = installed.pathsFor(QwenVariant.q4km)!;
      expect(hits, ['q4-shard1.gguf bytes=7-']);
      expect(q4.textShards, [q4First.path, iq3.textShards.last]);
      expect(q4.vision, iq3.vision);
      expect(installed.usedBytes, 114);

      await store.remove(variant: QwenVariant.iq3s);
      final remaining = await store.inspect();
      expect(remaining.pathsFor(QwenVariant.iq3s), isNull);
      expect(remaining.pathsFor(QwenVariant.q4km)?.textShards, q4.textShards);
      expect(remaining.visionPath, q4.vision);
      expect(remaining.usedBytes, 82);

      await store.remove(variant: QwenVariant.q4km);
      final withoutText = await store.inspect();
      expect(withoutText.pathsFor(QwenVariant.q4km), isNull);
      expect(withoutText.visionPath, q4.vision);
      expect(withoutText.usedBytes, 24);
    },
  );

  test(
    'JA-NoZhLeak uses its pinned source and reuses the shared files',
    () async {
      await store.download(ModelDownload.both, (_) {});
      final iq3 = (await store.inspect()).pathsFor(QwenVariant.iq3s)!;
      available = ModelStore.reserveBytes + payloads['ja-shard1.gguf']!.length;
      requestPaths.clear();

      await store.download(
        ModelDownload.both,
        (_) {},
        variant: QwenVariant.jaNoZhLeak,
      );
      final installed = await store.inspect();
      expect(requestPaths, ['/ja/pinned/ja-shard1.gguf']);
      expect(installed.pathsFor(QwenVariant.jaNoZhLeak)?.textShards, [
        asset('ja-shard1.gguf').path,
        iq3.textShards.last,
      ]);
      expect(installed.pathsFor(QwenVariant.jaNoZhLeak)?.vision, iq3.vision);
      expect(installed.usedBytes, 110);

      await store.remove(variant: QwenVariant.iq3s);
      final remaining = await store.inspect();
      expect(remaining.pathsFor(QwenVariant.jaNoZhLeak), isNotNull);
      expect(remaining.pathsFor(QwenVariant.iq3s), isNull);
      expect(remaining.usedBytes, 78);
    },
  );
}
