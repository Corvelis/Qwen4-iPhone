import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:qwen_runtime/qwen_runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/custom_gguf.dart';
import 'data/model_store.dart';
import 'data/settings.dart';

class GenerationStats {
  const GenerationStats(this.values);
  final Map<String, dynamic> values;

  int get inputTokens => values['inputTokens'] as int? ?? 0;
  int get cachedTokens => values['cachedTokens'] as int? ?? 0;
  int get outputTokens => values['outputTokens'] as int? ?? 0;
  double get firstTokenMs => (values['firstTokenMs'] as num?)?.toDouble() ?? 0;
  double get prefillMs => (values['prefillMs'] as num?)?.toDouble() ?? 0;
  double get decodeMs => (values['decodeMs'] as num?)?.toDouble() ?? 0;
  double get tokensPerSecond =>
      decodeMs > 0 ? outputTokens * 1000 / decodeMs : 0;
  bool get limitReached => values['limitReached'] == true;
}

class ChatTurn {
  ChatTurn(this.question, this.image);

  final String question;
  final String? image;
  String raw = '';
  Object? error;
  GenerationStats? stats;
  bool stopped = false;

  // Keep reasoning out of the next turn while preserving the answer itself.
  String get answer {
    var text = raw.trimLeft();
    if (text.isEmpty || '<think>'.startsWith(text)) return '';
    if (text.startsWith('<think>')) {
      final end = text.indexOf('</think>');
      if (end == -1) return '';
      text = text.substring(end + '</think>'.length).trimLeft();
    }
    return text;
  }

  bool get isThinking =>
      raw.trimLeft().startsWith('<think>') && !raw.contains('</think>');
}

class AppController extends ChangeNotifier {
  AppController({ModelStore? modelStore}) : runtime = QwenRuntime() {
    models = modelStore ?? ModelStore(deviceInfo: runtime.deviceInfo);
  }

  final QwenRuntime runtime;
  late final ModelStore models;
  static const _modelPreference = 'qwen4.activeModel';
  QwenVariant _preferredModel = QwenVariant.iq3s;

  QwenSettings settings = const QwenSettings();
  ModelStorage? storage;
  CustomGguf? customGguf;
  DownloadProgress? progress;
  Object? storageError;
  Object? warmError;
  ({ModelDownload selection, QwenVariant variant})? downloading;
  String? attachedPhoto;
  final List<ChatTurn> turns = [];
  bool loading = true;
  bool generating = false;
  bool stopping = false;
  bool deleting = false;
  bool switchingModel = false;
  bool pickingGguf = false;
  bool downloadStopped = false;
  bool stoppingDownload = false;
  Future<void>? _warmTask;
  bool _disposed = false;

  bool get warming => _warmTask != null;
  bool get changingModels =>
      loading ||
      downloading != null ||
      deleting ||
      switchingModel ||
      pickingGguf;
  QwenVariant? get activeModel {
    if (_hasModel(_preferredModel)) return _preferredModel;
    for (final variant in QwenVariant.values) {
      if (_hasModel(variant)) return variant;
    }
    return null;
  }

  bool _hasModel(QwenVariant variant) => variant == QwenVariant.custom
      ? customGguf != null
      : storage?.text[variant]?.installed == true;

  ModelPaths? get modelPaths => activeModel == QwenVariant.custom
      ? customGguf?.paths
      : storage?.pathsFor(activeModel);
  bool get canSend => activeModel != null && !generating && !changingModels;

  Future<void> start() async {
    try {
      settings = await QwenSettings.load();
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(_modelPreference);
      _preferredModel = QwenVariant.values.firstWhere(
        (variant) => variant.name == saved,
        orElse: () => QwenVariant.iq3s,
      );
      customGguf = CustomGguf.load(preferences);
    } catch (error) {
      warmError = error;
    }
    await _refreshStorage();
    loading = false;
    _changed();
    _warm();
  }

  Future<void> retryStorage() async {
    if (changingModels || generating) return;
    loading = true;
    storageError = null;
    _changed();
    await _refreshStorage();
    loading = false;
    _changed();
  }

  Future<void> saveSettings(QwenSettings value) async {
    await value.save();
    final needsWarm =
        settings.context != value.context ||
        settings.imageDimension != value.imageDimension ||
        settings.systemPrompt != value.systemPrompt ||
        settings.thinking != value.thinking;
    settings = value;
    _changed();
    if (needsWarm) _warm(photo: attachedPhoto);
  }

  void attachPhoto(String path) {
    attachedPhoto = path;
    _changed();
    _warm(photo: path);
  }

  void clearPhoto() {
    attachedPhoto = null;
    _changed();
  }

