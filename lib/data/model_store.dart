// Adapted from the Qwen4 model catalog and MiniCpmLesModelStore in StackChan Pet Talk.
// Copyright 2026 StackChan Pet Talk contributors
// SPDX-License-Identifier: Apache-2.0

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class ModelFile {
  const ModelFile(this.name, this.bytes, this.sha256, [this.source]);

  final String name;
  final int bytes;
  final String sha256;
  // A path in the default repository or a pinned URL for a different repository.
  final String? source;
}

enum QwenVariant {
  iq3s('UD-IQ3_S'),
  q4km('UD-Q4_K_M'),
  jaNoZhLeak('JA-NoZhLeak'),
  custom('GGUF');

  const QwenVariant(this.label);
  final String label;
}

abstract final class QwenModel {
  static const revision = '93903a4ac761af2b3f55e5f42e42a5264031f542';
  static const baseUrl =
      'https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/$revision';
  static const _iq3First = 'Qwen4-35B-A3B-UD-IQ3_S-00001-of-00002.gguf';
  static const _q4First = 'Qwen4-35B-A3B-UD-Q4_K_M-00001-of-00002.gguf';
  static const _jaFirst =
      'Qwen4-35B-A3B-UD-IQ4_XS-JA-NoZhLeak-00001-of-00002.gguf';
  static const _jaBaseUrl =
      'https://huggingface.co/mattyatea/Qwen4-35B-A3B-UD-IQ4_XS-JA-NoZhLeak-GGUF/'
      'resolve/41c8c627a8215dc82600103de4f18da85cce194e';
  static const _commonShard = 'Qwen4-35B-A3B-UD-IQ3_S-00002-of-00002.gguf';
  static const firstShards = {
    QwenVariant.iq3s: ModelFile(
      _iq3First,
      18288935008,
      '63ad2e3c3a7c34cc35d68f94e57a9de3b809831f869510fc2a31663874f21f74',
      'UD-IQ3_S/$_iq3First',
    ),
    QwenVariant.q4km: ModelFile(
      _q4First,
      23664328800,
      'e726deb276e49404c7f4c9f9b095755f658504fc7a2debd81c23f50be45f7d76',
      'UD-Q4_K_M/$_q4First',
    ),
    QwenVariant.jaNoZhLeak: ModelFile(
      _jaFirst,
      20516282464,
      '45c906a9cf4460ad7e18db14165616d8206aff24f8e4ff852496fb061c608d4c',
      '$_jaBaseUrl/$_jaFirst',
    ),
  };
  // All three pinned distributions publish this same SHA-256 for their second shard.
  static const sharedShard = ModelFile(
    _commonShard,
    11520258240,
    '419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4',
    'UD-IQ3_S/$_commonShard',
  );
  static const vision = ModelFile(
    'mmproj-F16.gguf',
    899283200,
    '3805de49141d2695d7d399ec67766b9f9d9b5f7b00050c1f3e78b3793be77ac6',
  );
  static const q8ContextSize = 131072;
  static const contextSizes = [
    512,
    1024,
    1536,
    2048,
    4096,
    8192,
    16384,
    32768,
    65536,
    q8ContextSize,
  ];
  static const maxReplyTokens = 2048;
  static const imageSizes = [256, 384, 512, 768];
}

class ModelPaths {
  const ModelPaths(this.textShards, this.vision) : _external = false;
  const ModelPaths.bookmarks(this.textShards, this.vision) : _external = true;
  final List<String> textShards;
  final String? vision;
  final bool _external;

  Map<String, Object> get textRequest => {
    (_external ? 'modelBookmarks' : 'model'): textShards,
  };

  Map<String, Object> get visionRequest => {
    if (vision case final file?)
      (_external ? 'projectorBookmark' : 'projector'): file,
  };
}

class TextModelStorage {
  const TextModelStorage(this.shards, this.firstShardBytes);
  final List<String>? shards;
  final int firstShardBytes;
  bool get installed => shards != null;
}

class ModelStorage {
  const ModelStorage({
    required this.text,
    required this.sharedShardBytes,
    required this.visionPath,
    required this.visionBytes,
    required this.availableBytes,
    required this.supported,
  });

