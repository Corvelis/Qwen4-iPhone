import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../app_controller.dart';
import '../data/model_store.dart';
import 'answer_markdown.dart';
import 'style.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.app, required this.openModels});
  final AppController app;
  final VoidCallback openModels;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _composer = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  bool _picking = false;
  bool _follow = true;
  bool _scrollQueued = false;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    app.addListener(_conversationChanged);
    _scroll.addListener(() {
      if (_scroll.hasClients && !_scrollQueued) {
        _follow = _scroll.position.extentAfter < 100;
      }
    });
  }

  @override
  void dispose() {
    app.removeListener(_conversationChanged);
    _composer.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _conversationChanged() {
    if (!_follow || _scrollQueued) return;
    _scrollQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
      _scrollQueued = false;
    });
  }

  void _send() {
    if (!app.canSend ||
        _composer.text.trim().isEmpty && app.attachedPhoto == null) {
      return;
    }
    final text = _composer.text;
    _composer.clear();
    _focus.unfocus();
    _follow = true;
    app.send(
      text.trim().isEmpty
          ? tr(context, 'Describe this photo.', 'この写真を説明して。')
          : text,
    );
  }

  Future<void> _selectPhoto() async {
    if (_picking || app.generating) return;
    if (app.modelPaths?.vision == null) {
      widget.openModels();
      return;
    }
    _picking = true;
    try {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(
                    Icons.photo_library_outlined,
                    color: Palette.accent,
                  ),
                  title: Text(tr(sheet, 'Choose a photo', '写真を選ぶ')),
                  onTap: () => Navigator.pop(sheet, ImageSource.gallery),
                ),
                ListTile(
                  leading: const Icon(
                    Icons.camera_alt_outlined,
                    color: Palette.accent,
                  ),
                  title: Text(tr(sheet, 'Take a photo', '写真を撮る')),
                  onTap: () => Navigator.pop(sheet, ImageSource.camera),
                ),
              ],
            ),
          ),
        ),
      );
      if (source == null || !mounted) return;
      final photo = await _picker.pickImage(
        source: source,
        requestFullMetadata: false,
      );
      if (photo == null || !mounted) return;
      app.attachPhoto(photo.path);
      _focus.requestFocus();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                context,
                'Could not open the camera or photo. Check permissions.',
                'カメラまたは写真を開けませんでした。アクセス許可を確認してください。',
              ),
            ),
          ),
        );
      }
    } finally {
      _picking = false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) => Column(
      children: [
        Expanded(
          child: app.turns.isEmpty
              ? _welcome(context)
              : ListView.builder(
                  controller: _scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  itemCount: app.turns.length,
                  itemBuilder: (context, i) => _TurnView(
                    turn: app.turns[i],
                    streaming: app.generating && i == app.turns.length - 1,
                    stopping: app.stopping && i == app.turns.length - 1,
                  ),
                ),
        ),
        _composerView(context),
      ],
    ),
  );

  Widget _welcome(BuildContext context) {
    final active = app.activeModel;
    final status = app.loading
        ? tr(context, 'Checking model…', 'モデルを確認中…')
        : app.downloading != null
        ? tr(context, 'Downloading…', 'ダウンロード中…')
        : app.modelPaths?.vision != null
        ? tr(context, 'Text and photos ready', 'テキストと写真を利用可能')
        : active != null
        ? tr(context, 'Text ready', 'テキストを利用可能')
        : tr(context, 'Get the model', 'モデルを取得');
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          sliver: SliverToBoxAdapter(
            child: Material(
              color: Palette.surface,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: widget.openModels,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        active != null
                            ? Icons.check_circle_outline_rounded
                            : Icons.download_rounded,
                        color: Palette.accent,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(switch (active) {
                              null => 'Qwen4 35B-A3B',
                              QwenVariant.custom => 'Qwen4 · GGUF',
                              _ => 'Qwen4 35B-A3B · ${active.label}',
                            }, style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 3),
                            Text(
                              status,
                              style: const TextStyle(
                                color: Palette.muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Palette.muted,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 56),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(context, 'New conversation', '新しい会話'),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 20),
                _Starter(
                  icon: Icons.notes_rounded,
                  title: tr(context, 'Ask how rainbows form', '虹ができる仕組みを聞く'),
                  onTap: () {
                    _composer.text = tr(
                      context,
                      'Explain how a rainbow forms in simple terms.',
                      '虹ができる仕組みを簡単に説明して',
                    );
                    _focus.requestFocus();
                  },
                ),
                _Starter(
                  icon: Icons.photo_outlined,
                  title: tr(context, 'Ask about a photo', '写真について質問する'),
                  onTap: _selectPhoto,
                ),
                const Divider(height: 1),
                if (app.warmError case final error?) ...[
                  const SizedBox(height: 16),
                  Notice(errorLabel(context, error), warning: true),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _composerView(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
    decoration: const BoxDecoration(color: Palette.background),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (app.attachedPhoto case final image?)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              children: [
                _Photo(image, width: 46, height: 46),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    app.warming
                        ? tr(context, 'Preparing photo…', '写真を準備中…')
                        : tr(
                            context,
                            'Photo · ${app.settings.imageDimension} px',
                            '写真 · 長辺 ${app.settings.imageDimension} px',
                          ),
                    style: const TextStyle(color: Palette.muted, fontSize: 13),
                  ),
                ),
                IconButton(
                  tooltip: tr(context, 'Remove photo', '写真を外す'),
                  onPressed: app.clearPhoto,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Palette.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Palette.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(3, 0, 0, 2),
                child: IconButton(
                  tooltip: tr(context, 'Attach photo', '写真を添付'),
                  onPressed: app.generating ? null : _selectPhoto,
                  color: Palette.accent,
                  icon: const Icon(Icons.photo_outlined, size: 23),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _composer,
                  focusNode: _focus,
                  minLines: 1,
                  maxLines: 4,
                  keyboardType: TextInputType.multiline,
                  onTapOutside: (_) => _focus.unfocus(),
                  style: const TextStyle(fontSize: 16, height: 1.32),
                  decoration: InputDecoration(
                    hintText: app.warming && app.attachedPhoto == null
                        ? tr(context, 'Preparing Qwen4…', 'Qwen4を準備中…')
                        : tr(context, 'Write a message', 'メッセージを入力'),
                    filled: false,
                    counterText: '',
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 15,
                      horizontal: 4,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 4, 6, 5),
                child: ValueListenableBuilder(
                  valueListenable: _composer,
                  builder: (context, value, _) => IconButton.filled(
                    tooltip: app.generating
                        ? tr(context, 'Stop reply', '応答を停止')
                        : tr(context, 'Send', '送信'),
                    onPressed: app.generating
                        ? app.stopping
                              ? null
                              : app.stopGeneration
                        : app.canSend &&
                              (value.text.trim().isNotEmpty ||
                                  app.attachedPhoto != null)
                        ? _send
                        : null,
                    icon: Icon(
                      app.generating
                          ? Icons.stop_rounded
                          : Icons.arrow_upward_rounded,
                      size: 22,
                    ),
                    style: IconButton.styleFrom(
                      disabledBackgroundColor: Palette.raised,
                      disabledForegroundColor: Palette.muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Starter extends StatelessWidget {
  const _Starter({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: onTap,
      child: Section(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
        child: Row(
          children: [
            Icon(icon, color: Palette.accent, size: 21),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.bodyMedium),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.arrow_forward_rounded,
              color: Palette.muted,
              size: 17,
            ),
          ],
        ),
      ),
    ),
  );
}

class _TurnView extends StatelessWidget {
  const _TurnView({
    required this.turn,
    required this.streaming,
    required this.stopping,
  });
  final ChatTurn turn;
  final bool streaming;
  final bool stopping;

  @override
  Widget build(BuildContext context) {
    final answer = turn.answer;
    final stats = turn.stats;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 315),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Palette.accentBackground,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (turn.image case final image?)
                    _Photo(image, width: 208, height: 132),
                  if (turn.image != null && turn.question.isNotEmpty)
                    const SizedBox(height: 8),
                  if (turn.question.isNotEmpty)
                    SelectableText(
                      turn.question,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Qwen4',
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(color: Palette.muted),
              ),
              const SizedBox(height: 6),
              if (answer.isNotEmpty)
                AnswerMarkdown(
                  answer,
                  truncated: turn.stopped || stats?.limitReached == true,
                ),
              if (streaming && answer.isEmpty)
                Row(
                  children: [
                    const SizedBox.square(
                      dimension: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        stopping
                            ? tr(context, 'Stopping…', '停止中…')
                            : turn.isThinking
                            ? tr(context, 'Thinking…', '推論中…')
                            : tr(context, 'Preparing a reply…', '応答を準備中…'),
                        style: const TextStyle(color: Palette.muted),
                      ),
                    ),
                  ],
                ),
              if (turn.error case final error?)
                Notice(errorLabel(context, error), warning: true),
              if (!streaming && turn.stopped)
                Text(
                  tr(context, 'Stopped', '停止しました'),
                  style: const TextStyle(color: Palette.muted),
                ),
              if (!streaming && stats != null && stats.outputTokens > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    spacing: 7,
                    runSpacing: 6,
                    children: [
                      _Stat(
                        tr(
                          context,
                          '${(stats.firstTokenMs / 1000).toStringAsFixed(2)} s first token',
                          '最初のトークン ${(stats.firstTokenMs / 1000).toStringAsFixed(2)}秒',
                        ),
                      ),
                      _Stat(
                        '${stats.tokensPerSecond.toStringAsFixed(1)} tok/s',
                      ),
                      _Stat(
                        'Prefill ${(stats.prefillMs / 1000).toStringAsFixed(2)} s',
                      ),
                      if (stats.limitReached)
                        _Stat(tr(context, 'Output limit', '出力上限')),
                    ],
                  ),
                ),
              if (!streaming && answer.isEmpty && stats != null)
                Text(
                  tr(
                    context,
                    'No reply. Try increasing the output limit.',
                    '応答がありません。出力上限を増やしてお試しください。',
                  ),
                  style: const TextStyle(color: Palette.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label);
  final String label;
  @override
  Widget build(BuildContext context) =>
      Text(label, style: const TextStyle(fontSize: 11, color: Palette.muted));
}

class _Photo extends StatelessWidget {
  const _Photo(this.path, {required this.width, required this.height});
  final String path;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: Image.file(
      File(path),
      width: width,
      height: height,
      cacheWidth: (width * 2).round(),
      fit: BoxFit.cover,
      semanticLabel: tr(context, 'Attached photo', '添付した写真'),
      errorBuilder: (context, _, __) => SizedBox(
        width: width,
        height: height,
        child: const Icon(Icons.photo_outlined, color: Palette.accent),
      ),
    ),
  );
}