  void clearConversation() {
    if (generating) return;
    turns.clear();
    attachedPhoto = null;
    _changed();
    _warm();
  }

  Future<void> download(
    ModelDownload selection, {
    QwenVariant variant = QwenVariant.iq3s,
  }) async {
    if (changingModels || generating || storage?.supported != true) return;
    storageError = null;
    downloadStopped = false;
    downloading = (selection: selection, variant: variant);
    progress = null;
    _changed();
    final clock = Stopwatch()..start();
    try {
      if (_warmTask != null) {
        await runtime.cancel();
        await _warmTask;
      }
      if (stoppingDownload) throw const DownloadStopped();
      await models.download(selection, (update) {
        final phaseChanged =
            progress?.verifying != update.verifying ||
            progress?.part != update.part;
        progress = update;
        if (phaseChanged || clock.elapsedMilliseconds >= 100) {
          clock.reset();
          _changed();
        }
      }, variant: variant);
    } on DownloadStopped {
      downloadStopped = true;
    } catch (error) {
      storageError = error;
    } finally {
      await _refreshStorage();
      downloading = null;
      stoppingDownload = false;
      progress = null;
      _changed();
      if (storageError == null && !downloadStopped) _warm();
    }
  }

  void stopDownload() {
    if (downloading == null || stoppingDownload) return;
    stoppingDownload = true;
    models.stop();
    _changed();
  }

  Future<void> selectModel(QwenVariant variant) async {
    if (changingModels ||
        generating ||
        activeModel == variant ||
        !_hasModel(variant)) {
      return;
    }
    switchingModel = true;
    storageError = null;
    _changed();
    try {
      await runtime.release();
      await _warmTask;
      warmError = null;
      await _rememberModel(variant);
    } catch (error) {
      storageError = error;
    } finally {
      switchingModel = false;
      _changed();
      _warm(photo: attachedPhoto);
    }
  }

  Future<void> pickGguf({bool projector = false}) async {
    final previous = customGguf;
    if (changingModels || generating || (projector && previous == null)) return;
    final resumeWarm = warming;
    final activatesModel = !projector || activeModel == QwenVariant.custom;
    var updated = false;
    pickingGguf = true;
    storageError = null;
    _changed();
    try {
      if (resumeWarm) {
        await runtime.cancel();
        await _warmTask;
      }
      final selection = await runtime.pickGguf(projector: projector);
      if (selection == null || _disposed) return;
      final files = selection.map(GgufFile.fromJson).toList();
      if (files.isEmpty || (projector && files.length != 1)) {
        throw const FormatException('Invalid GGUF file selection.');
      }
      final model = projector
          ? CustomGguf(previous!.shards, files.single)
          : CustomGguf(files);
      await _setCustomGguf(model, reload: activatesModel);
      updated = true;
      if (!projector) await _rememberModel(QwenVariant.custom);
    } catch (error) {
      storageError = error;
    } finally {
      pickingGguf = false;
      _changed();
      if (resumeWarm || (updated && activatesModel)) {
        _warm(photo: attachedPhoto);
      }
    }
  }

  Future<void> disconnectGguf({bool projectorOnly = false}) async {
    final model = customGguf;
    if (changingModels || generating || model == null) return;
    final reload = activeModel == QwenVariant.custom;
    switchingModel = true;
    storageError = null;
    _changed();
    try {
      await _setCustomGguf(
        projectorOnly ? CustomGguf(model.shards) : null,
        reload: reload,
      );
    } catch (error) {
      storageError = error;
    } finally {
      switchingModel = false;
      _changed();
      if (reload) _warm(photo: attachedPhoto);
    }
  }

  Future<void> _setCustomGguf(CustomGguf? model, {required bool reload}) async {
    if (reload) {
      await runtime.release();
      await _warmTask;
      warmError = null;
    }
    await CustomGguf.save(model);
    customGguf = model;
    if (reload && model?.projector == null) attachedPhoto = null;
  }

  Future<void> removeModel({required QwenVariant? variant}) async {
    if (changingModels || generating) return;
    final affectsActive = variant == null || variant == activeModel;
    deleting = true;
    storageError = null;
    warmError = null;
    downloadStopped = false;
    _changed();
    try {
      if (affectsActive) {
        await runtime.release();
        await _warmTask;
        warmError = null;
      }
      await models.remove(variant: variant);
      if (variant == null) attachedPhoto = null;
    } catch (error) {
      storageError = error;
    } finally {
      await _refreshStorage();
      deleting = false;
      _changed();
      if (affectsActive && storageError == null) _warm(photo: attachedPhoto);
    }
  }