  final Map<QwenVariant, TextModelStorage> text;
  final int sharedShardBytes;
  final String? visionPath;
  final int visionBytes;
  final int? availableBytes;
  final bool supported;

  ModelPaths? pathsFor(QwenVariant? variant) {
    final shards = text[variant]?.shards;
    return shards == null ? null : ModelPaths(shards, visionPath);
  }

  int get usedBytes => text.values.fold(
    sharedShardBytes + visionBytes,
    (total, model) => total + model.firstShardBytes,
  );
}

enum ModelDownload { text, vision, both }

class DownloadProgress {
  const DownloadProgress(
    this.part,
    this.parts,
    this.bytes,
    this.total, {
    this.verifying = false,
  });

  final int part;
  final int parts;
  final int bytes;
  final int total;
  final bool verifying;
}

class DownloadStopped implements Exception {
  const DownloadStopped();
}

class StorageTooSmall implements Exception {
  const StorageTooSmall(this.requiredBytes, this.availableBytes);
  final int requiredBytes;
  final int availableBytes;
}

class ModelStore {
  ModelStore({
    required this.deviceInfo,
    Future<Directory> Function()? modelDirectory,
    this.firstShards = QwenModel.firstShards,
    this.sharedShard = QwenModel.sharedShard,
    this.visionFile = QwenModel.vision,
    this.baseUrl = QwenModel.baseUrl,
  }) : _modelDirectory = modelDirectory ?? _defaultDirectory;

  static const reserveBytes = 1000000000;
  static const _storageCheckInterval = 256 * 1024 * 1024;
  static const _flushInterval = 4 * 1024 * 1024;
  static const _stallTimeout = Duration(seconds: 60);

  final Future<Map<String, dynamic>> Function(String directory) deviceInfo;
  final Future<Directory> Function() _modelDirectory;
  final Map<QwenVariant, ModelFile> firstShards;
  final ModelFile sharedShard;
  final ModelFile visionFile;
  final String baseUrl;
  HttpClient? _client;
  bool _stopped = false;
  bool _mutating = false;

