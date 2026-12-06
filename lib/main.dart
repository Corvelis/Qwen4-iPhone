import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_controller.dart';
import 'ui/chat_screen.dart';
import 'ui/models_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/style.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final file in const {
      'Pocket Qwen4': 'app.txt',
      'llama.cpp / ggml / llama.cpp-omni': 'llama.cpp.txt',
      'JSON for Modern C++': 'json.txt',
      'xxHash': 'xxhash.txt',
      'SHA-256 (Igor Pavlov)': 'sha256.txt',
      'rotate-bits': 'rotate-bits.txt',
      'stb_image': 'stb.txt',
      'miniaudio': 'miniaudio.txt',
      'sheredom/subprocess.h': 'subprocess.txt',
    }.entries) {
      final license = await rootBundle.loadString(
        'assets/licenses/${file.value}',
      );
      yield LicenseEntryWithLineBreaks([file.key], license);
    }
  });
  runApp(const PocketQwen4());
}

class PocketQwen4 extends StatelessWidget {
  const PocketQwen4({super.key, this.controller});

  final AppController? controller;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pocket Qwen4',
    debugShowCheckedModeBanner: false,
    theme: pocketTheme(),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('en'), Locale('ja')],
    home: _Home(controller: controller),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.controller});

  final AppController? controller;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  late final AppController _app;
  late final List<Widget> _screens;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _app = widget.controller ?? AppController();
    _screens = [
      ChatScreen(app: _app, openModels: () => _open(1)),
      ModelsScreen(app: _app),
      SettingsScreen(app: _app),
    ];
    unawaited(_app.start());
  }

  @override
  void dispose() {
    if (widget.controller == null) _app.dispose();
    super.dispose();
  }

  void _open(int index) {
    FocusScope.of(context).unfocus();
    if (index != _tab) setState(() => _tab = index);
  }

  Future<void> _newChat() async {
    final reset = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr(dialog, 'Start a new chat?', '新しい会話を始めますか？')),
        content: Text(
          tr(
            dialog,
            'The current conversation will be cleared.',
            'いまの会話を消去します。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(tr(dialog, 'Cancel', 'キャンセル')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(tr(dialog, 'New chat', '新しい会話')),
          ),
        ],
      ),
    );
    if (mounted && reset == true) _app.clearConversation();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        toolbarHeight: 60,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Palette.background,
        titleSpacing: 20,
        title: const Row(
          children: [
            PocketMark(),
            SizedBox(width: 10),
            Flexible(
              child: Text(
                'Pocket Qwen4',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ],
        ),
        actions: [
          ListenableBuilder(
            listenable: _app,
            builder: (context, _) {
              if (_tab != 0 || _app.turns.isEmpty) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(right: 11),
                child: IconButton(
                  onPressed: _app.generating ? null : _newChat,
                  tooltip: tr(context, 'New chat', '新しい会話'),
                  icon: const Icon(Icons.edit_square, size: 22),
                  color: Palette.accent,
                ),
              );
            },
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: Palette.border),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: IndexedStack(index: _tab, children: _screens),
        ),
      ),
      bottomNavigationBar: keyboardOpen
          ? null
          : DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Palette.border)),
              ),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _open,
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.chat_bubble_outline_rounded),
                    selectedIcon: const Icon(Icons.chat_bubble_rounded),
                    label: tr(context, 'Chat', '会話'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.inventory_2_outlined),
                    selectedIcon: const Icon(Icons.inventory_2_rounded),
                    label: tr(context, 'Models', 'モデル'),
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.tune_outlined),
                    selectedIcon: const Icon(Icons.tune_rounded),
                    label: tr(context, 'Settings', '設定'),
                  ),
                ],
              ),
            ),
    );
  }
}
