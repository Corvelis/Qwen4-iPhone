import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/model_store.dart';

abstract final class Palette {
  static const background = Color(0xFFF6F4EF);
  static const surface = Color(0xFFFEFDF9);
  static const raised = Color(0xFFEAE8E1);
  static const border = Color(0xFFD9D7CF);
  static const accent = Color(0xFF294C68);
  static const accentBackground = Color(0xFFE6EDF1);
  static const text = Color(0xFF242A2D);
  static const muted = Color(0xFF596264);
  static const warning = Color(0xFF92382B);
}

ThemeData pocketTheme() {
  const colors = ColorScheme.light(
    primary: Palette.accent,
    onPrimary: Palette.surface,
    surface: Palette.surface,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.muted,
    outline: Palette.border,
    error: Palette.warning,
  );
  return ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: Palette.background,
    splashFactory: InkRipple.splashFactory,
    fontFamilyFallback: const ['Hiragino Sans', 'sans-serif'],
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w700,
        height: 1.14,
        letterSpacing: -0.8,
      ),
      titleLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.27,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.55),
      bodyMedium: TextStyle(fontSize: 14, height: 1.48),
      labelLarge: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      labelMedium: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
    ),
    dividerTheme: const DividerThemeData(
      color: Palette.border,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: const TextStyle(color: Palette.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Palette.border),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Palette.surface,
      selectedColor: Palette.accentBackground,
      side: const BorderSide(color: Palette.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.accent,
        minimumSize: const Size(48, 44),
        side: const BorderSide(color: Palette.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 57,
      backgroundColor: Palette.surface,
      indicatorColor: Colors.transparent,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 23,
          color: states.contains(WidgetState.selected)
              ? Palette.accent
              : Palette.muted,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.selected)
              ? Palette.accent
              : Palette.muted,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w400,
          fontSize: 11,
          height: 1.1,
        ),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.surface,
      showDragHandle: true,
    ),
  );
}

String tr(BuildContext context, String english, String japanese) =>
    Localizations.localeOf(context).languageCode == 'ja' ? japanese : english;

String gigabytes(int bytes) => '${(bytes / 1e9).toStringAsFixed(2)} GB';

String errorLabel(BuildContext context, Object error) {
  if (error is StorageTooSmall) {
    return tr(
      context,
      'Needs ${gigabytes(error.requiredBytes)} free. ${gigabytes(error.availableBytes)} is available.',
      '空き容量が足りません。必要 ${gigabytes(error.requiredBytes)}、空き ${gigabytes(error.availableBytes)}。',
    );
  }
  if (error is PlatformException) {
    return switch (error.code) {
      'memory' => tr(
        context,
        'Qwen4 needs more available memory. Close other apps or lower the context size.',
        '利用できるメモリが足りません。ほかのアプリを閉じるか、コンテキスト長を下げてください。',
      ),
      'context_full' => tr(
        context,
        'This input exceeds the context. Shorten the message or use a smaller photo.',
        'コンテキストの上限を超えました。入力を短くするか、画像サイズを下げてください。',
      ),
      'unsupported_device' => tr(
        context,
        'Run this model on a supported physical iPhone.',
        '対応するiPhone実機で実行してください。',
      ),
      'image' => tr(
        context,
        'The photo could not be processed. Try another image.',
        '写真を処理できませんでした。別の写真でお試しください。',
      ),
      'gguf_model' => tr(
        context,
        'Choose a compatible Qwen4 GGUF.',
        '対応するQwen4のGGUFを選んでください。',
      ),
      'gguf_splits' => tr(
        context,
        'Select every GGUF shard of one model together.',
        '同じモデルの分割GGUFをすべてまとめて選んでください。',
      ),
      'gguf_projector' => tr(
        context,
        'Choose the vision GGUF (mmproj) that matches your text model.',
        'テキストモデルに対応する画像用GGUF（mmproj）を選んでください。',
      ),
      'gguf_access' => tr(
        context,
        'Could not read the selected file. Choose it again in Models.',
        '選択したファイルを読めませんでした。「モデル」で選び直してください。',
      ),
      'gguf_picker' => tr(context, 'Could not open Files.', '「ファイル」を開けませんでした。'),
      _ => error.message ?? error.code,
    };
  }
  if (error is HttpException) return error.message;
  if (error is SocketException || error is HandshakeException) {
    return tr(
      context,
      'Connection interrupted. Your download can be resumed.',
      '通信が中断されました。次回は続きから取得できます。',
    );
  }
  return error.toString();
}

class Section extends StatelessWidget {
  const Section({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: 16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Palette.border)),
    ),
    child: child,
  );
}

class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.warning = false});
  final String message;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final color = warning ? Palette.warning : Palette.accent;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warning ? Icons.info_outline_rounded : Icons.check_circle_outline,
            size: 19,
            color: color,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class PocketMark extends StatelessWidget {
  const PocketMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * 0.23),
      color: Palette.accent,
    ),
    child: ExcludeSemantics(
      child: Text(
        'Q4',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: size * 0.47,
          color: Palette.surface,
          fontWeight: FontWeight.w700,
          letterSpacing: -size * 0.025,
          height: 1,
        ),
      ),
    ),
  );
}
