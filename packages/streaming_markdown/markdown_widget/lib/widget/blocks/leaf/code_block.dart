import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_highlight/themes/a11y-dark.dart';
import 'package:flutter_highlight/themes/a11y-light.dart';
import 'package:highlight/highlight.dart' as hi;
import 'package:markdown_widget/markdown_widget.dart';
import 'package:markdown/markdown.dart' as m;

///Tag: [MarkdownTag.pre]
///
///An indented code block is composed of one or more indented chunks separated by blank lines
///A code fence is a sequence of at least three consecutive backtick characters (`) or tildes (~)
class CodeBlockNode extends ElementNode {
  CodeBlockNode(this.element, this.preConfig, this.visitor);

  String get content => element.textContent;
  final PreConfig preConfig;
  final m.Element element;
  final WidgetVisitor visitor;

  @override
  InlineSpan build() {
    String? language = preConfig.language;
    try {
      final languageValue =
          (element.children?.first as m.Element).attributes['class']!;
      language = languageValue.substring('language-'.length);
    } catch (e) {
      language = null;
      debugPrint('get language error:$e');
    }
    final codeBuilder = preConfig.builder;
    if (codeBuilder != null) {
      return WidgetSpan(child: codeBuilder.call(content, language ?? ''));
    }
    final splitSpans = _splitSpansByLines(
      highLightSpans(
        content,
        language: language ?? preConfig.language,
        theme: preConfig.theme,
        textStyle: style,
        styleNotMatched: preConfig.styleNotMatched,
      ),
    );
    if (splitSpans.last.isEmpty) splitSpans.removeLast();
    final widget = Container(
      decoration: preConfig.decoration,
      margin: preConfig.margin,
      padding: preConfig.padding,
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: List.generate(splitSpans.length, (index) {
            return ProxyRichText(
              TextSpan(children: splitSpans[index]),
              richTextBuilder: visitor.richTextBuilder,
            );
          }),
        ),
      ),
    );
    return WidgetSpan(
        child:
            preConfig.wrapper?.call(widget, content, language ?? '') ?? widget);
  }

  @override
  TextStyle get style => preConfig.textStyle.merge(parentStyle);
}

/// Splits already-highlighted spans into display lines without re-parsing each
/// line, so lexer state such as multiline comments is preserved.
List<List<InlineSpan>> _splitSpansByLines(List<InlineSpan> spans) {
  final lines = <List<InlineSpan>>[[]];

  void append(InlineSpan span, TextStyle? inheritedStyle) {
    if (span is! TextSpan) return;
    final style = inheritedStyle?.merge(span.style) ?? span.style;

    if (span.text != null) {
      final textLines = span.text!.split('\n');
      for (var index = 0; index < textLines.length; index++) {
        final text = textLines[index];
        if (text.isNotEmpty) {
          lines.last.add(TextSpan(text: text, style: style));
        }
        if (index < textLines.length - 1) lines.add([]);
      }
    }

    for (final child in span.children ?? const <InlineSpan>[]) {
      append(child, style);
    }
  }

  for (final span in spans) {
    append(span, null);
  }
  return lines;
}

///transform code to highlight code
List<InlineSpan> highLightSpans(
  String input, {
  String? language,
  bool autoDetectionLanguage = false,
  Map<String, TextStyle> theme = const {},
  TextStyle? textStyle,
  TextStyle? styleNotMatched,
  int tabSize = 8,
}) {
  return convertHiNodes(
      hi.highlight
          .parse(input,
              language: autoDetectionLanguage ? null : language,
              autoDetection: autoDetectionLanguage)
          .nodes!,
      theme,
      textStyle,
      styleNotMatched);
}

