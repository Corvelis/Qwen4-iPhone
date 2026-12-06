import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;

import 'style.dart';

class AnswerMarkdown extends StatelessWidget {
  const AnswerMarkdown(this.answer, {super.key, this.truncated = false});

  final String answer;
  final bool truncated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return SelectionArea(
      child: MarkdownBody(
        data: truncated ? _finishTrailingBold(answer) : answer,
        extensionSet: md.ExtensionSet.gitHubFlavored,
        inlineSyntaxes: _inlineSyntaxes,
        softLineBreak: true,
        // Display descriptions for generated images without resolving their URLs.
        imageBuilder: (_, _, alt) => Text(
          alt ?? '',
          style: text.bodyMedium?.copyWith(color: Palette.muted),
        ),
        styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
          p: text.bodyLarge,
          h1: text.titleLarge,
          h2: text.titleLarge?.copyWith(fontSize: 19),
          h3: text.titleMedium,
          strong: const TextStyle(fontWeight: FontWeight.w700),
          blockSpacing: 12,
          listIndent: 22,
          code: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            backgroundColor: Palette.raised,
          ),
          codeblockPadding: const EdgeInsets.all(12),
          codeblockDecoration: const BoxDecoration(
            color: Palette.raised,
            borderRadius: BorderRadius.all(Radius.circular(8)),
          ),
          tableColumnWidth: const IntrinsicColumnWidth(),
          tableHead: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
          tableBody: text.bodyMedium,
          tableHeadAlign: TextAlign.start,
          tableCellsPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          tableHeadCellsDecoration: const BoxDecoration(
            color: Palette.accentBackground,
          ),
          tableBorder: TableBorder.all(color: Palette.border),
        ),
      ),
    );
  }
}

final _inlineSyntaxes = [_JapaneseBold()];
final _openBold = RegExp(r'(?<![\\*])\*\*[^\s*`\\\[\]|][^*`\\\[\]|\r\n]*$');

String _finishTrailingBold(String answer) {
  final content = answer.trimRight();
  final candidate = _openBold.firstMatch(content)?[0];
  if (candidate == null) return answer;

  // The last asterisks may already close a span, or be literal code.
  final document = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    inlineSyntaxes: _inlineSyntaxes,
    encodeHtml: false,
  );
  var tail = document.parse(content).lastOrNull;
  while (tail is md.Element && tail.tag != 'code' && tail.tag != 'pre') {
    tail = tail.children?.lastOrNull;
  }
  if (tail is md.Text && tail.text.endsWith(candidate)) return '$content**';
  return answer;
}

// Japanese replies often put punctuation or spaces just inside bold markers.
// Match simple pairs so the regular parser still handles code and nested markup.
class _JapaneseBold extends md.InlineSyntax {
  _JapaneseBold()
    : super(
        r'(?<!\*)\*\*([^*`\\\[\]\r\n]*[\u3040-\u30ff\u3400-\u9fff]'
        r'[^*`\\\[\]\r\n]*)\*\*(?!\*)',
        startCharacter: 0x2a,
      );

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final content = parser.document.parseInline(match[1]!.trim());
    parser.addNode(md.Element('strong', content));
    return true;
  }
}