  int textSize(QwenVariant variant) =>
      firstShards[variant]!.bytes + sharedShard.bytes;
  int get visionSize => visionFile.bytes;

  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    // Keep the original directory so existing verified files and downloads are reusable.
    return Directory(
      path.join(support.path, 'models', 'qwen4-35b-a3b-ud-iq3-s'),
    );
  }

  Future<Directory> _directory() async =>
      (await _modelDirectory()).create(recursive: true);

  Future<ModelStorage> inspect() async {
    final root = await _directory();
    final info = await deviceInfo(root.path);
    final receipts = await _readReceipts(root);
    final commonFile = _file(root, sharedShard);
    final commonReady = await _verified(commonFile, sharedShard, receipts);
    final text = <QwenVariant, TextModelStorage>{};
    for (final MapEntry(key: variant, value: spec) in firstShards.entries) {
      final file = _file(root, spec);
      final ready = commonReady && await _verified(file, spec, receipts);
      text[variant] = TextModelStorage(
        ready ? [file.path, commonFile.path] : null,
        await _storedBytes(file),
      );
    }
    final projector = _file(root, visionFile);
    final visionReady = await _verified(projector, visionFile, receipts);
    return ModelStorage(
      text: text,
      sharedShardBytes: await _storedBytes(commonFile),
      visionPath: visionReady ? projector.path : null,
      visionBytes: await _storedBytes(projector),
      availableBytes: info['availableBytes'] as int?,
      supported: info['supported'] == true,
    );
  }

  void stop() {
    if (_client == null) return;
    _stopped = true;
    _client!.close(force: true);
  }

  Future<void> download(
    ModelDownload selection,
    void Function(DownloadProgress) onProgress, {
    QwenVariant variant = QwenVariant.iq3s,
  }) async {
    if (_mutating) throw StateError('A model operation is already running.');
    final files = switch (selection) {
      ModelDownload.text => [firstShards[variant]!, sharedShard],
      ModelDownload.vision => [visionFile],
      ModelDownload.both => [firstShards[variant]!, sharedShard, visionFile],
    };
    _mutating = true;
    _stopped = false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 30)
      ..autoUncompress = false;
    _client = client;
    try {
      final root = await _directory();
      final info = await deviceInfo(root.path);
      if (info['supported'] != true) {
        throw StateError('Model downloads require a physical iPhone.');
      }
      final receipts = await _readReceipts(root);
      var remainingBytes = 0;
      for (final spec in files) {
        final target = _file(root, spec);
        if (await _length(target) == spec.bytes) continue;
        final size = await _length(_partial(target));
        remainingBytes += spec.bytes - (size <= spec.bytes ? size : 0);
      }
      if (remainingBytes > 0) await _checkSpace(root, remainingBytes);

      final total = files.fold(0, (sum, file) => sum + file.bytes);
      var completed = 0;
      for (var i = 0; i < files.length; i++) {
        final spec = files[i];
        void report(int offset, {bool verifying = false}) => onProgress(
          DownloadProgress(
            i + 1,
            files.length,
            completed + offset,
            total,
            verifying: verifying,
          ),
        );
        _checkStopped();
        await _ensureFile(root, spec, receipts, client, report);
        completed += spec.bytes;
      }
    } catch (_) {
      if (_stopped) throw const DownloadStopped();
      rethrow;
    } finally {
      client.close(force: true);
      _client = null;
      _mutating = false;
    }
  }

  Future<void> remove({required QwenVariant? variant}) async {
    if (_mutating) {
      throw StateError('Stop the download before removing the model.');
    }
    _mutating = true;
    try {
      final root = await _directory();
      final receipts = await _readReceipts(root);
      final files = variant == null ? [visionFile] : [firstShards[variant]!];
      if (variant != null) {
        // Keep the shared shard while another model is installed or partially downloaded.
        var commonInUse = false;
        for (final entry in firstShards.entries) {
          if (entry.key != variant &&
              await _storedBytes(_file(root, entry.value)) > 0) {
            commonInUse = true;
            break;
          }
        }
        if (!commonInUse) files.add(sharedShard);
      }
      for (final spec in files) {
        final file = _file(root, spec);
        await _removeIfPresent(file);
        await _removeIfPresent(_partial(file));
        receipts.remove(spec.name);
      }
      if (receipts.isEmpty) {
        await _removeIfPresent(File(path.join(root.path, 'verified.json')));
        await _removeIfPresent(
          File(path.join(root.path, 'verified.json.part')),
        );
      } else {
        await _writeReceipts(root, receipts);
      }
    } finally {
      _mutating = false;
    }
  }

  Future<void> _ensureFile(
    Directory root,
    ModelFile spec,
    Map<String, dynamic> receipts,
    HttpClient client,
    void Function(int offset, {bool verifying}) report,
  ) async {
    final target = _file(root, spec);
    final partial = _partial(target);
    if (await _verified(target, spec, receipts)) {
      report(spec.bytes);
      return;
    }
    if (await _length(target) == spec.bytes) {
      report(spec.bytes, verifying: true);
      if (await _hash(target) == spec.sha256) {
        _checkStopped();
        await _record(root, spec, target, receipts);
        report(spec.bytes);
        return;
      }
      _checkStopped();
    }
    await _removeIfPresent(target);

    var offset = await _length(partial);
    if (offset > spec.bytes) {
      await partial.delete();
      offset = 0;
    }
    if (offset < spec.bytes) {
      await _checkSpace(root, spec.bytes - offset);
      _checkStopped();
      final request = await client.getUrl(
        Uri.parse('$baseUrl/').resolve(spec.source ?? spec.name),
      );
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      }
      final response = await request.close().timeout(_stallTimeout);
      if (response.statusCode == HttpStatus.ok) {
        if (offset > 0) {
          // The host ignored Range. Reclaim the already written bytes before a full restart.
          if (response.contentLength >= 0 &&
              response.contentLength != spec.bytes) {
            throw const HttpException('Unexpected model file size.');
          }
          await partial.delete();
          await _checkSpace(root, spec.bytes);
        }
        offset = 0;
      } else if (response.statusCode == HttpStatus.partialContent) {
        final range = response.headers.value(HttpHeaders.contentRangeHeader);
        if (range != 'bytes $offset-${spec.bytes - 1}/${spec.bytes}') {
          throw const HttpException(
            'The server returned the wrong download range.',
          );
        }
      } else {
        throw HttpException('Download failed (HTTP ${response.statusCode}).');
      }
      if (response.contentLength >= 0 &&
          response.contentLength != spec.bytes - offset) {
        throw const HttpException('Unexpected model file size.');
      }

      _checkStopped();
      final sink = partial.openWrite(
        mode: offset > 0 ? FileMode.append : FileMode.write,
      );
      var unflushed = 0;
      var nextSpaceCheck = offset + _storageCheckInterval;
      try {
        report(offset);
        await for (final chunk in response.timeout(_stallTimeout)) {
          _checkStopped();
          if (offset + chunk.length > spec.bytes) {
            throw const HttpException(
              'The model file exceeded its expected size.',
            );
          }
          sink.add(chunk);
          offset += chunk.length;
          unflushed += chunk.length;
          if (unflushed >= _flushInterval || offset >= nextSpaceCheck) {
            await sink.flush();
            unflushed = 0;
          }
          if (offset >= nextSpaceCheck) {
            await _checkSpace(root, spec.bytes - offset);
            nextSpaceCheck = offset + _storageCheckInterval;
          }
          report(offset);
        }
      } finally {
        await sink.close();
      }
    }

    _checkStopped();
    if (await _length(partial) != spec.bytes) {
      throw const HttpException(
        'The download stopped early. Your progress has been saved.',
      );
    }
    report(spec.bytes, verifying: true);
    final digest = await _hash(partial);
    _checkStopped();
    if (digest != spec.sha256) {
      await partial.delete();
      throw const HttpException(
        'Model checksum did not match. Download this file again.',
      );
    }
    await partial.rename(target.path);
    await _record(root, spec, target, receipts);
    report(spec.bytes);
  }

  Future<void> _checkSpace(Directory root, int remaining) async {
    final info = await deviceInfo(root.path);
    final available = info['availableBytes'] as int?;
    if (available == null) {
      throw StateError('Could not measure available iPhone storage.');
    }
    final required = remaining + reserveBytes;
    if (available < required) throw StorageTooSmall(required, available);
  }

  void _checkStopped() {
    if (_stopped) throw const DownloadStopped();
  }

  File _file(Directory root, ModelFile spec) =>
      File(path.join(root.path, spec.name));

  File _partial(File file) => File('${file.path}.part');

  Future<int> _storedBytes(File file) async =>
      await _length(file) + await _length(_partial(file));

  Future<int> _length(File file) async {
    final stat = await file.stat();
    return stat.type == FileSystemEntityType.file ? stat.size : 0;
  }

  Future<void> _removeIfPresent(File file) async {
    if (await file.exists()) await file.delete();
  }

  Future<Map<String, dynamic>> _readReceipts(Directory root) async {
    try {
      final json = jsonDecode(
        await File(path.join(root.path, 'verified.json')).readAsString(),
      );
      return json is Map<String, dynamic> ? json : {};
    } on FileSystemException {
      return {};
    } on FormatException {
      return {};
    }
  }

  Future<bool> _verified(
    File file,
    ModelFile spec,
    Map<String, dynamic> receipts,
  ) async {
    final receipt = receipts[spec.name];
    if (receipt is! Map ||
        receipt['sha256'] != spec.sha256 ||
        receipt['bytes'] != spec.bytes) {
      return false;
    }
    final stat = await file.stat();
    return stat.type == FileSystemEntityType.file &&
        stat.size == spec.bytes &&
        stat.modified.microsecondsSinceEpoch == receipt['modified'];
  }

  Future<String> _hash(File file) {
    final filename = file.path;
    return Isolate.run(
      () async =>
          (await sha256.bind(File(filename).openRead()).first).toString(),
    );
  }

  Future<void> _record(
    Directory root,
    ModelFile spec,
    File target,
    Map<String, dynamic> receipts,
  ) async {
    final stat = await target.stat();
    receipts[spec.name] = {
      'sha256': spec.sha256,
      'bytes': spec.bytes,
      'modified': stat.modified.microsecondsSinceEpoch,
    };
    await _writeReceipts(root, receipts);
  }

  Future<void> _writeReceipts(
    Directory root,
    Map<String, dynamic> receipts,
  ) async {
    final pending = File(path.join(root.path, 'verified.json.part'));
    await pending.writeAsString(jsonEncode(receipts), flush: true);
    await pending.rename(path.join(root.path, 'verified.json'));
  }
}
