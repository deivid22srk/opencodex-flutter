/// CodeBlock: syntax-highlighted, copyable, line-numbered code.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:highlight/highlight.dart';

import '../../design_system/oc_dimens.dart';
import '../../design_system/oc_palette.dart';
import '../../design_system/oc_typography.dart';
import '../../design_system/theme.dart';

class OcCodeTheme {
  OcCodeTheme._();
  static Map<String, TextStyle> theme(OcColors c) => <String, TextStyle>{
    'root': OcType.mono(brightness: c.brightness, color: c.textPrimary),
    'keyword': TextStyle(color: c.accent, fontWeight: FontWeight.w600),
    'built_in': TextStyle(color: c.info),
    'type': TextStyle(color: c.info, fontStyle: FontStyle.italic),
    'literal': TextStyle(color: c.success),
    'string': TextStyle(color: c.success),
    'number': TextStyle(color: c.warning),
    'comment': TextStyle(color: c.textTertiary, fontStyle: FontStyle.italic),
    'title': TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
    'class': TextStyle(color: c.info),
    'function': TextStyle(color: c.textPrimary, fontWeight: FontWeight.w600),
    'variable': TextStyle(color: c.textSecondary),
    'attr': TextStyle(color: c.accentHover),
    'meta': TextStyle(color: c.textTertiary),
    'tag': TextStyle(color: c.accent),
    'name': TextStyle(color: c.accent),
    'params': TextStyle(color: c.textSecondary),
    'operator': TextStyle(color: c.textSecondary),
    'punctuation': TextStyle(color: c.textSecondary),
    'symbol': TextStyle(color: c.warning),
    'subst': TextStyle(color: c.textPrimary),
  };
}

class CodeBlock extends StatelessWidget {
  const CodeBlock({
    super.key,
    required this.code,
    this.language = 'plaintext',
    this.lineNumbers = true,
    this.maxHeight,
    this.brightness,
    this.colors,
  });

  final String code;
  final String language;
  final bool lineNumbers;
  final double? maxHeight;
  final Brightness? brightness;
  final OcColors? colors;

  @override
  Widget build(BuildContext context) {
    final OcColors c = colors ?? context.oc;
    final Brightness b = brightness ?? c.brightness;
    final Map<String, TextStyle> theme = OcCodeTheme.theme(c);
    final TextStyle base = OcType.mono(
      brightness: b,
      size: 12.5,
      color: c.textPrimary,
    );

    Widget body;
    try {
      final Result result = highlight.parse(code, language: language);
      body = _HighlightedText(
        code: code,
        result: result,
        theme: theme,
        base: base,
        lineNumbers: lineNumbers,
      );
    } catch (_) {
      body = _PlainText(code: code, base: base, lineNumbers: lineNumbers);
    }

    return Container(
      decoration: BoxDecoration(
        color: c.codeBackground,
        borderRadius: BorderRadius.circular(OcRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: OcSpace.md,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
              color: c.surface.withValues(alpha: 0.5),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  language,
                  style: OcType.monoChip(
                    brightness: b,
                    size: 11,
                    color: c.textTertiary,
                  ),
                ),
                const Spacer(),
                _CopyButton(text: code, colors: c),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight ?? 420),
            child: SingleChildScrollView(
              scrollDirection: Axis.vertical,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(OcSpace.md),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({required this.text, required this.colors});
  final String text;
  final OcColors colors;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.copy_rounded, size: 16),
      color: colors.textTertiary,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      tooltip: 'Copiar',
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Copiado'),
              duration: const Duration(seconds: 1),
            ),
          );
        }
      },
    );
  }
}

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.code,
    required this.result,
    required this.theme,
    required this.base,
    required this.lineNumbers,
  });

  final String code;
  final Result result;
  final Map<String, TextStyle> theme;
  final TextStyle base;
  final bool lineNumbers;

  @override
  Widget build(BuildContext context) {
    final List<TextSpan> spans = <TextSpan>[];
    for (final Node node in result.nodes ?? const <Node>[]) {
      spans.add(_nodeSpan(node, theme));
    }
    final TextSpan rich = TextSpan(style: base, children: spans);
    final List<String> lines = code.split('\n');
    return _WithNumbers(
      lineCount: lines.length,
      lineNumbers: lineNumbers,
      base: base,
      child: RichText(text: rich, textWidthBasis: TextWidthBasis.longestLine),
    );
  }

  TextSpan _nodeSpan(Node node, Map<String, TextStyle> theme) {
    final TextStyle? style = (node.className != null)
        ? theme[node.className]
        : null;
    if (node.children == null || node.children!.isEmpty) {
      return TextSpan(text: node.value, style: style);
    }
    return TextSpan(
      style: style,
      children: node.children!.map((Node n) => _nodeSpan(n, theme)).toList(),
    );
  }
}

class _PlainText extends StatelessWidget {
  const _PlainText({
    required this.code,
    required this.base,
    required this.lineNumbers,
  });
  final String code;
  final TextStyle base;
  final bool lineNumbers;

  @override
  Widget build(BuildContext context) {
    final List<String> lines = code.split('\n');
    return _WithNumbers(
      lineCount: lines.length,
      lineNumbers: lineNumbers,
      base: base,
      child: RichText(
        text: TextSpan(style: base, text: code),
        textWidthBasis: TextWidthBasis.longestLine,
      ),
    );
  }
}

class _WithNumbers extends StatelessWidget {
  const _WithNumbers({
    required this.lineCount,
    required this.lineNumbers,
    required this.base,
    required this.child,
  });

  final int lineCount;
  final bool lineNumbers;
  final TextStyle base;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!lineNumbers) return child;
    final OcColors c = context.oc;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 34,
          child: RichText(
            text: TextSpan(
              style: base.copyWith(
                color: c.textTertiary.withValues(alpha: 0.6),
                height: base.height,
              ),
              children: List<TextSpan>.generate(
                lineCount,
                (int i) => TextSpan(text: '${i + 1}\n'),
              ),
            ),
            textWidthBasis: TextWidthBasis.longestLine,
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
