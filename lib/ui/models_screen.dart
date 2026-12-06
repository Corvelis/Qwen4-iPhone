import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../data/model_store.dart';
import 'style.dart';

class ModelsScreen extends StatelessWidget {
  const ModelsScreen({super.key, required this.app});
  final AppController app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final storage = app.storage;
      final available = storage?.availableBytes;
      final actionable =
          storage?.supported == true && !app.changingModels && !app.generating;
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 26),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(context, 'Models', 'モデル'),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              IconButton(
                tooltip: tr(context, 'Refresh storage', '容量を更新'),
                color: Palette.accent,
                onPressed: app.changingModels || app.generating
                    ? null
                    : app.retryStorage,
                icon: const Icon(Icons.refresh_rounded, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Section(
            child: Row(
              children: [
                Expanded(
                  child: _Capacity(
                    label: tr(context, 'Model storage', 'モデル使用容量'),
                    value: storage != null ? gigabytes(storage.usedBytes) : '—',
                  ),
                ),
                Expanded(
                  child: _Capacity(
                    label: tr(context, 'Available', '空き容量'),
                    value: available == null ? '—' : gigabytes(available),
                  ),
                ),
              ],
            ),
          ),
          if (app.loading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (storage != null && !storage.supported) ...[
            const SizedBox(height: 12),
            Notice(
              tr(
                context,
                'Requires a supported iPhone with 12 GB of RAM.',
                'RAM 12 GBの対応iPhoneが必要です。',
              ),
              warning: true,
            ),
          ],
          if (app.storageError case final error?) ...[
            const SizedBox(height: 12),
            Notice(errorLabel(context, error), warning: true),
            if (storage == null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: app.retryStorage,
                  child: Text(tr(context, 'Check storage again', '容量を再確認')),
                ),
              ),
          ],
          if (app.downloadStopped) ...[
            const SizedBox(height: 12),
            Notice(tr(context, 'Download paused', 'ダウンロードを中断しました')),
          ],
          if (app.downloading case final download?) ...[
            const SizedBox(height: 12),
            _DownloadPanel(
              model: download.selection == ModelDownload.vision
                  ? tr(context, 'Vision', '画像入力')
                  : download.variant.label,
              progress: app.progress,
              onStop: app.stoppingDownload ? null : app.stopDownload,
            ),
          ],
          if (app.deleting) ...[
            const SizedBox(height: 12),
            Notice(tr(context, 'Removing the model…', 'モデルを削除中…')),
          ],
          const SizedBox(height: 18),
          Text('Qwen4 35B-A3B', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          for (final variant in QwenModel.firstShards.keys)
            _textEntry(context, variant, actionable),
          _ModelEntry(
            icon: Icons.photo_outlined,
            title: tr(context, 'Vision', '画像入力'),
            bytes: app.models.visionSize,
            installed: storage?.visionPath != null,
            controls: [
              if (storage?.visionPath == null)
                FilledButton.icon(
                  onPressed:
                      actionable &&
                          storage?.text.values.any(
                                (model) => model.installed,
                              ) ==
                              true
                      ? () => app.download(ModelDownload.vision)
                      : null,
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(
                    (storage?.visionBytes ?? 0) > 0
                        ? tr(context, 'Resume vision download', '画像用の取得を再開')
                        : tr(context, 'Add vision', '画像機能を追加'),
                  ),
                ),
              if ((storage?.visionBytes ?? 0) > 0)
                TextButton.icon(
                  onPressed: actionable
                      ? () => _confirmRemoval(context, variant: null)
                      : null,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(tr(context, 'Delete vision', '画像用を削除')),
                ),
            ],
          ),
          _customGguf(context),
        ],
      );
    },
  );

  Widget _customGguf(BuildContext context) {
    final custom = app.customGguf;
    final active = app.activeModel == QwenVariant.custom;
    final enabled = !app.changingModels && !app.generating;
    final theme = Theme.of(context);
    return Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(context, 'Your GGUF files', '自分のGGUFファイル'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 5),
          if (custom == null)
            Text(
              tr(
                context,
                'For split GGUFs, select all parts together.',
                '分割GGUFは全ファイルをまとめて選択。',
              ),
              style: theme.textTheme.bodySmall,
            )
          else ...[
            Text(
              custom.shards.first.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
            if (custom.shards.length > 1)
              Text(
                tr(
                  context,
                  '${custom.shards.length} shards',
                  '${custom.shards.length}分割',
                ),
                style: theme.textTheme.bodySmall,
              ),
            if (custom.projector case final projector?)
              Text(
                projector.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            if (active)
              Text(
                tr(context, 'In use', '使用中'),
                style: const TextStyle(color: Palette.accent, fontSize: 13),
              ),
          ],
          if (app.pickingGguf) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (active && app.warmError != null) ...[
            const SizedBox(height: 10),
            Notice(errorLabel(context, app.warmError!), warning: true),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (custom != null && !active)
                FilledButton(
                  onPressed: enabled
                      ? () => app.selectModel(QwenVariant.custom)
                      : null,
                  child: Text(tr(context, 'Use this model', 'このモデルを使う')),
                ),
              OutlinedButton.icon(
                onPressed: enabled ? () => app.pickGguf() : null,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: Text(tr(context, 'Choose GGUF files', 'GGUFを選ぶ')),
              ),
              if (custom != null) ...[
                OutlinedButton(
                  onPressed: enabled
                      ? () => app.pickGguf(projector: true)
                      : null,
                  child: Text(tr(context, 'Choose mmproj', '画像用mmprojを選ぶ')),
                ),
                if (custom.projector != null)
                  TextButton(
                    onPressed: enabled
                        ? () => app.disconnectGguf(projectorOnly: true)
                        : null,
                    child: Text(tr(context, 'Unlink mmproj', '画像用の指定を解除')),
                  ),
                TextButton(
                  onPressed: enabled ? () => app.disconnectGguf() : null,
                  child: Text(tr(context, 'Unlink model', 'モデルの指定を解除')),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _textEntry(
    BuildContext context,
    QwenVariant variant,
    bool actionable,
  ) {
    final model = app.storage?.text[variant];
    final installed = model?.installed == true;
    final active = app.activeModel == variant;
    final hasFiles = (model?.firstShardBytes ?? 0) > 0;
    return _ModelEntry(
      icon: Icons.chat_bubble_outline_rounded,
      title: variant.label,
      detail: switch (variant) {
        QwenVariant.q4km => tr(context, '4-bit quantization', '4bit量子化'),
        QwenVariant.jaNoZhLeak => tr(
          context,
          'Japanese-adjusted · UD-IQ4_XS',
          '日本語調整版 · UD-IQ4_XS',
        ),
        _ => null,
      },
      bytes: app.models.textSize(variant),
      installed: installed,
      active: active,
      controls: [
        if (installed && !active)
          FilledButton(
            onPressed: actionable ? () => app.selectModel(variant) : null,
            child: Text(tr(context, 'Use this model', 'このモデルを使う')),
          ),
        if (!installed) ...[
          FilledButton.icon(
            onPressed: actionable
                ? () => app.download(ModelDownload.text, variant: variant)
                : null,
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text(
              hasFiles
                  ? tr(context, 'Resume text download', 'テキストの取得を再開')
                  : tr(context, 'Download text', 'テキストを取得'),
            ),
          ),
          if (app.storage?.visionPath == null)
            OutlinedButton(
              onPressed: actionable
                  ? () => app.download(ModelDownload.both, variant: variant)
                  : null,
              child: Text(tr(context, 'Get text and vision', '画像対応込みで取得')),
            ),
        ],
        if (hasFiles)
          TextButton.icon(
            onPressed: actionable
                ? () => _confirmRemoval(context, variant: variant)
                : null,
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: Text(tr(context, 'Delete model', 'モデルを削除')),
          ),
      ],
    );
  }

  Future<void> _confirmRemoval(
    BuildContext context, {
    required QwenVariant? variant,
  }) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          variant == null
              ? tr(dialog, 'Delete vision files?', '画像用ファイルを削除しますか？')
              : tr(
                  dialog,
                  'Delete ${variant.label}?',
                  '${variant.label}を削除しますか？',
                ),
        ),
        content: Text(
          tr(
            dialog,
            'Partial downloads are also removed.',
            'ダウンロード途中のファイルも削除します。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(tr(dialog, 'Cancel', 'キャンセル')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(tr(dialog, 'Delete', '削除')),
          ),
        ],
      ),
    );
    if (remove == true) await app.removeModel(variant: variant);
  }
}

class _Capacity extends StatelessWidget {
  const _Capacity({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: Palette.muted, fontSize: 12)),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.6,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class _ModelEntry extends StatelessWidget {
  const _ModelEntry({
    required this.icon,
    required this.title,
    this.detail,
    required this.bytes,
    required this.installed,
    this.active = false,
    required this.controls,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final int bytes;
  final bool installed;
  final bool active;
  final List<Widget> controls;

  @override
  Widget build(BuildContext context) => Section(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, color: Palette.accent, size: 21),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (detail case final value?) ...[
                    const SizedBox(height: 3),
                    Text(
                      value,
                      style: const TextStyle(
                        color: Palette.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              gigabytes(bytes),
              style: const TextStyle(
                color: Palette.muted,
                fontSize: 13,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (installed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Icon(
                  Icons.check_rounded,
                  size: 17,
                  color: Palette.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  active
                      ? tr(context, 'In use', '使用中')
                      : tr(context, 'Ready', '利用可能'),
                  style: const TextStyle(color: Palette.accent, fontSize: 13),
                ),
              ],
            ),
          ),
        if (controls.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: controls),
        ],
      ],
    ),
  );
}

class _DownloadPanel extends StatelessWidget {
  const _DownloadPanel({
    required this.model,
    required this.progress,
    required this.onStop,
  });
  final String model;
  final DownloadProgress? progress;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final value = progress;
    final status = onStop == null
        ? tr(context, 'Pausing…', '中断しています…')
        : value?.verifying == true
        ? tr(context, 'Verifying…', '検証中…')
        : tr(context, 'Downloading…', 'ダウンロード中…');
    return Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$model · $status',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: value == null || value.verifying
                ? null
                : value.bytes / value.total,
            minHeight: 3,
            borderRadius: BorderRadius.circular(9),
          ),
          const SizedBox(height: 8),
          if (value != null)
            Text(
              '${gigabytes(value.bytes)} / ${gigabytes(value.total)}  ·  ${value.part}/${value.parts}',
              style: const TextStyle(color: Palette.muted, fontSize: 13),
            ),
          TextButton(
            onPressed: onStop,
            child: Text(tr(context, 'Pause', '中断する')),
          ),
        ],
      ),
    );
  }
}