List<TextSpan> convertHiNodes(
  List<hi.Node> nodes,
  Map<String, TextStyle> theme,
  TextStyle? style,
  TextStyle? styleNotMatched,
) {
  List<TextSpan> spans = [];
  var currentSpans = spans;
  List<List<TextSpan>> stack = [];

  void traverse(hi.Node node, TextStyle? parentStyle) {
    final tokenStyle = theme[node.className ?? ''];
    final nodeStyle = parentStyle?.merge(tokenStyle) ?? tokenStyle;
    final finallyStyle = (nodeStyle ?? styleNotMatched)?.merge(style);
    if (node.value != null) {
      currentSpans.add(node.className == null
          ? TextSpan(text: node.value, style: finallyStyle)
          : TextSpan(text: node.value, style: finallyStyle));
    } else if (node.children != null) {
      List<TextSpan> tmp = [];
      currentSpans.add(TextSpan(children: tmp, style: finallyStyle));
      stack.add(currentSpans);
      currentSpans = tmp;

      for (var n in node.children!) {
        traverse(n, nodeStyle);
        if (n == node.children!.last) {
          currentSpans = stack.isEmpty ? spans : stack.removeLast();
        }
      }
    }
  }

  for (var node in nodes) {
    traverse(node, null);
  }
  return spans;
}

///config class for pre
class PreConfig implements LeafConfig {
  final EdgeInsetsGeometry padding;
  final Decoration decoration;
  final EdgeInsetsGeometry margin;
  final TextStyle textStyle;

  /// the [styleNotMatched] is used to set a default TextStyle for code that does not match any theme.
  final TextStyle? styleNotMatched;
  final CodeWrapper? wrapper;
  final CodeBuilder? builder;

  ///see package:flutter_highlight/themes/
  final Map<String, TextStyle> theme;
  final String language;

  /// Stable identity for generated streaming builders whose closures capture
  /// changing stream input.
  final Object? incrementalConfigKey;

  const PreConfig({
    this.padding = const EdgeInsets.all(16.0),
    this.decoration = const BoxDecoration(
      color: Color(0xffeff1f3),
      borderRadius: BorderRadius.all(Radius.circular(8.0)),
    ),
    this.margin = const EdgeInsets.symmetric(vertical: 8.0),
    this.textStyle = const TextStyle(fontSize: 16),
    this.styleNotMatched,
    this.theme = a11yLightTheme,
    this.language = 'dart',
    this.wrapper,
    this.builder,
    this.incrementalConfigKey,
  }) : assert(builder == null || wrapper == null);

  static PreConfig get darkConfig => const PreConfig(
        decoration: BoxDecoration(
          color: Color(0xff555555),
          borderRadius: BorderRadius.all(Radius.circular(8)),
        ),
        theme: a11yDarkTheme,
      );

  ///copy by other params
  PreConfig copy({
    EdgeInsetsGeometry? padding,
    Decoration? decoration,
    EdgeInsetsGeometry? margin,
    TextStyle? textStyle,
    TextStyle? styleNotMatched,
    CodeWrapper? wrapper,
    CodeBuilder? builder,
    Map<String, TextStyle>? theme,
    String? language,
    Object? incrementalConfigKey,
  }) {
    // Supplying one rendering callback switches modes and clears the other.
    final copiedBuilder = builder ?? (wrapper == null ? this.builder : null);
    final copiedWrapper = wrapper ?? (builder == null ? this.wrapper : null);
    return PreConfig(
      padding: padding ?? this.padding,
      decoration: decoration ?? this.decoration,
      margin: margin ?? this.margin,
      textStyle: textStyle ?? this.textStyle,
      styleNotMatched: styleNotMatched ?? this.styleNotMatched,
      wrapper: copiedWrapper,
      builder: copiedBuilder,
      theme: theme ?? this.theme,
      language: language ?? this.language,
      incrementalConfigKey: builder != null
          ? incrementalConfigKey
          : incrementalConfigKey ?? this.incrementalConfigKey,
    );
  }

  @nonVirtual
  @override
  String get tag => MarkdownTag.pre.name;
}

typedef CodeWrapper = Widget Function(
  Widget child,
  String code,
  String language,
);

typedef CodeBuilder = Widget Function(String code, String language);
