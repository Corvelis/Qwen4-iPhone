import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../data/model_store.dart';
import '../data/settings.dart';
import 'style.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.app});
  final AppController app;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late QwenSettings _draft;
  late String _saved;
  late final TextEditingController _prompt;
  bool _saving = false;

  AppController get app => widget.app;

  @override
  void initState() {
    super.initState();
    _draft = app.settings;
    _saved = _draft.encoded;
    _prompt = TextEditingController(text: _draft.systemPrompt);
    app.addListener(_syncSettings);
  }

  void _syncSettings() {
    final latest = app.settings;
    if (_saved == latest.encoded) return;
    setState(() {
      _saved = latest.encoded;
      _draft = latest;
      if (_prompt.text != latest.systemPrompt) {
        _prompt.text = latest.systemPrompt;
      }
    });
  }

  @override
  void dispose() {
    app.removeListener(_syncSettings);
    _prompt.dispose();
    super.dispose();
  }

  void _change(String key, Object value) => setState(() {
    _draft = _draft.withValues({key: value});
  });

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await app.saveSettings(_draft);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'Settings saved', '設定を保存しました'))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorLabel(context, error))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 26),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              tr(context, 'Settings', '設定'),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ),
          FilledButton(
            onPressed: _saving || _draft.encoded == _saved ? null : _save,
            child: Text(tr(context, 'Save', '保存')),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Section(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'System prompt', 'システムプロンプト'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _prompt,
              onChanged: (value) => _change('systemPrompt', value),
              minLines: 3,
              maxLines: 6,
              maxLength: 6000,
              decoration: InputDecoration(
                hintText: tr(
                  context,
                  'Enter instructions for Qwen4',
                  'Qwen4への指示を入力',
                ),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _draft.thinking,
              onChanged: (value) => _change('thinking', value),
              title: Text(tr(context, 'Thinking', 'Thinking（推論）')),
            ),
          ],
        ),
      ),
      Section(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'Image size', '画像サイズ'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                context,
                '256 px for speed. 512 or 768 px for detail.',
                '速度なら256 px、細部なら512・768 px',
              ),
              style: const TextStyle(color: Palette.muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 5,
              children: [
                for (final size in QwenModel.imageSizes)
                  ChoiceChip(
                    label: Text('$size px'),
                    selected: _draft.imageDimension == size,
                    showCheckmark: false,
                    onSelected: (_) => _change('imageDimension', size),
                  ),
              ],
            ),
          ],
        ),
      ),
      Section(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(context, 'Context length (tokens)', 'コンテキスト長（トークン）'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 5,
              children: [
                for (final size in QwenModel.contextSizes)
                  ChoiceChip(
                    label: Text(
                      size == QwenModel.q8ContextSize
                          ? tr(
                              context,
                              '128K (8-bit KV, experimental)',
                              '128K（8bit KV・実験）',
                            )
                          : size >= 4096
                          ? '${size ~/ 1024}K'
                          : '$size',
                    ),
                    selected: _draft.context == size,
                    showCheckmark: false,
                    onSelected: (_) => _change('context', size),
                  ),
              ],
            ),
            if (_draft.context >= 16384) ...[
              const SizedBox(height: 6),
              Text(
                tr(
                  context,
                  'Long contexts need more memory. Long prompts take longer.',
                  'メモリ消費が増え、長文の処理に時間がかかります。',
                ),
                style: const TextStyle(color: Palette.muted, fontSize: 13),
              ),
            ],
            const SizedBox(height: 10),
            _Knob(
              label: tr(context, 'Max output tokens', '最大出力トークン'),
              value: _draft.maxTokens.toDouble(),
              min: 16,
              max: _draft.replyLimit.toDouble(),
              divisions: (_draft.replyLimit - 16) ~/ 16,
              display: '${_draft.maxTokens}',
              onChange: (value) => _change('maxTokens', value.round()),
            ),
          ],
        ),
      ),
      Section(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            tr(context, 'Sampling', 'サンプリング'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          children: [
            _knob('Temperature', 'temperature', _draft.temperature, 0, 2, 40),
            _knob('Top-p', 'topP', _draft.topP, 0.05, 1, 19),
            _knob(
              'Top-k',
              'topK',
              _draft.topK.toDouble(),
              1,
              100,
              99,
              digits: 0,
            ),
            _knob('Min-p', 'minP', _draft.minP, 0, 0.5, 50),
            if (_draft.needsNoZhLeakMinP(app.activeModel))
              Text(
                tr(
                  context,
                  'JA-NoZhLeak applies Min-p 0.01.',
                  'JA-NoZhLeakではMin-p 0.01を適用。',
                ),
                style: const TextStyle(color: Palette.muted, fontSize: 12),
              ),
            _knob(
              tr(context, 'Repetition penalty', '繰り返しペナルティ'),
              'repeatPenalty',
              _draft.repeatPenalty,
              1,
              2,
              20,
            ),
            _knob(
              tr(context, 'Repetition window', '繰り返しの対象トークン'),
              'repeatWindow',
              _draft.repeatWindow.toDouble(),
              0,
              512,
              32,
              digits: 0,
            ),
          ],
        ),
      ),
      const SizedBox(height: 7),
      Wrap(
        children: [
          TextButton(
            onPressed: () => setState(() {
              _draft = const QwenSettings();
              _prompt.text = _draft.systemPrompt;
            }),
            child: Text(tr(context, 'Restore defaults', '標準値に戻す')),
          ),
          TextButton(
            onPressed: () => showLicensePage(
              context: context,
              applicationName: 'Pocket Qwen4',
              applicationVersion: '0.1.0',
              applicationIcon: const PocketMark(),
              applicationLegalese: tr(
                context,
                'An unofficial Qwen4 sample for iPhone.',
                'iPhone向けの非公式Qwen4サンプルです。',
              ),
            ),
            child: Text(tr(context, 'Open-source licenses', 'オープンソースライセンス')),
          ),
        ],
      ),
    ],
  );

  Widget _knob(
    String label,
    String key,
    double value,
    double min,
    double max,
    int divisions, {
    int digits = 2,
  }) => _Knob(
    label: label,
    value: value,
    min: min,
    max: max,
    divisions: divisions,
    display: value.toStringAsFixed(digits),
    onChange: (value) => _change(key, digits == 0 ? value.round() : value),
  );
}

class _Knob extends StatelessWidget {
  const _Knob({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.display,
    required this.onChange,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String display;
  final ValueChanged<double> onChange;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Text(
              display,
              style: const TextStyle(
                color: Palette.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      Semantics(
        label: label,
        child: Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: display,
          onChanged: onChange,
        ),
      ),
    ],
  );
}