  Future<void> send(String text) async {
    final paths = modelPaths;
    final variant = activeModel;
    final photo = attachedPhoto;
    final trimmed = text.trim();
    if (!canSend || paths == null || trimmed.isEmpty && photo == null) return;

    final current = ChatTurn(trimmed, photo);
    final activeSettings = settings;
    var window = [..._history(activeSettings), current];
    turns.add(current);
    attachedPhoto = null;
    generating = true;
    stopping = false;
    warmError = null;
    _changed();

    try {
      await _warmTask;
      if (stopping || _disposed) {
        current.stopped = true;
        return;
      }
      while (true) {
        try {
          final result = await runtime.generate(
            _request(paths, window, activeSettings, variant),
            (delta) {
              current.raw += delta;
              _changed();
            },
          );
          current.raw = result['text'] as String? ?? current.raw;
          current.stats = GenerationStats(result);
          break;
        } on PlatformException catch (error) {
          if (error.code != 'context_full' ||
              window.length == 1 ||
              current.raw.isNotEmpty) {
            rethrow;
          }
          window = window.sublist(1);
        }
      }
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') {
        current.stopped = true;
      } else {
        current.error = error;
      }
    } catch (error) {
      current.error = error;
    } finally {
      stopping = false;
      generating = false;
      _changed();
    }
  }

  Future<void> stopGeneration() async {
    if (!generating || stopping) return;
    stopping = true;
    _changed();
    try {
      await runtime.cancel();
    } catch (_) {
      stopping = false;
      _changed();
    }
  }

  Future<void> _refreshStorage() async {
    try {
      storage = await models.inspect();
      final active = activeModel;
      if (active != null && active != _preferredModel) {
        await _rememberModel(active);
      }
    } catch (error) {
      storageError ??= error;
    }
  }

  Future<void> _rememberModel(QwenVariant variant) async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setString(_modelPreference, variant.name)) {
      throw StateError('Could not save the active Qwen4 model.');
    }
    _preferredModel = variant;
  }

  void _warm({String? photo}) {
    final paths = modelPaths;
    final variant = activeModel;
    if (paths == null ||
        storage?.supported != true ||
        changingModels ||
        generating ||
        _disposed) {
      return;
    }

    final requestedSettings = settings;
    final previous = _warmTask;
    Future<void> prepare() async {
      try {
        if (previous != null) {
          await runtime.cancel();
          await previous;
        }
        if (_disposed || changingModels) return;
        final request = photo != null && paths.vision != null
            ? _request(
                paths,
                [..._history(requestedSettings), ChatTurn('', photo)],
                requestedSettings,
                variant,
              )
            : {
                ...paths.textRequest,
                ...requestedSettings.parametersFor(variant),
                'messages': _system(requestedSettings),
              };
        await runtime.prepare(request);
      } on PlatformException catch (error) {
        if (error.code != 'cancelled' && error.code != 'context_full') {
          warmError = error;
        }
      } catch (error) {
        warmError = error;
      }
    }

    final task = prepare();
    _warmTask = task;
    _changed();
    unawaited(
      task.whenComplete(() {
        if (identical(_warmTask, task)) {
          _warmTask = null;
          _changed();
        }
      }),
    );
  }

  Iterable<ChatTurn> _history(QwenSettings config) {
    final completed = turns.where(
      (turn) => turn.answer.isNotEmpty && turn.error == null,
    );
    return config.context <= 2048 ? completed.takeLast(11) : completed;
  }

  Map<String, Object> _request(
    ModelPaths paths,
    List<ChatTurn> window,
    QwenSettings config,
    QwenVariant? variant,
  ) {
    final messages = _system(config);
    int? imageIndex;
    String? photo;
    for (final turn in window) {
      if (turn.image != null && paths.vision != null) {
        imageIndex = messages.length;
        photo = turn.image;
      }
      messages.add({
        'role': 'user',
        'content': turn.question.isEmpty
            ? 'Describe this photo.'
            : turn.question,
      });
      if (turn.answer.isNotEmpty) {
        messages.add({'role': 'assistant', 'content': turn.answer.trimRight()});
      }
    }
    return {
      ...paths.textRequest,
      ...config.parametersFor(variant),
      'messages': messages,
      if (photo != null) ...{
        'image': photo,
        'imageIndex': imageIndex!,
        ...paths.visionRequest,
      },
    };
  }

  List<Map<String, String>> _system(QwenSettings config) => [
    if (config.systemPrompt.trim().isNotEmpty)
      {'role': 'system', 'content': config.systemPrompt.trim()},
  ];

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    models.stop();
    unawaited(runtime.release().catchError((Object _) {}));
    super.dispose();
  }
}

extension<T> on Iterable<T> {
  Iterable<T> takeLast(int count) {
    final list = toList();
    return list.skip(list.length > count ? list.length - count : 0);
  }
}
