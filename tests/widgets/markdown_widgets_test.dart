// Merged from:
//   - markdown_extensions_test.dart
//   - markdown_table_scroll_test.dart

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';
import 'package:stroom/widgets/html_code_block_widget.dart';
import 'package:stroom/widgets/markdown_extensions.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'package:markdown/markdown.dart' as m;
import 'package:markdown_widget/markdown_widget.dart';
import 'package:markdown_widget/widget/link_recognizer_lifecycle.dart';

/// Helper: creates a [m.Document] with the [LatexSyntax] registered and
/// parses [text], returning the root nodes so tests can inspect the AST.
List<m.Node> _parseWithLatex(String text) {
  final doc = m.Document(
    inlineSyntaxes: [LatexSyntax()],
  );
  return doc.parseLines(text.split('\n'));
}

/// Helper: creates a [m.Document] with the same settings as
/// `markdown_widget`'s [MarkdownGenerator] (gitHubFlavored + encodeHtml:
/// false) plus the app's custom [LatexSyntax], [BrSyntax] and [USyntax],
/// and parses [text] so tests can inspect the AST of tables (which need
/// the gitHubFlavored [m.TableSyntax]).
List<m.Node> _parseLikeMarkdownGenerator(String text) {
  final doc = m.Document(
    extensionSet: m.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
    inlineSyntaxes: [LatexSyntax(), BrSyntax(), USyntax()],
    blockSyntaxes: [DisplayMathBlockSyntax()],
  );
  return doc.parse(text);
}

Widget _unwrapLinkRecognizerLifecycle(Widget widget) =>
    widget is LinkRecognizerLifecycle
        ? _unwrapLinkRecognizerLifecycle(widget.child)
        : widget;

List<Widget> _widgetsFromInlineSpans(List<Widget> widgets) {
  final found = <Widget>[];

  void visit(InlineSpan span) {
    if (span is WidgetSpan) found.add(span.child);
    if (span is TextSpan) {
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child);
      }
    }
  }

  for (final widget in widgets) {
    if (widget is Padding) {
      final child = _unwrapLinkRecognizerLifecycle(widget.child!);
      if (child is! Text) continue;
      final textSpan = child.textSpan;
      if (textSpan != null) visit(textSpan);
    }
  }
  return found;
}

/// Recursively searches the AST for an [m.Element] whose tag matches [tag].
/// Returns the first match or null.
m.Element? _findElement(List<m.Node> nodes, String tag) {
  for (final node in nodes) {
    if (node is m.Element && node.tag == tag) {
      return node;
    }
    if (node is m.Element) {
      final found = _findElement(node.children ?? [], tag);
      if (found != null) return found;
    }
  }
  return null;
}

/// Recursively searches an [InlineSpan] tree for the leaf [TextSpan]
/// whose plain text equals [text]. Returns null when not found.
///
/// Used to assert that the underline is scoped to exactly the `<u>...`
/// content and does not bleed onto the surrounding text.
TextSpan? _leafSpanWithText(InlineSpan span, String text) {
  if (span is TextSpan) {
    if (span.text == text) return span;
    for (final child in span.children ?? const <InlineSpan>[]) {
      final found = _leafSpanWithText(child, text);
      if (found != null) return found;
    }
  }
  return null;
}

List<String> _renderedCodeLines(String markdown) {
  final codeBlock = _widgetsFromInlineSpans(
    MarkdownGenerator().buildWidgets(markdown),
  ).single as Container;
  final scrollView = codeBlock.child as SingleChildScrollView;
  final lines = (scrollView.child as Column).children;
  return lines
      .cast<ProxyRichText>()
      .map((line) => line.textSpan.toPlainText())
      .toList();
}

/// Collects every [m.Text] leaf's plain text in [nodes], in document order.
List<String> _collectPlainText(List<m.Node> nodes) {
  final texts = <String>[];
  void walk(List<m.Node> list) {
    for (final n in list) {
      if (n is m.Text) texts.add(n.text);
      if (n is m.Element) walk(n.children ?? []);
    }
  }

  walk(nodes);
  return texts;
}

class _VersionedPConfig extends PConfig {
  final String rendererVersion;

  const _VersionedPConfig({
    required this.rendererVersion,
    super.textStyle,
  });
}

void main() {
  testWidgets('incremental Markdown rebuilds with changed config snapshot',
      (WidgetTester tester) async {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    addTearDown(() {
      VisibilityDetectorController.instance.updateInterval =
          const Duration(milliseconds: 500);
    });
    var fullText = 'First paragraph\n\nSecond paragraph';
    MarkdownConfig configWithTextColor(Color color) =>
        buildMarkdownConfig(isDark: false).copy(configs: [
          PConfig(textStyle: TextStyle(color: color)),
        ]);

    final oldConfig = configWithTextColor(Colors.red);
    final newConfig = configWithTextColor(Colors.blue);
    var parsedNodes = 0;
    final markdownGenerator = MarkdownGenerator(
      onNodeAccepted: (node, index) => parsedNodes++,
    );

    Widget build(
      MarkdownConfig config, {
      String? append,
      int? sequence,
      MarkdownConfig Function(String activeText)? activeConfigBuilder,
      Object? activeConfigBuilderKey,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: MarkdownWidget(
              data: '',
              selectable: false,
              incremental: true,
              incrementalKey: 'same-session',
              incrementalAppend: append,
              incrementalSequence: sequence,
              fullTextOnInvalidation: () => fullText,
              config: config,
              activeConfigBuilder: activeConfigBuilder,
              activeConfigBuilderKey: activeConfigBuilderKey,
              markdownGenerator: markdownGenerator,
            ),
          ),
        );

    Finder paragraph(String text) => find.byWidgetPredicate(
          (widget) => widget is Text && widget.textSpan?.toPlainText() == text,
        );

    Color paragraphColor(String text) {
      final span = tester.widget<Text>(paragraph(text)).textSpan!;
      TextStyle? findStyle(InlineSpan current) {
        if (current is! TextSpan) return null;
        if (current.text == text && current.style != null) {
          return current.style;
        }
        for (final child in current.children ?? const <InlineSpan>[]) {
          final style = findStyle(child);
          if (style != null) return style;
        }
        return null;
      }

      return findStyle(span)!.color!;
    }

    await tester.pumpWidget(build(oldConfig));
    expect(paragraph('First paragraph'), findsOneWidget);
    expect(paragraphColor('First paragraph'), Colors.red);

    final parsedNodesBeforeEquivalentConfig = parsedNodes;
    await tester.pumpWidget(build(configWithTextColor(Colors.red)));
    expect(parsedNodes, parsedNodesBeforeEquivalentConfig);

    // The callback's full snapshot may contain streamed text whose append
    // widget update was coalesced. A config-only update must rebuild from it.
    fullText += '\n\nCoalesced paragraph';
    await tester.pumpWidget(build(newConfig));
    expect(paragraph('First paragraph'), findsOneWidget);
    expect(paragraphColor('First paragraph'), Colors.blue);
    expect(paragraph('Second paragraph'), findsOneWidget);
    expect(paragraphColor('Second paragraph'), Colors.blue);
    expect(paragraph('Coalesced paragraph'), findsOneWidget);
    expect(paragraphColor('Coalesced paragraph'), Colors.blue);

    fullText += ' later';
    await tester.pumpWidget(build(newConfig, append: ' later', sequence: 1));
    expect(paragraph('Coalesced paragraph later'), findsOneWidget);
    expect(paragraphColor('Coalesced paragraph later'), Colors.blue);

    Widget firstRenderer(String code, String language) =>
        Text('first:$code:$language');
    Widget secondRenderer(String code, String language) =>
        Text('second:$code:$language');
    MarkdownConfig configWithRenderer(
      Widget Function(String code, String language) renderer,
    ) =>
        buildMarkdownConfig(isDark: false).copy(configs: [
          const PConfig(textStyle: TextStyle(color: Colors.blue)),
          PreConfig(builder: renderer),
        ]);

    final parsedNodesBeforeRendererChange = parsedNodes;
    await tester.pumpWidget(build(configWithRenderer(firstRenderer)));
    expect(parsedNodes, greaterThan(parsedNodesBeforeRendererChange));
    final parsedNodesAfterFirstRenderer = parsedNodes;
    await tester.pumpWidget(build(configWithRenderer(secondRenderer)));
    expect(parsedNodes, greaterThan(parsedNodesAfterFirstRenderer));

    MarkdownConfig configWithCustomVersion(String version) => MarkdownConfig(
          configs: [
            _VersionedPConfig(
              rendererVersion: version,
              textStyle: const TextStyle(color: Colors.blue),
            ),
          ],
          incrementalConfigKey: version,
        );
    final parsedNodesBeforeCustomConfigChange = parsedNodes;
    await tester.pumpWidget(build(configWithCustomVersion('renderer-v1')));
    expect(parsedNodes, greaterThan(parsedNodesBeforeCustomConfigChange));
    final parsedNodesAfterCustomConfigV1 = parsedNodes;
    await tester.pumpWidget(build(configWithCustomVersion('renderer-v2')));
    expect(parsedNodes, greaterThan(parsedNodesAfterCustomConfigV1));

    var firstActiveBuilderCalls = 0;
    var secondActiveBuilderCalls = 0;
    MarkdownConfig firstActiveConfig(String activeText) {
      firstActiveBuilderCalls++;
      return MarkdownConfig(configs: [
        const PConfig(textStyle: TextStyle(color: Colors.red)),
      ]);
    }

    MarkdownConfig secondActiveConfig(String activeText) {
      secondActiveBuilderCalls++;
      return MarkdownConfig(configs: [
        const PConfig(textStyle: TextStyle(color: Colors.blue)),
      ]);
    }

    final sameConfigKey = MarkdownConfig(
      configs: [const PConfig()],
      incrementalConfigKey: 'same-config-version',
    );
    await tester.pumpWidget(build(
      sameConfigKey,
      activeConfigBuilder: firstActiveConfig,
    ));
    expect(firstActiveBuilderCalls, greaterThan(0));
    await tester.pumpWidget(build(
      sameConfigKey,
      activeConfigBuilder: secondActiveConfig,
    ));
    expect(secondActiveBuilderCalls, greaterThan(0));
    expect(paragraphColor('Coalesced paragraph later'), Colors.blue);
  });

  group('Markdown link recognizer lifecycle', () {
    testWidgets('releases links replaced or disposed during a pointer press',
        (WidgetTester tester) async {
      VisibilityDetectorController.instance.updateInterval = Duration.zero;
      addTearDown(() {
        VisibilityDetectorController.instance.updateInterval =
            const Duration(milliseconds: 500);
      });
      final tappedUrls = <String>[];
      final config = MarkdownConfig(configs: [
        LinkConfig(onTap: tappedUrls.add),
      ]);

      Widget markdown(String data) => MaterialApp(
            home: Scaffold(
              body: MarkdownWidget(
                key: const ValueKey('markdown'),
                data: data,
                selectable: false,
                shrinkWrap: true,
                config: config,
              ),
            ),
          );

      await tester.pumpWidget(markdown('[old](https://old.example)'));
      Finder link(String value) => find.textContaining(
            value,
            findRichText: true,
          );

      final oldLink = link('old');
      expect(oldLink, findsOneWidget);
      final oldLinkRect = tester.getRect(oldLink);
      final linkStart = Offset(oldLinkRect.left + 1, oldLinkRect.center.dy);
      final replacementGesture = await tester.startGesture(linkStart);
      await tester.pump();

      await tester.pumpWidget(markdown('[new](https://new.example)'));
      await replacementGesture.up();
      await tester.pump();

      expect(tappedUrls, isEmpty,
          reason: 'a replaced link must not retain its active pointer route');
      final newLinkRect = tester.getRect(link('new'));
      await tester.tapAt(Offset(newLinkRect.left + 1, newLinkRect.center.dy));
      expect(tappedUrls, ['https://new.example']);

      final disposalGesture = await tester.startGesture(
        Offset(newLinkRect.left + 1, newLinkRect.center.dy),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await disposalGesture.up();
      await tester.pump();

      expect(tappedUrls, ['https://new.example'],
          reason: 'a disposed link must not invoke its stale callback');
    });
  });

  group('Markdown image URL schemes', () {
    testWidgets('routes uppercase HTTP and HTTPS URLs to network images',
        (WidgetTester tester) async {
      for (final imageUrl in [
        'HTTP://example.com/image.png',
        'HTTPS://example.com/image.png',
      ]) {
        final widgets = MarkdownGenerator().buildWidgets('![]($imageUrl)');
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: Column(children: widgets)),
        ));

        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<NetworkImage>(), reason: imageUrl);
        expect((image.image as NetworkImage).url, imageUrl);
      }
    });

    testWidgets('keeps non-HTTP URIs on the asset path',
        (WidgetTester tester) async {
      const imageUrl = 'ftp://example.com/image.png';
      final widgets = MarkdownGenerator().buildWidgets('![]($imageUrl)');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Column(children: widgets)),
      ));

      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<AssetImage>());
      expect((image.image as AssetImage).assetName, imageUrl);
    });
  });

  group('Markdown image error rendering', () {
    testWidgets('calls ImgConfig.errorBuilder for network image failures',
        (WidgetTester tester) async {
      const imageUrl = 'https://example.invalid/missing.png';
      const alt = 'network image';
      Object? callbackError;
      String? callbackUrl;
      String? callbackAlt;
      final config = MarkdownConfig(configs: [
        ImgConfig(errorBuilder: (url, imageAlt, error) {
          callbackUrl = url;
          callbackAlt = imageAlt;
          callbackError = error;
          return const Text('custom image error');
        }),
      ]);
      final widgets = MarkdownGenerator().buildWidgets(
        '![$alt]($imageUrl)',
        config: config,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Column(children: widgets)),
      ));
      await tester.pumpAndSettle();

      expect(find.text('custom image error'), findsOneWidget);
      expect(callbackUrl, imageUrl);
      expect(callbackAlt, alt);
      expect(callbackError, isNotNull);
    });

    testWidgets('calls ImgConfig.errorBuilder for asset image failures',
        (WidgetTester tester) async {
      const imageUrl = 'missing-markdown-image.png';
      const alt = 'asset image';
      Object? callbackError;
      String? callbackUrl;
      String? callbackAlt;
      final config = MarkdownConfig(configs: [
        ImgConfig(errorBuilder: (url, imageAlt, error) {
          callbackUrl = url;
          callbackAlt = imageAlt;
          callbackError = error;
          return const Text('custom image error');
        }),
      ]);
      final widgets = MarkdownGenerator().buildWidgets(
        '![$alt]($imageUrl)',
        config: config,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Column(children: widgets)),
      ));
      await tester.pumpAndSettle();

      expect(find.text('custom image error'), findsOneWidget);
      expect(callbackUrl, imageUrl);
      expect(callbackAlt, alt);
      expect(callbackError, isNotNull);
    });

    testWidgets('uses the default broken-image widget without a callback',
        (WidgetTester tester) async {
      final widgets = MarkdownGenerator().buildWidgets(
        '![missing image](missing.png)',
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Column(children: widgets)),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.broken_image), findsOneWidget);
    });

    testWidgets('ignores malformed width and preserves a valid height',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = ImageNode(
        {'src': 'missing.png', 'width': 'wide', 'height': '24'},
        config,
        WidgetVisitor(config: config),
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Text.rich(node.build())),
      ));

      final image = tester.widget<Image>(find.byType(Image));
      expect(image.width, isNull);
      expect(image.height, 24);
    });

    testWidgets('ignores malformed height before selecting a custom builder',
        (WidgetTester tester) async {
      Map<String, String>? callbackAttributes;
      final config = MarkdownConfig(configs: [
        ImgConfig(builder: (url, attributes) {
          callbackAttributes = attributes;
          return const Text('custom image');
        }),
      ]);
      final node = ImageNode(
        {'src': 'image.png', 'width': '32', 'height': 'tall'},
        config,
        WidgetVisitor(config: config),
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Text.rich(node.build())),
      ));

      expect(find.text('custom image'), findsOneWidget);
      expect(callbackAttributes, containsPair('width', '32'));
      expect(callbackAttributes, containsPair('height', 'tall'));
    });

    testWidgets('keeps the default rendering when a direct error is null',
        (WidgetTester tester) async {
      var callbackCalled = false;
      final config = MarkdownConfig(configs: [
        ImgConfig(errorBuilder: (url, alt, error) {
          callbackCalled = true;
          return const Text('custom image error');
        }),
      ]);
      final node = ImageNode({}, config, WidgetVisitor(config: config));

      await tester.pumpWidget(MaterialApp(
        home: node.buildErrorImage('image.png', 'image alt', null),
      ));

      expect(callbackCalled, isFalse);
      expect(find.byIcon(Icons.broken_image), findsOneWidget);
    });
  });

  group('HTML block source ranges', () {
    test(
      'unterminated block ends at EOF while terminated block is consumed',
      () {
        final unterminated = m.Document().parseLineListWithRanges([
          m.Line('<!-- unterminated'),
        ]);
        expect(unterminated.blocks, hasLength(1));
        expect(unterminated.blocks.single.startLine, 0);
        expect(unterminated.blocks.single.endLine, 1);

        final terminated = m.Document().parseLineListWithRanges([
          m.Line('<!-- terminated -->'),
        ]);
        expect(terminated.blocks, hasLength(1));
        expect(terminated.blocks.single.endLine, 1);
      },
    );
  });

  group('GitHub Web color swatches', () {
    test('accepts single-digit RGBA alpha and preserves decimal alpha', () {
      final singleDigitAlpha = _findElement(
        m.Document(extensionSet: m.ExtensionSet.gitHubWeb)
            .parse('`rgba(0,0,0,1)`'),
        'code',
      );
      expect(singleDigitAlpha, isNotNull);
      expect(singleDigitAlpha!.attributes['class'], 'gfm-color_chip');
      expect(singleDigitAlpha.children?.first.textContent, 'rgba(0,0,0,1)');

      final decimalAlpha = _findElement(
        m.Document(extensionSet: m.ExtensionSet.gitHubWeb)
            .parse('`rgba(0,255,0,0.3)`'),
        'code',
      );
      expect(decimalAlpha, isNotNull);
      expect(decimalAlpha!.attributes['class'], 'gfm-color_chip');
      expect(decimalAlpha.children?.first.textContent, 'rgba(0,255,0,0.3)');
    });
  });

  group('GitHub footnote definitions', () {
    test('keeps backlinks outside a final list', () {
      for (final marker in ['-', '1.']) {
        final nodes = m.Document(extensionSet: m.ExtensionSet.gitHubFlavored)
            .parse('Reference[^note]\n\n[^note]:\n    $marker list item');

        final section = _findElement(nodes, 'section');
        expect(section, isNotNull);
        final footnote = (section!.children!.single as m.Element)
            .children!
            .single as m.Element;
        final children = footnote.children!;
        expect(children, hasLength(2));

        final list = children.first as m.Element;
        expect(list.tag, marker == '-' ? 'ul' : 'ol');
        expect(list.children, hasLength(1));
        expect((list.children!.single as m.Element).tag, 'li');

        final backlinkParagraph = children.last as m.Element;
        expect(backlinkParagraph.tag, 'p');
        final backlink = backlinkParagraph.children!.last as m.Element;
        expect(backlink.tag, 'a');
        expect(backlink.attributes['class'], 'footnote-backref');
        expect(backlink.attributes['href'], '#fnref-note');
      }
    });

    test('appends backlinks after a final self-closing child', () {
      final nodes = m.Document(extensionSet: m.ExtensionSet.gitHubFlavored)
          .parse('Reference[^note]\n\n[^note]: note text\n\n    ---');

      final footnote = _findElement(nodes, 'li');
      expect(footnote, isNotNull);
      final children = footnote!.children!;
      expect(children, hasLength(4));
      final horizontalRule = children[1] as m.Element;
      expect(horizontalRule.tag, 'hr');
      expect(horizontalRule.children, isNull);
      expect((children[2] as m.Text).text, ' ');
      final backlink = children.last as m.Element;
      expect(backlink.tag, 'a');
      expect(backlink.attributes['class'], 'footnote-backref');
      expect(backlink.attributes['href'], '#fnref-note');
    });

    test('two blank lines end a definition before an indented code block', () {
      final nodes =
          m.Document(extensionSet: m.ExtensionSet.gitHubFlavored).parse(
        'Reference[^note]\n\n'
        '[^note]: first paragraph\n\n'
        '    second paragraph\n\n\n'
        '    code block',
      );

      final footnote = _findElement(nodes, 'li');
      expect(footnote, isNotNull);
      expect(footnote!.textContent, contains('first paragraph'));
      expect(footnote.textContent, contains('second paragraph'));
      expect(footnote.textContent, isNot(contains('code block')));

      final codeBlock = _findElement(nodes, 'pre');
      expect(codeBlock, isNotNull);
      expect(codeBlock!.textContent, 'code block\n');
    });
  });

  group('Inline link titles', () {
    test('tab separates a title from an angle-bracketed destination', () {
      expect(
        m.markdownToHtml('[link](<https://example.com>\t"title")'),
        '<p><a href="https://example.com" title="title">link</a></p>\n',
      );
      expect(
        m.markdownToHtml('[link](<https://example.com> "title")'),
        '<p><a href="https://example.com" title="title">link</a></p>\n',
      );
    });

    test('tabs and vertical tabs separate a title from a bare destination', () {
      for (final separator in ['\t', '\v']) {
        expect(
          m.markdownToHtml('[link](https://example.com$separator"title")'),
          '<p><a href="https://example.com" title="title">link</a></p>\n',
        );
      }
    });
  });

  group('HTML attribute escaping', () {
    test('escapes attribute values before serialization', () {
      final element = m.Element('span', [])
        ..attributes['title'] = 'safe "quoted" & <tag>';

      expect(
        m.renderToHtml([element]),
        '<span title="safe &quot;quoted&quot; &amp; &lt;tag&gt;"></span>',
      );
    });

    test('escapes generated IDs before serialization', () {
      final element = m.Element('span', [])
        ..generatedId = 'safe "quoted" & <tag>';

      expect(
        m.renderToHtml([element]),
        '<span id="safe &quot;quoted&quot; &amp; &lt;tag&gt;"></span>',
      );
    });

    test('preserves literal entity text in raw attribute and ID values', () {
      final attribute = m.Element('span', [])..attributes['title'] = '&amp;';
      final generatedId = m.Element('span', [])..generatedId = '&amp;';

      expect(
        m.renderToHtml([attribute, generatedId]),
        '<span title="&amp;amp;"></span><span id="&amp;amp;"></span>',
      );
    });

    test('preserves normalized parser attribute output', () {
      expect(
        m.markdownToHtml('[link](https://example.test "A & B")'),
        '<p><a href="https://example.test" title="A &amp; B">'
        'link</a></p>\n',
      );

      expect(
        m.markdownToHtml('```dart meta & value\ncode\n```'),
        '<pre data-metadata="meta &amp; value"><code '
        'class="language-dart">code\n</code></pre>\n',
      );
    });

    test('preserves parser-generated URL and image text attributes', () {
      const url = 'https://example.com/?a=1&b=2';
      expect(
        m.markdownToHtml('<$url>'),
        '<p><a href="https://example.com/?a=1&amp;b=2">'
        'https://example.com/?a=1&amp;b=2</a></p>\n',
      );
      expect(
        m.markdownToHtml(
          'www.example.com/?a=1&b=2',
          extensionSet: m.ExtensionSet.gitHubFlavored,
        ),
        '<p><a href="http://www.example.com/?a=1&amp;b=2">'
        'www.example.com/?a=1&amp;b=2</a></p>\n',
      );
      expect(
        m.markdownToHtml('![A & B](https://example.com/img.png)'),
        '<p><img src="https://example.com/img.png" alt="A &amp; B" /></p>\n',
      );
      expect(
        m.markdownToHtml(r'''![![`&amp;`](inner.png)](outer.png)'''),
        '<p><img src="outer.png" alt="&amp;amp;" /></p>\n',
      );
    });

    test('preserves raw image alt entities when HTML encoding is disabled', () {
      expect(
        m.markdownToHtml(r'![`&amp;`](image.png)', encodeHtml: false),
        '<p><img src="image.png" alt="&amp;amp;" /></p>\n',
      );
      expect(
        m.markdownToHtml('![&amp;amp;](image.png)', encodeHtml: false),
        '<p><img src="image.png" alt="&amp;amp;" /></p>\n',
      );
    });
  });

  // ===========================================================================
  // 1. markdown_extensions_test.dart
  // ===========================================================================
  group('DisplayMathBlockSyntax - cross-line display math', () {
    test('keeps list-looking formula lines inside a display math block', () {
      const input = r'''Before

$$
\text{地面有效辐射}
- \text{地面吸收的大气逆辐射}
$$

After''';
      final nodes = _parseLikeMarkdownGenerator(input);
      final latex = _findElement(nodes, 'latex');

      expect(latex, isNotNull);
      expect(latex!.attributes['content'],
          r'\text{地面有效辐射}' '\n' r'- \text{地面吸收的大气逆辐射}');
      expect(latex.attributes['isInline'], 'false');
      expect(_findElement(nodes, 'ul'), isNull);

      final streamingNodes = _parseLikeMarkdownGenerator(r'$$' '\n- x');
      final openMath = _findElement(streamingNodes, 'latex');
      expect(openMath, isNotNull);
      expect(openMath!.attributes['content'], isNull);
      expect(_findElement(streamingNodes, 'ul'), isNull);

      final codeNodes = _parseLikeMarkdownGenerator(r'''    $$
    x
    $$''');
      expect(_findElement(codeNodes, 'latex'), isNull);
      expect(_findElement(codeNodes, 'pre'), isNotNull);

      final fencedCodeNodes = _parseLikeMarkdownGenerator(r'''$$
x
```
$$
```''');
      expect(_findElement(fencedCodeNodes, 'latex'), isNull);
      expect(_findElement(fencedCodeNodes, 'pre'), isNotNull);

      final tabClosedFenceNodes = _parseLikeMarkdownGenerator(
        r'$$'
        '\nx\n```\n'
        r'$$'
        '\n```\t\n'
        r'$$',
      );
      final tabClosedFenceMath = _findElement(tabClosedFenceNodes, 'latex');
      expect(tabClosedFenceMath, isNotNull);
      expect(
        tabClosedFenceMath!.attributes['content'],
        'x\n```\n'
        r'$$'
        '\n```\t',
      );
    });
  });

  group('MarkdownGenerator.buildPlainTextPreview - Markdown constructs', () {
    test('renders underscore bold while preserving ordinary long text', () {
      final emphasized = markdownGenerator.buildPlainTextPreview([
        'prefix ' * 1000 + '__important__',
      ]);
      final emphasizedSpans = [
        for (final widget in emphasized)
          if (widget is Padding)
            (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
      ];
      final boldSpan = emphasizedSpans
          .map((span) => _leafSpanWithText(span, 'important'))
          .whereType<TextSpan>()
          .firstOrNull;

      expect(boldSpan?.style?.fontWeight, FontWeight.bold);
      expect(
        emphasizedSpans.map((span) => span.toPlainText()).join(),
        isNot(contains('__')),
      );

      final ordinaryText =
          'ordinary module__name `__module__` `a `` __nested__ b` ' * 1000;
      var parsedNodeCount = 0;
      final previewGenerator = MarkdownGenerator(
        inlineSyntaxList: [_UnexpectedParseSyntax()],
        onNodeAccepted: (node, index) => parsedNodeCount++,
      );
      final ordinary = previewGenerator.buildPlainTextPreview([ordinaryText]);
      final ordinarySpan = (ordinary.single as Padding).child as Text;
      expect(ordinarySpan.textSpan?.toPlainText(), ordinaryText);
      expect(parsedNodeCount, 0);

      final unmatchedEmphasisCandidates = '__x ' * 2048;
      final unmatchedEmphasisPreview = previewGenerator.buildPlainTextPreview([
        unmatchedEmphasisCandidates,
      ]);
      expect(
        ((unmatchedEmphasisPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        unmatchedEmphasisCandidates,
      );
      expect(parsedNodeCount, 0);

      parsedNodeCount = 0;
      const inlineLinkDestination = '[link](https://example.com/__segment__)';
      final inlineLinkPreview = previewGenerator.buildPlainTextPreview([
        inlineLinkDestination,
      ]);
      expect(
        ((inlineLinkPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        inlineLinkDestination,
      );
      expect(parsedNodeCount, 0);

      const multilineLinkTitle = '[x](<url> "title\n__literal__")';
      final multilineLinkTitlePreview = previewGenerator.buildPlainTextPreview([
        multilineLinkTitle,
      ]);
      expect(
        ((multilineLinkTitlePreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        multilineLinkTitle,
      );
      expect(parsedNodeCount, 0);

      const linkWithLineBreak = '[x](url\n__bold__)';
      final linkWithLineBreakPreview =
          markdownGenerator.buildPlainTextPreview([linkWithLineBreak]);
      final linkWithLineBreakSpan = _unwrapLinkRecognizerLifecycle(
        (linkWithLineBreakPreview.single as Padding).child!,
      ) as Text;
      expect(
        _leafSpanWithText(linkWithLineBreakSpan.textSpan!, 'bold')
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );

      const malformedLinkDestination = '[x](url __bold__)';
      final malformedLinkPreview = markdownGenerator.buildPlainTextPreview([
        malformedLinkDestination,
      ]);
      final malformedLinkSpans = [
        for (final widget in malformedLinkPreview)
          if (widget is Padding)
            (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
      ];
      expect(
        malformedLinkSpans
            .map((span) => _leafSpanWithText(span, 'bold'))
            .whereType<TextSpan>()
            .firstOrNull
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );

      const malformedAngleLinkTitle = '[x](<url>"__bold__")';
      final malformedAngleLinkPreview =
          markdownGenerator.buildPlainTextPreview([malformedAngleLinkTitle]);
      final malformedAngleLinkSpans = [
        for (final widget in malformedAngleLinkPreview)
          if (widget is Padding)
            (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
      ];
      expect(
        malformedAngleLinkSpans
            .map((span) => _leafSpanWithText(span, 'bold'))
            .whereType<TextSpan>()
            .firstOrNull
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );

      const inlineCodeAcrossParagraphs = '`unclosed\n\n__bold__`';
      final inlineCodeAcrossParagraphsPreview =
          markdownGenerator.buildPlainTextPreview([inlineCodeAcrossParagraphs]);
      final inlineCodeAcrossParagraphsSpans = [
        for (final widget in inlineCodeAcrossParagraphsPreview)
          if (widget is Padding)
            (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
      ];
      expect(
        inlineCodeAcrossParagraphsSpans
            .map((span) => _leafSpanWithText(span, 'bold'))
            .whereType<TextSpan>()
            .firstOrNull
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );

      const inlineCodeAcrossQuotedParagraphs = '> `unclosed\n>\n> __bold__`';
      parsedNodeCount = 0;
      previewGenerator.buildPlainTextPreview([
        inlineCodeAcrossQuotedParagraphs,
      ]);
      expect(parsedNodeCount, greaterThan(0));

      parsedNodeCount = 0;
      final unmatchedLinkMarkers = '](' * 1024;
      final unmatchedLinkPreview = previewGenerator.buildPlainTextPreview([
        unmatchedLinkMarkers,
      ]);
      expect(
        ((unmatchedLinkPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        unmatchedLinkMarkers,
      );
      expect(parsedNodeCount, 0);

      const escapedBracket = r'\](__bold__)';
      final escapedBracketPreview =
          markdownGenerator.buildPlainTextPreview([escapedBracket]);
      final escapedBracketSpan = _unwrapLinkRecognizerLifecycle(
        (escapedBracketPreview.single as Padding).child!,
      ) as Text;
      expect(
        _leafSpanWithText(escapedBracketSpan.textSpan!, 'bold')
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );

      const unclosedFence = '```\n__fenced__';
      final fencedPreview = previewGenerator.buildPlainTextPreview([
        unclosedFence,
      ]);
      expect(
        ((fencedPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        unclosedFence,
      );
      expect(parsedNodeCount, 0);

      const escapedBackticks = r'\` __escaped__ \`';
      final escapedPreview = previewGenerator.buildPlainTextPreview([
        escapedBackticks,
      ]);
      final escapedSpan = (_unwrapLinkRecognizerLifecycle(
        (escapedPreview.single as Padding).child!,
      ) as Text)
          .textSpan!;
      expect(
        _leafSpanWithText(escapedSpan, 'escaped')?.style?.fontWeight,
        FontWeight.bold,
      );
      expect(parsedNodeCount, greaterThan(0));

      for (final lineEnding in ['\r\n', '\r']) {
        final source = '```$lineEnding' +
            '__literal__$lineEnding```$lineEnding' +
            '__after__';
        final widgets = markdownGenerator.buildPlainTextPreview([source]);
        final spans = [
          for (final widget in widgets)
            if (widget is Padding)
              (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
        ];
        expect(
          spans.any((span) =>
              _leafSpanWithText(span, 'after')?.style?.fontWeight ==
              FontWeight.bold),
          isTrue,
          reason: 'closed fences should not mask emphasis after $lineEnding',
        );
      }

      parsedNodeCount = 0;
      const escapedFirstBacktick = r'\```__literal__``';
      final escapedFirstBacktickPreview =
          previewGenerator.buildPlainTextPreview([escapedFirstBacktick]);
      expect(
        ((escapedFirstBacktickPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        escapedFirstBacktick,
      );
      expect(parsedNodeCount, 0);

      parsedNodeCount = 0;
      const escapedDelimiterInCode = r'`foo\` __inside__`';
      final escapedDelimiterPreview = previewGenerator.buildPlainTextPreview([
        escapedDelimiterInCode,
      ]);
      final escapedDelimiterSpan = _unwrapLinkRecognizerLifecycle(
        (escapedDelimiterPreview.single as Padding).child!,
      ) as Text;
      expect(
        _leafSpanWithText(escapedDelimiterSpan.textSpan!, 'inside')
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );
      expect(parsedNodeCount, greaterThan(0));

      const invalidFenceInfo = '```lang`\n__valid__';
      final invalidFencePreview = previewGenerator.buildPlainTextPreview([
        invalidFenceInfo,
      ]);
      final invalidFenceSpan = _unwrapLinkRecognizerLifecycle(
        (invalidFencePreview.single as Padding).child!,
      ) as Text;
      expect(
        _leafSpanWithText(invalidFenceSpan.textSpan!, 'valid')
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );
      expect(parsedNodeCount, greaterThan(0));

      parsedNodeCount = 0;
      const quotedCode = '>     __literal__\n>\n> ```\n> __quoted__\n> ```';
      final quotedCodePreview = previewGenerator.buildPlainTextPreview([
        quotedCode,
      ]);
      expect(
        ((quotedCodePreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        quotedCode,
      );
      expect(parsedNodeCount, 0);

      parsedNodeCount = 0;
      const separatedMarkers = '__start\n\nordinary paragraph content\n\nend__';
      final separatedPreview = previewGenerator.buildPlainTextPreview([
        separatedMarkers,
      ]);
      expect(
        ((separatedPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        separatedMarkers,
      );
      expect(parsedNodeCount, 0);

      parsedNodeCount = 0;
      const indentedListCode = '-     __literal__';
      final indentedListPreview = previewGenerator.buildPlainTextPreview([
        indentedListCode,
      ]);
      expect(
        ((indentedListPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        indentedListCode,
      );
      expect(parsedNodeCount, 0);

      parsedNodeCount = 0;
      const nestedListFence =
          '- item\n  - ```\n    __literal__\n    ```\n\n__bold__';
      final nestedListFencePreview = previewGenerator.buildPlainTextPreview([
        nestedListFence,
      ]);
      final nestedListFenceSpans = [
        for (final widget in nestedListFencePreview)
          if (widget is Padding)
            (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
      ];
      expect(
        nestedListFenceSpans
            .map((span) => _leafSpanWithText(span, 'bold'))
            .whereType<TextSpan>()
            .firstOrNull
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );
      expect(parsedNodeCount, greaterThan(0));

      parsedNodeCount = 0;
      const deeplyNestedListFence =
          '- outer\n  - middle\n    - ```\n      __literal__\n      ```\n      __bold__';
      previewGenerator.buildPlainTextPreview([deeplyNestedListFence]);
      expect(parsedNodeCount, greaterThan(0));

      parsedNodeCount = 0;
      const escapedLiteral = r'\__literal__';
      final escapedLiteralPreview = previewGenerator.buildPlainTextPreview([
        escapedLiteral,
      ]);
      expect(
        ((escapedLiteralPreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        escapedLiteral,
      );
      expect(parsedNodeCount, 0);

      parsedNodeCount = 0;
      const unclosedListFence = '- ```\n  __literal__';
      final listFencePreview = previewGenerator.buildPlainTextPreview([
        unclosedListFence,
      ]);
      expect(
        ((listFencePreview.single as Padding).child as Text)
            .textSpan
            ?.toPlainText(),
        unclosedListFence,
      );
      expect(parsedNodeCount, 0);

      const mixedBacktickRuns = r'`x `` y ` __bold__ ``z``';
      final mixedBacktickPreview = previewGenerator.buildPlainTextPreview([
        mixedBacktickRuns,
      ]);
      final mixedBacktickSpan = _unwrapLinkRecognizerLifecycle(
        (mixedBacktickPreview.single as Padding).child!,
      ) as Text;
      expect(
        _leafSpanWithText(mixedBacktickSpan.textSpan!, 'bold')
            ?.style
            ?.fontWeight,
        FontWeight.bold,
      );
      expect(parsedNodeCount, greaterThan(0));
    });

    test('renders display math and bold in the bounded streaming preview', () {
      final widgets = markdownGenerator.buildPlainTextPreview(
        [
          r'''$$
\text{地面有效辐射}
- \text{地面吸收的大气逆辐射}
$$

**不一定。** and **也可能是**''',
        ],
      );
      final spans = [
        for (final widget in widgets)
          if (widget is Padding)
            (_unwrapLinkRecognizerLifecycle(widget.child!) as Text).textSpan!,
      ];
      TextSpan? findSpan(String text) {
        for (final span in spans) {
          final found = _leafSpanWithText(span, text);
          if (found != null) return found;
        }
        return null;
      }

      expect(findSpan('不一定。')?.style?.fontWeight, FontWeight.bold);
      expect(findSpan('也可能是')?.style?.fontWeight, FontWeight.bold);
      expect(_widgetsFromInlineSpans(widgets), isNotEmpty);
      final renderedText = spans.map((span) => span.toPlainText()).join();
      expect(renderedText, isNot(contains('**')));
      expect(renderedText, isNot(contains(r'$$')));
      expect(renderedText, isNot(contains(r'\text')));
    });
  });

  group('LatexSyntax - inline math \$...\$', () {
    test('parses simple inline math', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'The formula $E = mc^2$ is famous.';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 1);
      expect(matches[0].group(0), r'$E = mc^2$');
    });

    test('parses inline math with complex content', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'$\alpha + \beta = \gamma$';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 1);
      expect(matches[0].group(0), r'$\alpha + \beta = \gamma$');
    });

    test('parses multiple inline math expressions', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'$a^2$ and $b^2$ are squares.';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 2);
      expect(matches[0].group(0), r'$a^2$');
      expect(matches[1].group(0), r'$b^2$');
    });

    test('does not match standalone dollar sign', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'This is 5$ for the item.';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 0);
    });

    test('parses inline math with special characters', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'$x_{n+1} = \frac{1}{2}$';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 1);
      expect(matches[0].group(0), r'$x_{n+1} = \frac{1}{2}$');
    });

    test('AST contains inline math element after parsing', () {
      final nodes = _parseWithLatex(r'Inline $x^2$ math.');
      final latexEl = _findElement(nodes, 'latex');
      expect(latexEl, isNotNull);
      expect(latexEl!.attributes['content'], 'x^2');
      expect(latexEl.attributes['isInline'], 'true');
    });
  });

  group('LatexSyntax - block math \$\$...\$\$', () {
    test('parses simple block math', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'Here is a formula: $$\int_0^\infty e^{-x} dx$$';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 1);
      expect(matches[0].group(0), r'$$\int_0^\infty e^{-x} dx$$');
    });

    test('parses block math with complex content', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'$$\sum_{i=1}^{n} i = \frac{n(n+1)}{2}$$';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 1);
      expect(matches[0].group(0), r'$$\sum_{i=1}^{n} i = \frac{n(n+1)}{2}$$');
    });

    test('parses multiple block math expressions', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'$$\int f(x) dx$$ and $$\sum a_n$$';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 2);
    });

    test('distinguishes inline and block math', () {
      final regex = RegExp(LatexSyntax.latexPattern);
      final input = r'Inline $x^2$ and block $$\sum_{i=1}^n i$$';
      final matches = regex.allMatches(input).toList();
      expect(matches.length, 2);
      expect(matches[0].group(0), r'$x^2$');
      expect(matches[1].group(0), r'$$\sum_{i=1}^n i$$');
    });

    test('AST contains block math element with isInline=false', () {
      final nodes = _parseWithLatex(r'Block $$\int dx$$ here.');
      final latexEl = _findElement(nodes, 'latex');
      expect(latexEl, isNotNull);
      expect(latexEl!.attributes['content'], r'\int dx');
      expect(latexEl.attributes['isInline'], 'false');
    });
  });

  group('LatexSyntax - edge cases', () {
    test('empty block math (\$\$ alone) does not create math element', () {
      final nodes = _parseWithLatex(r'Empty block math $$.');
      final latexEl = _findElement(nodes, 'latex');
      expect(latexEl, isNull);
    });

    test('empty inline math (\$ alone) does not create math element', () {
      final nodes = _parseWithLatex(r'Empty inline math $.');
      final latexEl = _findElement(nodes, 'latex');
      expect(latexEl, isNull);
    });

    test('multiple math expressions in a single paragraph', () {
      final nodes = _parseWithLatex(r'$a^2$ plus $b^2$ equals $c^2$');
      final latexElements = <m.Element>[];
      void findLatex(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'latex') {
            latexElements.add(node);
          }
          if (node is m.Element) {
            findLatex(node.children ?? []);
          }
        }
      }

      findLatex(nodes);
      expect(latexElements.length, 3);
      expect(latexElements[0].attributes['content'], 'a^2');
      expect(latexElements[1].attributes['content'], 'b^2');
      expect(latexElements[2].attributes['content'], 'c^2');
    });
  });

  group('LatexSyntax - additional math forms', () {
    test('parses parenthesized and bracketed delimiters', () {
      final nodes = _parseWithLatex(r'Inline \(x^2\), display \[y^2\].');
      final elements = <m.Element>[];
      void collect(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'latex') elements.add(node);
          if (node is m.Element) collect(node.children ?? []);
        }
      }

      collect(nodes);
      expect(elements.map((e) => e.attributes['content']), ['x^2', 'y^2']);
      expect(elements.map((e) => e.attributes['isInline']), ['true', 'false']);
    });

    test('parses equation, align, and gather environments as display math', () {
      final nodes = _parseWithLatex(
        r'\begin{equation}x=1\end{equation}'
        '\n\n'
        r'\begin{align}x&=1\\y&=2\end{align}'
        '\n\n'
        r'\begin{gather}x=1\\y=2\end{gather}',
      );
      final elements = <m.Element>[];
      void collect(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'latex') elements.add(node);
          if (node is m.Element) collect(node.children ?? []);
        }
      }

      collect(nodes);
      expect(elements, hasLength(3));
      expect(
          elements.every((e) => e.attributes['isInline'] == 'false'), isTrue);
    });

    test('escaped and incomplete delimiters stay literal', () {
      const source = r'Escaped \$x$ and \(y plus \[z plus $unfinished';
      final nodes = _parseWithLatex(source);
      expect(_findElement(nodes, 'latex'), isNull);
      expect(
        _collectPlainText(nodes).join(),
        source.replaceFirst(r'\$', r'$'),
      );
    });

    test('escaped dollar inside math does not end the formula', () {
      final nodes = _parseWithLatex(r'$a\$b$');
      final formula = _findElement(nodes, 'latex');
      expect(formula, isNotNull);
      expect(formula!.attributes['content'], r'a\$b');
    });

    test('escaped dollar-like text does not consume the next formula', () {
      final nodes = _parseWithLatex(r'\$x$ plus $y$');
      final elements = <m.Element>[];
      void collect(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'latex') elements.add(node);
          if (node is m.Element) collect(node.children ?? []);
        }
      }

      collect(nodes);
      expect(elements, hasLength(1));
      expect(elements.single.attributes['content'], 'y');
    });

    test('escaped dollar text before an adjacent formula stays literal', () {
      final nodes = _parseWithLatex(r'\$x$y$');
      final elements = <m.Element>[];
      void collect(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'latex') elements.add(node);
          if (node is m.Element) collect(node.children ?? []);
        }
      }

      collect(nodes);
      expect(elements, hasLength(1));
      expect(elements.single.attributes['content'], 'y');
    });

    test('math-like content in inline and fenced code stays code', () {
      final nodes = _parseLikeMarkdownGenerator(
        r'`$x$`' '\n\n````\n' r'\(y\)' '\n````',
      );
      expect(_findElement(nodes, 'latex'), isNull);
      expect(_findElement(nodes, 'code'), isNotNull);
      expect(_findElement(nodes, 'pre'), isNotNull);
    });

    testWidgets('math, latex, and tex fences render through math widgets',
        (WidgetTester tester) async {
      const md = '```math\nx^2\n```\n\n'
          '~~~latex\ny^2\n~~~\n\n'
          '```tex\nz^2\n```';
      final widgets = markdownGenerator.buildWidgets(
        md,
        config: buildMarkdownConfig(isDark: false),
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Column(children: widgets)),
      ));

      expect(find.byType(Math), findsNWidgets(3));
      expect(find.byType(CodeBlockSourceView), findsNothing);
    });
  });

  group('LatexNode', () {
    testWidgets('build returns WidgetSpan for inline math',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'E = mc^2', 'isInline': 'true'},
        r'$E = mc^2$',
        config,
      );
      node.style = const TextStyle(fontSize: 16);

      final span = node.build();
      expect(span, isA<WidgetSpan>());
      final widgetSpan = span as WidgetSpan;
      expect(widgetSpan.alignment, PlaceholderAlignment.middle);
    });

    testWidgets('empty content falls back to text',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': '', 'isInline': 'true'},
        r'$$',
        config,
      );

      final span = node.build();
      expect(span, isA<TextSpan>());
      final textSpan = span as TextSpan;
      expect(textSpan.text, r'$$');
    });

    testWidgets('block mode returns WidgetSpan', (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'\int dx', 'isInline': 'false'},
        r'$$\int dx$$',
        config,
      );
      node.style = const TextStyle(fontSize: 16);

      final span = node.build();
      expect(span, isA<WidgetSpan>());
    });

    testWidgets('wide display math can scroll horizontally',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {
          'content': List.filled(20, r'\frac{a}{b}').join(' + '),
          'isInline': 'false',
        },
        r'$$ wide formula $$',
        config,
      );
      node.style = const TextStyle(fontSize: 16);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.windows),
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: Text.rich(TextSpan(children: [node.build()])),
            ),
          ),
        ),
      );

      final scrollView = find.byType(SingleChildScrollView);
      expect(scrollView, findsOneWidget);
      expect(
        tester
            .widgetList<ScrollConfiguration>(find.byType(ScrollConfiguration))
            .any(
              (configuration) => configuration.behavior.dragDevices
                  .contains(PointerDeviceKind.mouse),
            ),
        isTrue,
      );
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: scrollView, matching: find.byType(Scrollable)),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      await tester.drag(
        scrollView,
        const Offset(-100, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(0));
    });

    testWidgets('wide inline math can scroll horizontally',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {
          'content': List.filled(20, r'\frac{a}{b}').join(' + '),
          'isInline': 'true',
        },
        r'$wide formula$',
        config,
      );
      node.style = const TextStyle(fontSize: 16);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: Text.rich(TextSpan(children: [node.build()])),
            ),
          ),
        ),
      );

      final scrollView = find.byType(SingleChildScrollView);
      expect(scrollView, findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: scrollView, matching: find.byType(Scrollable)),
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(0));

      await tester.drag(scrollView, const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(0));
    });

    testWidgets('parse error keeps red source and opens its detail on tap',
        (WidgetTester tester) async {
      final node = LatexNode(
        {'content': r'\frac{1}{', 'isInline': 'true'},
        r'$\frac{1}{$',
        MarkdownConfig.defaultConfig,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Text.rich(node.build())),
      ));

      final fallback = find.text(r'$\frac{1}{$', findRichText: true);
      expect(fallback, findsOneWidget);
      final fallbackText = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == r'$\frac{1}{$',
      );
      expect(tester.widget<Text>(fallbackText).style?.color, Colors.red);
      await tester.tap(fallback);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      final parserError = find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.data?.contains('Parser Error') == true &&
            widget.data?.contains('Expected') == true,
      );
      expect(parserError, findsOneWidget);
    });
  });

  group('LatexNode - mhchem \\ce support', () {
    // Regression: $\ce{...}$ used to hit "Undefined control sequence: \ce"
    // in flutter_math_fork and fall back to the raw red text. The
    // preprocessor must make it render real math instead.

    testWidgets('renders \\ce{H2O} without the error fallback',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'\ce{H2O}', 'isInline': 'true'},
        r'$\ce{H2O}$',
        config,
      );
      node.style = const TextStyle(fontSize: 16, color: Colors.black);

      final span = node.build() as WidgetSpan;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: Text.rich(TextSpan(children: [span])),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.text(r'$\ce{H2O}$'), findsNothing,
          reason: 'the raw-text error fallback must not appear');
    });

    testWidgets('renders a reaction equation without the error fallback',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'\ce{2H2 + O2 -> 2H2O}', 'isInline': 'false'},
        r'$$\ce{2H2 + O2 -> 2H2O}$$',
        config,
      );
      node.style = const TextStyle(fontSize: 16, color: Colors.black);

      final span = node.build() as WidgetSpan;
      final child = (span.child as Container).child!;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: Text.rich(TextSpan(children: [WidgetSpan(child: child)])),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.text(r'$$\ce{2H2 + O2 -> 2H2O}$$'), findsNothing,
          reason: 'the raw-text error fallback must not appear');
    });

    testWidgets('renders \\pu units without the error fallback',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'\pu{123 kJ/mol}', 'isInline': 'true'},
        r'$\pu{123 kJ/mol}$',
        config,
      );
      node.style = const TextStyle(fontSize: 16, color: Colors.black);

      final span = node.build() as WidgetSpan;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: Text.rich(TextSpan(children: [span])),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.text(r'$\pu{123 kJ/mol}$'), findsNothing);
    });

    testWidgets('malformed \\ce falls back to the raw error text, no crash',
        (WidgetTester tester) async {
      // The preprocessor promises malformed input cannot crash rendering:
      // it is passed through unchanged and the existing error fallback
      // (raw red text) takes over.
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'\ce{H2O', 'isInline': 'true'},
        r'$\ce{H2O$',
        config,
      );
      node.style = const TextStyle(fontSize: 16, color: Colors.black);

      final span = node.build() as WidgetSpan;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: Text.rich(TextSpan(children: [span])),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.text(r'$\ce{H2O$'), findsOneWidget,
          reason: 'malformed input must keep the legacy error fallback');
    });
  });

  group('LatexNode - display math is 1.3x inline math', () {
    // Regression: `$$...$$` display math must render 1.3x larger than the
    // surrounding text, and the line containing it must grow to fit.
    // Inline `$...$` math must keep the regular text size.

    testWidgets('block math font size is 1.3x the text size',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'\int dx', 'isInline': 'false'},
        r'$$\int dx$$',
        config,
      );

      final span = node.build() as WidgetSpan;
      final math = ((span.child as Container).child! as ScrollConfiguration)
          .child as SingleChildScrollView;
      final renderedMath = (math.child as Math);

      expect(renderedMath.textStyle, isNotNull);
      expect(renderedMath.textStyle!.fontSize, 20.8,
          reason: 'block/display math must render at 1.3x the text size '
              '(config.p.textStyle.fontSize is 16)');
    });

    testWidgets('inline math font size stays at the text size',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;
      final node = LatexNode(
        {'content': r'E = mc^2', 'isInline': 'true'},
        r'$E = mc^2$',
        config,
      );

      final span = node.build() as WidgetSpan;
      final math =
          ((span.child as ScrollConfiguration).child as SingleChildScrollView)
              .child as Math;

      expect(math.textStyle, isNotNull);
      expect(math.textStyle!.fontSize, 16,
          reason: 'inline math must keep the regular text size, not 1.3x');
    });

    testWidgets('the block-math line grows to fit the 1.3x formula',
        (WidgetTester tester) async {
      final config = MarkdownConfig.defaultConfig;

      Widget richTextWith(WidgetSpan span) => MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: Center(
                child: KeyedSubtree(
                  key: const ValueKey('math-line'),
                  child: SizedBox(
                    width: 300,
                    child: Text.rich(TextSpan(children: [span])),
                  ),
                ),
              ),
            ),
          );

      final blockNode = LatexNode(
        {'content': r'\frac{a}{b}', 'isInline': 'false'},
        r'$$\frac{a}{b}$$',
        config,
      );
      final blockSpan = blockNode.build() as WidgetSpan;
      final blockMath =
          ((blockSpan.child as Container).child! as ScrollConfiguration).child
              as SingleChildScrollView;
      final renderedBlockMath = blockMath.child as Math;
      expect(renderedBlockMath.textStyle!.fontSize, 20.8);

      final inlineNode = LatexNode(
        {'content': r'\frac{a}{b}', 'isInline': 'true'},
        r'$\frac{a}{b}$',
        config,
      );
      final inlineMath =
          (((inlineNode.build() as WidgetSpan).child as ScrollConfiguration)
                  .child as SingleChildScrollView)
              .child as Math;

      // Reference height: the same formula rendered inline at 16px,
      // measured standalone. flutter_math_fork scales every dimension
      // linearly with fontSize, so the block formula (20.8px) is exactly
      // 1.3x this height.
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(child: inlineMath),
        ),
      ));
      final inlineMathHeight = tester.getSize(find.byType(Math)).height;
      expect(inlineMathHeight, greaterThan(0),
          reason: 'the math must render with real dimensions for this test');

      // The block line must be tall enough to contain the 1.3x formula
      // (1.3 * inline height) plus the block container's vertical
      // padding/margin (8+8+8+8 = 32). If the line did not grow with the
      // formula, the formula would overflow into the adjacent lines.
      await tester.pumpWidget(richTextWith(blockSpan));
      final blockLineHeight =
          tester.getSize(find.byKey(const ValueKey('math-line'))).height;

      expect(blockLineHeight,
          greaterThanOrEqualTo(inlineMathHeight * 1.3 + 32 - 2),
          reason: 'the line containing a 1.3x block formula must be tall '
              'enough to fit it (1.3x the inline math height) plus the '
              'container padding/margin');
    });
  });

  group('Fenced code whitespace', () {
    test('preserves leading indentation and trailing line spaces', () {
      expect(
        _renderedCodeLines('```text\n    first  \n      second\n```'),
        ['    first  ', '      second'],
      );
    });

    test('preserves blank lines at the start and end of the code body', () {
      expect(
        _renderedCodeLines('```text\n\nfirst\n\n```'),
        ['', 'first', ''],
      );
    });
  });

  group('Mermaid code block builder', () {
    test('PreConfig.builder is set after adding mermaid support', () {
      final pre = codeBlockPreConfig(isDark: false);
      expect(pre.builder, isNotNull,
          reason:
              'codeBlockPreConfig should have a builder for mermaid detection');
    });

    test('returns MermaidRenderWidget for mermaid language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('graph TD\nA-->B', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>());
      final mermaidWidget = widget as MermaidRenderWidget;
      expect(mermaidWidget.mermaidCode, 'graph TD\nA-->B');
    });

    test('returns CodeBlockSourceView for non-mermaid/non-html language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('print("hello")', 'python');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('returns CodeBlockSourceView for empty language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('some code', '');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('returns CodeBlockSourceView for unknown language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('some code', 'unknown_language_xyz');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('mermaid builder works in dark mode too', () {
      final pre = codeBlockPreConfig(isDark: true);
      final builder = pre.builder!;
      final widget = builder('graph TD', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>());
    });
  });

  group('PreConfig.copy builder', () {
    test('preserves the original builder unless a replacement is supplied', () {
      final original = PreConfig(
        builder: (_, _) => const Text('original code builder'),
      );
      final copied = original.copy();
      final replaced = original.copy(
        builder: (_, _) => const Text('replacement code builder'),
      );

      List<Widget> render(PreConfig config) {
        return _widgetsFromInlineSpans(
          MarkdownGenerator().buildWidgets(
            '```dart\nprint("hello")\n```',
            config: MarkdownConfig(configs: [config]),
          ),
        );
      }

      expect(
        render(copied),
        contains(isA<Text>()
            .having((widget) => widget.data, 'data', 'original code builder')),
      );
      expect(
        render(replaced),
        contains(isA<Text>().having(
            (widget) => widget.data, 'data', 'replacement code builder')),
      );

      final wrapped = original.copy(wrapper: (child, _, _) => child);
      expect(wrapped.builder, isNull,
          reason: 'a supplied wrapper replaces the copied builder');

      final wrapperConfig = PreConfig(wrapper: (child, _, _) => child);
      final built = wrapperConfig.copy(
        builder: (_, _) => const Text('replacement code builder'),
      );
      expect(built.wrapper, isNull,
          reason: 'a supplied builder replaces the copied wrapper');
    });
  });

  group('buildMessageMarkdownConfig - per-message streaming', () {
    // Regression: when a new message starts streaming, previously rendered
    // mermaid diagrams in OLD messages must NOT show the "正在生成..."
    // loading placeholder and must NOT re-render. Only the message that is
    // currently being generated may use the streaming config.
    test('old messages use non-streaming config while conversation streams',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'new-message-id',
        messageId: 'old-message-id',
      );
      final widget = config.pre.builder!('graph TD\nA-->B', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>(),
          reason: 'an old message must render mermaid normally, not show the '
              'streaming loading placeholder');
    });

    test('the message currently being generated uses the streaming config', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
      );
      final widget = config.pre.builder!('graph TD\nA-->B', 'mermaid');
      expect(widget, isNot(isA<MermaidRenderWidget>()));
      expect(widget, isNot(isA<CodeBlockSourceView>()));
    });

    test('conversation not streaming: mermaid renders normally', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: false,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
      );
      final widget = config.pre.builder!('graph TD\nA-->B', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>());
    });

    test('streamingMsgId is null: mermaid renders normally', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: null,
        messageId: 'any-message-id',
      );
      final widget = config.pre.builder!('graph TD\nA-->B', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>());
    });

    test('non-mermaid code renders normally with either config', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
      );
      final widget = config.pre.builder!('print("hi")', 'python');
      expect(widget, isA<CodeBlockSourceView>());
    });
  });

  group('unclosedFenceTail - fence completion detection', () {
    // Regression: while a message streams, the "正在生成..." placeholder
    // must only show while the mermaid code fence is STILL OPEN. A closed
    // fence (even when the stream continues after it) must render
    // immediately. The markdown parser swallows everything after an
    // unclosed fence into one code block; unclosedFenceTail returns that
    // swallowed tail so the builder can tell it apart from closed blocks.

    test('markdown parser swallows an unclosed fence into one code block', () {
      // Sanity check of the core assumption behind unclosedFenceTail:
      // the parser hands the builder the whole tail as ONE code block.
      // (encodeHtml: false matches markdown_widget's MarkdownGenerator.)
      final doc =
          m.Document(encodeHtml: false).parse('```mermaid\ngraph TD\nA-->B');
      final pre =
          doc.firstWhere((n) => n is m.Element && n.tag == 'pre') as m.Element;
      final code = (pre.children!.first as m.Element).textContent;
      expect(code.trim(), 'graph TD\nA-->B');
    });

    test('markdown parser keeps a closed fence separate from later text', () {
      final doc =
          m.Document(encodeHtml: false).parse('```mermaid\nA\n```\nmore text');
      final pre =
          doc.firstWhere((n) => n is m.Element && n.tag == 'pre') as m.Element;
      final code = pre.children!.first as m.Element;
      expect(code.tag, 'code');
      expect(code.textContent.trim(), 'A');
      // The text after the closed fence is NOT swallowed into the block.
      expect(doc.whereType<m.Element>().where((n) => n.tag == 'code').length,
          lessThan(2));
    });

    test('returns null when the last fence is closed', () {
      expect(unclosedFenceTail('```mermaid\ngraph TD\nA-->B\n```\nmore text'),
          isNull);
      expect(unclosedFenceTail('text without fences'), isNull);
      expect(unclosedFenceTail(''), isNull);
    });

    test('returns the tail when the last fence is still open', () {
      expect(
          unclosedFenceTail('```mermaid\ngraph TD\nA-->B'), 'graph TD\nA-->B');
      // No trailing newline yet (mid-stream).
      expect(unclosedFenceTail('```mermaid\ngraph TD\nA--'), 'graph TD\nA--');
      // Opening fence with nothing after it yet.
      expect(unclosedFenceTail('```mermaid'), '');
    });

    test('returns null when an open fence is closed by a later fence', () {
      expect(
          unclosedFenceTail('```mermaid\ngraph TD\n```\n```python\nx = 1\n```'),
          isNull);
    });

    test('multiple blocks: only a still-open LAST fence yields a tail', () {
      // First mermaid block closed, second still open → tail is the
      // second block's partial content only.
      expect(
          unclosedFenceTail('```mermaid\nA\n```\n\n```mermaid\nB\nC'), 'B\nC');
    });

    test('tilde fences are detected too', () {
      expect(unclosedFenceTail('~~~mermaid\ngraph TD'), 'graph TD');
      expect(unclosedFenceTail('~~~mermaid\nA\n~~~\ntext'), isNull);
    });

    test('a fence line with an info string does not close an open fence', () {
      // CommonMark: closing fences cannot carry an info string.
      expect(unclosedFenceTail('```mermaid\n```python'), isNotNull);
    });

    test('trailing blank lines are part of the tail (trim-insensitive)', () {
      expect(unclosedFenceTail('```mermaid\nA\n\n'), isNotNull);
      // The parser drops a trailing blank line (spec 127/128) and appends
      // a newline; the trim-insensitive equality must still match.
      expect(isStreamingMermaidTail('A', '```mermaid\nA\n\n'), isTrue);
    });

    test('CRLF line endings are normalized like the parser does', () {
      // markdown_widget splits on RegExp(r'(\r?\n)|(\r)'), so the parser's
      // code never contains \r; the tail must match it.
      expect(unclosedFenceTail('```mermaid\r\ngraph TD\r\nA-->B'),
          'graph TD\nA-->B');
      expect(
          isStreamingMermaidTail(
              'graph TD\nA-->B', '```mermaid\r\ngraph TD\r\nA-->B'),
          isTrue);
    });

    test('CommonMark allows 1-3 leading spaces on fences', () {
      expect(unclosedFenceTail(' ```mermaid\nA'), 'A');
      expect(unclosedFenceTail('   ```mermaid\nA'), 'A');
      // Indented closing fence closes too.
      expect(unclosedFenceTail('```mermaid\nA\n ```'), isNull);
      // 4 spaces is not a fence (indented code instead).
      expect(unclosedFenceTail('    ```mermaid\nA'), isNull);
    });

    test('a longer closing run closes the fence', () {
      expect(unclosedFenceTail('```mermaid\nA\n````'), isNull);
    });

    test('backticks inside a backtick fence info string do not open it', () {
      // CommonMark: backtick fences cannot contain backticks in info.
      expect(unclosedFenceTail('```foo`bar\nA'), isNull);
    });
  });

  group('buildMessageMarkdownConfig - fence-aware streaming placeholder', () {
    testWidgets('French Mermaid loading label fits at 3x text scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Widget buildApp(double textScale) => MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 288,
                    child: Builder(
                      builder: (context) {
                        final config = buildMessageMarkdownConfig(
                          isDark: false,
                          conversationIsStreaming: true,
                          streamingMsgId: 'message',
                          messageId: 'message',
                          streamingText: '```mermaid\ngraph TD\nA-->B',
                        );
                        return config.pre.builder!(
                            'graph TD\nA-->B', 'mermaid');
                      },
                    ),
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildApp(1));
      final card = find.byKey(const Key('mermaid_loading_card'));
      expect(tester.getSize(card).height, 100);

      await tester.pumpWidget(buildApp(3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final label = find.text('Génération en cours…');
      expect(label, findsOneWidget);
      expect(tester.getRect(label).height, greaterThan(36));
      final cardRect = tester.getRect(card);
      expect(cardRect.height, greaterThan(100));
      expect(tester.getRect(label).top, greaterThan(cardRect.top));
      expect(tester.getRect(label).bottom, lessThan(cardRect.bottom));
      expect(tester.takeException(), isNull);
    });

    // Regression: during streaming only the mermaid block whose fence is
    // still OPEN shows "正在生成..."; blocks whose fence has closed render
    // immediately (and only once), even while the stream continues after
    // them — including messages with MULTIPLE mermaid blocks.
    test('open trailing mermaid block shows the streaming placeholder', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '```mermaid\ngraph TD\nA-->B',
      );
      final widget = config.pre.builder!('graph TD\nA-->B', 'mermaid');
      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'an open fence must keep showing the generating state');
    });

    test('closed mermaid block renders while the stream continues', () {
      // First block closed, second still open → first renders.
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '```mermaid\nA\n```\n\n```mermaid\nB',
      );
      final widget = config.pre.builder!('A', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>(),
          reason: 'a closed fence must render immediately, even mid-stream');
    });

    test('closed mermaid block renders when identical to the open tail', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '```mermaid\nA\n```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the earlier closed chart should render immediately');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the identical trailing open chart should keep loading');
    });

    test('quoted closed mermaid block does not shift the open tail position',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '> ```mermaid\n> A\n> ```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the earlier quoted chart should render immediately');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the identical trailing open chart should keep loading');
    });

    test('open quoted mermaid block keeps the streaming placeholder', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '> ```mermaid\n> A',
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'an open quoted fence should keep showing the loading state');
    });

    test('open quoted mermaid fence removes available content indentation', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '>   ```mermaid\n>  graph TD\n>  A',
      );
      final widget = config.pre.builder!('graph TD\nA', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'quoted content indentation is removed up to fence indent');
    });

    test('tab-indented code in a quote does not shift the open mermaid index',
        () {
      const streamingText =
          '```mermaid\nA\n```\n\n> \t```mermaid\n> \tA\n\n```mermaid\nA';
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(3));
      expect(codeWidgets.first, isA<MermaidRenderWidget>());
      expect(codeWidgets[1], isNot(isA<MermaidRenderWidget>()),
          reason: 'the parser treats tab-indented quote content as plain code');
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the real trailing Mermaid block should keep loading');
    });

    test('nested quoted tabs retain their source column for open fences', () {
      const streamingText =
          '```mermaid\nA\n```\n\n>\t> \t```mermaid\n>\t> \tA\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      expect(_findElement(parsed, 'pre'), isNotNull);
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(3));
      expect(codeWidgets.first, isA<MermaidRenderWidget>());
      expect(codeWidgets[1], isNot(isA<MermaidRenderWidget>()),
          reason: 'the parser treats the nested tabbed block as plain code');
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing Mermaid fence should keep loading');
    });

    test('list-item mermaid fence does not shift the open tail position', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '- ```mermaid\n  A\n  ```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the earlier list-item chart should render immediately');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the identical trailing open chart should keep loading');
    });

    test('open list-continuation mermaid fence keeps loading', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '- item\n  ```mermaid\n  A\n  B',
      );
      final widget = config.pre.builder!('A\nB', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'an open list-continuation fence should keep loading');
    });

    test('tab-separated open list-item mermaid fence keeps loading', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '-\t```mermaid\n\tA\n\tB',
      );
      final widget = config.pre.builder!('A\nB', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'an open tab-indented list-item fence should keep loading');
    });

    test('open blockquote inside list-item mermaid fence keeps loading', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '- > ```mermaid\n  > A\n  > B',
      );
      final widget = config.pre.builder!('A\nB', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'an open nested blockquote fence should keep loading');
    });

    test('html comment fences do not shift the open mermaid tail position', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '<!--\n```mermaid\nA\n```\n-->\n\n```mermaid\nA',
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'comment contents are not Markdown code blocks');
    });

    test('raw html block fences do not shift the open mermaid tail position',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText:
            '<script>\n```mermaid\nA\n```\n</script>\n\n<div>\n```mermaid\nB\n```\n</div>\n\n```mermaid\nA',
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'raw HTML blocks do not contain Markdown code blocks');
    });

    test('raw script termination matches the Markdown parser behavior', () {
      const streamingText =
          '```mermaid\nA\n```\n\n<script>\n</style>\n```mermaid\nA\n```\n</script>\n\n```mermaid\nA';
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(3),
          reason: 'the Markdown parser ends the script block at </style>');
      expect(codeWidgets.first, isA<MermaidRenderWidget>());
      expect(codeWidgets[1], isA<MermaidRenderWidget>());
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing Mermaid fence should keep loading');
    });

    test('html block ending its quote reprocesses a top-level mermaid fence',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '> <script>\n> code\n```mermaid\nA',
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'a fence after the quote ends is the open streaming chart');
    });

    test('open quoted mermaid fence ends when its quote ends', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '> ```mermaid\n> A\n```mermaid\nB',
      );
      final builder = config.pre.builder!;

      final quotedBlock = builder('A', 'mermaid');
      final topLevelBlock = builder('B', 'mermaid');

      expect(quotedBlock, isA<MermaidRenderWidget>(),
          reason: 'the quoted fence ends when the quote container ends');
      expect(topLevelBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the top-level trailing fence should keep loading');
    });

    test('thematic break permits standalone HTML block fence skipping', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: [
          '* * *',
          '<span>',
          '```mermaid',
          'fake',
          '```',
          '',
          '```mermaid',
          'A',
          '```',
          '',
          '```mermaid',
          'A',
        ].join('\n'),
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the fake HTML-contained fence must not shift block order');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing fence should keep loading');
    });

    test('setext-looking text at document start does not hide HTML fences', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: [
          '===',
          '<span>',
          '```mermaid',
          'fake',
          '```',
          '',
          '```mermaid',
          'A',
          '```',
          '',
          '```mermaid',
          'A',
        ].join('\n'),
      );
      final builder = config.pre.builder!;

      builder('fake', 'mermaid');
      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'setext-looking text starts a paragraph at document start');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing fence should keep loading');
    });

    test(
        'vertical tab and form feed after heading marker keep HTML fences out of callback order',
        () {
      for (final separator in const ['\u000b', '\u000c']) {
        final streamingText =
            '#${separator} title\n<span>\n```mermaid\nfake\n```\n\n```mermaid\nA';
        final parsed = _parseLikeMarkdownGenerator(streamingText);
        expect(_findElement(parsed, 'h1'), isNotNull);
        final parsedCode = _findElement(parsed, 'code');
        expect(parsedCode?.attributes['class'], 'language-mermaid');

        final config = buildMessageMarkdownConfig(
          isDark: false,
          conversationIsStreaming: true,
          streamingMsgId: 'current-message-id',
          messageId: 'current-message-id',
          streamingText: streamingText,
        );
        final widget = config.pre.builder!(parsedCode!.textContent, 'mermaid');

        expect(widget, isNot(isA<MermaidRenderWidget>()),
            reason:
                'the parsed open fence should keep its loading state for $separator');
      }
    });

    test(
        'vertical tab and form feed after Setext underline keep HTML fences out of callback order',
        () {
      for (final separator in const ['\u000b', '\u000c']) {
        final streamingText = [
          'Paragraph',
          '---$separator',
          '<span>',
          '```mermaid',
          'fake',
          '```',
          '</span>',
          '',
          '```mermaid',
          'A',
        ].join('\n');
        final parsed = _parseLikeMarkdownGenerator(streamingText);
        expect(_findElement(parsed, 'h2'), isNotNull,
            reason: 'the parser accepts the Setext suffix for $separator');
        final parsedCode = _findElement(parsed, 'code');
        expect(parsedCode?.attributes['class'], 'language-mermaid');
        expect(parsedCode?.textContent.trim(), 'A',
            reason: 'the fenced text inside standalone HTML is not parsed');

        final config = buildMessageMarkdownConfig(
          isDark: false,
          conversationIsStreaming: true,
          streamingMsgId: 'current-message-id',
          messageId: 'current-message-id',
          streamingText: streamingText,
        );
        final codeWidgets = _widgetsFromInlineSpans(
          markdownGenerator.buildWidgets(streamingText, config: config),
        );

        expect(codeWidgets, hasLength(1),
            reason: 'only the parsed trailing Mermaid fence gets a callback');
        expect(codeWidgets.single, isNot(isA<MermaidRenderWidget>()),
            reason:
                'the actual parsed open fence should keep loading for $separator');
      }
    });

    test('vertical tab and form feed do not end raw HTML blocks', () {
      for (final separator in const ['\u000b', '\u000c']) {
        final streamingText =
            '<span>\n${separator}\n```mermaid\nfake\n```\n\n```mermaid\nA';
        final parsed = _parseLikeMarkdownGenerator(streamingText);
        final parsedCode = _findElement(parsed, 'code');
        expect(parsedCode?.attributes['class'], 'language-mermaid');
        expect(parsedCode?.textContent.trim(), 'A');

        final config = buildMessageMarkdownConfig(
          isDark: false,
          conversationIsStreaming: true,
          streamingMsgId: 'current-message-id',
          messageId: 'current-message-id',
          streamingText: streamingText,
        );
        final widget = config.pre.builder!(parsedCode!.textContent, 'mermaid');

        expect(widget, isNot(isA<MermaidRenderWidget>()),
            reason:
                'the raw HTML block should keep its fake fence from shifting the open callback for $separator');
      }
    });

    test('tab after list continuation indent keeps open Mermaid fence loading',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '- item\n  \t```mermaid\n  \tA',
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'a tab after list continuation indent belongs to the fence');
    });

    test('ordered list starting at two does not interrupt a paragraph', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText:
            'Paragraph\n2. ```mermaid\n   fake\noutside\n\n```mermaid\nA\n```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'paragraph text must not add a phantom Mermaid callback');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the real trailing Mermaid block should keep loading');
    });

    test('ordered list starting at one can interrupt a paragraph', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: 'Paragraph\n1. ```mermaid\n   A\n   B',
      );
      final widget = config.pre.builder!('A\nB', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'an ordered list starting at one may interrupt a paragraph');
    });

    test('nested ordered list after paragraph keeps open mermaid loading', () {
      const streamingText = '- item\n  paragraph\n  2. ```mermaid\n     A';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final parsedCode = _findElement(parsed, 'code');
      expect(parsedCode?.attributes['class'], 'language-mermaid');
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final widget = config.pre.builder!(parsedCode!.textContent, 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'the nested open fence should keep its loading state');
    });

    test('empty nested list items keep the trailing mermaid block loading', () {
      const streamingText =
          '```mermaid\nA\n```\n\n-\n  -\n    ```mermaid\n    A';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final parsedCodes = <m.Element>[];

      void collectCodeBlocks(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'code') {
            parsedCodes.add(node);
          }
          if (node is m.Element) collectCodeBlocks(node.children ?? []);
        }
      }

      collectCodeBlocks(parsed);
      expect(parsedCodes, hasLength(2));
      expect(
        parsedCodes.map((code) => code.attributes['class']),
        everyElement('language-mermaid'),
      );

      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final builder = config.pre.builder!;
      final closedBlock = builder(parsedCodes[0].textContent, 'mermaid');
      final openBlock = builder(parsedCodes[1].textContent, 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the earlier closed chart should render immediately');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the nested open chart should keep its loading state');
    });

    test('same-line-closed HTML comment preserves the paragraph boundary', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText:
            '<!-- -->\n<span>\n```mermaid\nfake\n```\n\n```mermaid\nA\n```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason:
              'HTML-contained fence text must not shift the callback index');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing Mermaid block should keep loading');
    });

    test('blank line inside list-item mermaid fence keeps loading', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '- item\n  ```mermaid\n  A\n\n  B',
      );
      final widget = config.pre.builder!('A\n\nB', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'blank lines do not end the active list-item fence');
    });

    test('inline HTML tag in a paragraph does not hide Mermaid fences', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: 'Paragraph\n<span>\n```mermaid\nA\n```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the paragraph-contained tag does not hide the closed chart');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual open chart remains the final Mermaid block');
    });

    test('GFM table and footnote code preserve raw HTML fence order', () {
      final streamingText = [
        '| Name | Value |',
        '| --- | --- |',
        '| item | 1 |',
        '[^note]: Definition',
        '    indented code',
        '<span>',
        '```mermaid',
        'fake',
        '```',
        '',
        '```mermaid',
        'A',
      ].join('\n');
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      expect(_findElement(parsed, 'table'), isNotNull);
      final codeNodes = <m.Element>[];

      void collectCodeNodes(List<m.Node> nodes) {
        for (final node in nodes) {
          if (node is m.Element && node.tag == 'code') codeNodes.add(node);
          if (node is m.Element) collectCodeNodes(node.children ?? []);
        }
      }

      collectCodeNodes(parsed);
      final mermaidCodes = codeNodes
          .where((code) => code.attributes['class'] == 'language-mermaid')
          .toList();
      expect(mermaidCodes, hasLength(1));
      expect(mermaidCodes.single.textContent.trim(), 'A');

      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final widget = config.pre.builder!(
        mermaidCodes.single.textContent,
        'mermaid',
      );

      expect(
        widget,
        isNot(isA<MermaidRenderWidget>()),
        reason: 'the raw HTML fake fence must not shift the open callback',
      );
    });

    test('link reference definition ends paragraph state before raw HTML', () {
      const streamingText =
          '[ref]: /url\n<span>\n```mermaid\nfake\n```\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(_findElement(parsed, 'code'), isNotNull);
      expect(codeWidgets, hasLength(1));
      expect(codeWidgets.single, isNot(isA<MermaidRenderWidget>()),
          reason: 'the raw HTML fence must not shift the open callback index');
    });

    test('link reference definition inside paragraph preserves Mermaid indices',
        () {
      final streamingText = [
        'Paragraph text',
        '[ref]: /url',
        '<span>',
        '```mermaid',
        'A',
        '```',
        '',
        '```mermaid',
        'A',
      ].join('\n');
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<MermaidRenderWidget>(),
          reason: 'the closed Mermaid block must not be mistaken for the tail');
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing Mermaid fence should keep loading');
    });

    test('slash not followed by greater-than does not start an HTML block', () {
      const streamingText = '<div/foo>\n```mermaid\nA\n```\n\n```mermaid\nA';
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<MermaidRenderWidget>(),
          reason: 'the parser recognizes the closed fence as Markdown code');
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the trailing open fence should keep the loading state');
    });

    test('nested blockquote resets list paragraph state for HTML blocks', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: [
          '- item',
          '  - paragraph',
          '    > <span>',
          '    > ```mermaid',
          '    > fake',
          '    > ```',
          '',
          '```mermaid',
          'A',
        ].join('\n'),
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing chart should keep the loading state');
    });

    test('lazy blockquote continuation does not become a raw HTML block', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: [
          '> paragraph',
          '<span>',
          '```mermaid',
          'A',
          '```',
          '',
          '```mermaid',
          'A',
        ].join('\n'),
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the closed chart in the lazy continuation should render');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the actual trailing chart should keep loading');
    });

    test('indented text inside paragraph does not hide parsed Mermaid fence',
        () {
      const streamingText =
          'Paragraph\n    indented text\n<span>\n```mermaid\nA';
      expect(_findElement(_parseLikeMarkdownGenerator(streamingText), 'pre'),
          isNotNull,
          reason: 'the Markdown parser recognizes the trailing fenced block');
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(1));
      expect(codeWidgets.single, isNot(isA<MermaidRenderWidget>()),
          reason: 'the parsed trailing Mermaid block should keep loading');
    });

    test(
        'nested list-continuation mermaid fence does not shift the open tail position',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText:
            '- item\n    ```mermaid\n    A\n    ```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the earlier nested chart should render immediately');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the identical trailing open chart should keep loading');
    });

    test('lazy list continuation keeps later tabbed fence inside its list', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText:
            '- item\nunindented continuation\n  \t```mermaid\n  \tA\n  \t```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      final closedBlock = builder('A', 'mermaid');
      final openBlock = builder('A', 'mermaid');

      expect(closedBlock, isA<MermaidRenderWidget>(),
          reason: 'the closed list chart should render immediately');
      expect(openBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'the trailing chart should remain in its list-aware order');
    });

    test('tab after nested list marker uses the source column', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '- item\n  -\t```mermaid\n    A',
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'the nested list continuation fence should keep loading');
    });

    test('overpadded tab after nested marker does not create a Mermaid block',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: [
          '- item',
          '  1.\t  ```mermaid',
          '     fake',
          '     ```',
          '',
          '```mermaid',
          'A',
        ].join('\n'),
      );
      final widget = config.pre.builder!('A', 'mermaid');

      expect(widget, isNot(isA<MermaidRenderWidget>()),
          reason: 'overpadded indentation is not a Mermaid fence');
    });

    test('all mermaid blocks render once every fence is closed', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '```mermaid\nA\n```\n\n```mermaid\nB\n```',
      );
      expect(config.pre.builder!('A', 'mermaid'), isA<MermaidRenderWidget>());
      expect(config.pre.builder!('B', 'mermaid'), isA<MermaidRenderWidget>());
    });

    test('mermaid code identical to the tail of a CLOSED fence renders', () {
      // The tail comparison must only match the open fence's tail, not a
      // closed block whose content happens to appear at the end.
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '```mermaid\nA\n```',
      );
      final widget = config.pre.builder!('A', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>());
    });

    test('mermaid fence indices restart for each parse using the same config',
        () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: '```mermaid\nA\n```\n\n```mermaid\nA',
      );
      final builder = config.pre.builder!;

      builder('A', 'mermaid');
      final firstParseOpenBlock = builder('A', 'mermaid');
      builder('A', 'mermaid');
      final secondParseOpenBlock = builder('A', 'mermaid');

      expect(firstParseOpenBlock, isNot(isA<MermaidRenderWidget>()));
      expect(secondParseOpenBlock, isNot(isA<MermaidRenderWidget>()),
          reason: 'reusing the config must not advance the block ordinal');
    });

    test('tab in mermaid info string does not shift parsed fence ordinals', () {
      const streamingText = '```mermaid\tmetadata\nA\n```\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final parsedPre = _findElement(parsed, 'pre');
      final parsedCode = _findElement(parsed, 'code');
      expect(parsedPre?.attributes['data-metadata'], 'metadata');
      expect(parsedCode?.attributes['class'], 'language-mermaid');
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<MermaidRenderWidget>(),
          reason: 'the closed tab-metadata Mermaid fence should render');
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the parsed trailing Mermaid block should keep loading');
    });

    test('hyphenated Mermaid language keeps parsed fence ordinals aligned', () {
      const streamingText = '```python-mermaid\nA\n```\n\n```mermaid\nA';
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<MermaidRenderWidget>());
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the parsed trailing Mermaid block should keep loading');
    });

    test('HTML entities in Mermaid fence language keep parsed ordinals aligned',
        () {
      const streamingText = '```merm&#97;id\nA\n```\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final parsedCode = _findElement(parsed, 'code');
      expect(parsedCode?.attributes['class'], 'language-mermaid');

      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<MermaidRenderWidget>());
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the parsed trailing Mermaid block should keep loading');
    });

    test('lowercase HTML CDATA does not shift parsed Mermaid tail index', () {
      const streamingText =
          '<![cdata[\n```mermaid\nA\n```\n]]>\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      expect(_findElement(parsed, 'pre'), isNotNull);

      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(1));
      expect(codeWidgets.single, isNot(isA<MermaidRenderWidget>()),
          reason: 'the trailing Mermaid block should remain in loading state');
    });

    test('tilde Mermaid fence metadata may contain backticks', () {
      const streamingText = '~~~merm&#97;id meta`data\nA\n~~~\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final parsedCode = _findElement(parsed, 'code');
      expect(parsedCode?.attributes['class'], 'language-mermaid');

      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<MermaidRenderWidget>());
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the parsed trailing Mermaid block should keep loading');
    });

    test('decoded language whitespace follows the parser callback value', () {
      const streamingText = '```foo-mermaid&#32;bar\nA\n```\n\n```mermaid\nA';
      final parsed = _parseLikeMarkdownGenerator(streamingText);
      final parsedCode = _findElement(parsed, 'code');
      expect(parsedCode?.attributes['class'], 'language-foo-mermaid bar');

      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
        streamingText: streamingText,
      );
      final codeWidgets = _widgetsFromInlineSpans(
        markdownGenerator.buildWidgets(streamingText, config: config),
      );

      expect(codeWidgets, hasLength(2));
      expect(codeWidgets.first, isA<CodeBlockSourceView>());
      expect(codeWidgets.last, isNot(isA<MermaidRenderWidget>()),
          reason: 'the parsed trailing Mermaid block should keep loading');
    });

    test('streamingText null keeps the legacy loading behavior', () {
      final config = buildMessageMarkdownConfig(
        isDark: false,
        conversationIsStreaming: true,
        streamingMsgId: 'current-message-id',
        messageId: 'current-message-id',
      );
      final widget = config.pre.builder!('A', 'mermaid');
      expect(widget, isNot(isA<MermaidRenderWidget>()));
    });
  });

  group('HTML code block builder', () {
    test('returns HtmlCodeBlockWidget for html language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('<h1>Hello</h1>', 'html');
      expect(widget, isA<HtmlCodeBlockWidget>());
      final htmlWidget = widget as HtmlCodeBlockWidget;
      expect(htmlWidget.htmlCode, '<h1>Hello</h1>');
    });

    test('returns CodeBlockSourceView for non-html languages (python)', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('print("hello")', 'python');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('returns CodeBlockSourceView for non-html languages (dart)', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('void main() {}', 'dart');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('returns CodeBlockSourceView for empty language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('<h1>test</h1>', '');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('returns CodeBlockSourceView for unknown language', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final widget = builder('<h1>test</h1>', 'unknown_language_xyz');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('html builder works in dark mode too', () {
      final pre = codeBlockPreConfig(isDark: true);
      final builder = pre.builder!;
      final widget = builder('<button>Click</button>', 'html');
      expect(widget, isA<HtmlCodeBlockWidget>());
      final htmlWidget = widget as HtmlCodeBlockWidget;
      expect(htmlWidget.htmlCode, '<button>Click</button>');
    });

    test('mermaid still works when HTML support is added', () {
      final pre = codeBlockPreConfig(isDark: false);
      final builder = pre.builder!;
      final mermaidWidget = builder('graph TD', 'mermaid');
      expect(mermaidWidget, isA<MermaidRenderWidget>());
    });

    test('preConfig builder returns MermaidRenderWidget when not streaming',
        () {
      final pre = codeBlockPreConfig(isDark: false, isStreaming: false);
      final builder = pre.builder!;
      final widget = builder('graph TD\nA-->B', 'mermaid');
      expect(widget, isA<MermaidRenderWidget>());
    });

    test(
        'preConfig builder returns loading widget (not CodeBlockSourceView) when streaming mermaid',
        () {
      final pre = codeBlockPreConfig(isDark: false, isStreaming: true);
      final builder = pre.builder!;
      final widget = builder('graph TD\nA-->B', 'mermaid');
      // During streaming, mermaid code blocks now show a loading widget
      // instead of CodeBlockSourceView or the full MermaidRenderWidget.
      expect(widget, isNot(isA<CodeBlockSourceView>()));
      expect(widget, isNot(isA<MermaidRenderWidget>()));
    });

    test('preConfig builder still renders non-mermaid code during streaming',
        () {
      final pre = codeBlockPreConfig(isDark: false, isStreaming: true);
      final builder = pre.builder!;
      final widget = builder('print("hello")', 'python');
      expect(widget, isA<CodeBlockSourceView>());
    });

    test('preConfig builder still renders html code during streaming', () {
      final pre = codeBlockPreConfig(isDark: false, isStreaming: true);
      final builder = pre.builder!;
      final widget = builder('<h1>Hello</h1>', 'html');
      expect(widget, isA<HtmlCodeBlockWidget>());
    });

    test('html block with an OPEN fence gets isStreaming=true', () {
      // Same fence-completion check as mermaid: while the html fence is
      // still open (streamingText is the unclosed tail), the card must
      // show its "正在生成中" state.
      final pre = codeBlockPreConfig(
        isDark: false,
        isStreaming: true,
        streamingText: '```html\n<div>',
      );
      final widget = pre.builder!('<div>', 'html') as HtmlCodeBlockWidget;
      expect(widget.isStreaming, isTrue);
    });

    test('html block with a CLOSED fence renders as a finished card', () {
      // The stream continues after the closed fence, but this html block
      // itself is complete → the card must NOT show "正在生成中".
      final pre = codeBlockPreConfig(
        isDark: false,
        isStreaming: true,
        streamingText: '```html\n<div>x</div>\n```\nmore text',
      );
      final widget =
          pre.builder!('<div>x</div>', 'html') as HtmlCodeBlockWidget;
      expect(widget.isStreaming, isFalse);
    });

    test('uppercase HTML fence renders the card with the as-is language', () {
      // ```HTML must be treated as html (case-insensitive) and the badge
      // must keep the original casing.
      final pre = codeBlockPreConfig(isDark: false);
      final widget =
          pre.builder!('<h1>Hello</h1>', 'HTML') as HtmlCodeBlockWidget;
      expect(widget.language, 'HTML');
    });

    test('language label is passed through to CodeBlockSourceView', () {
      final pre = codeBlockPreConfig(isDark: false);
      final widget =
          pre.builder!('print("hi")', 'python') as CodeBlockSourceView;
      expect(widget.language, 'python');
    });

    test('empty language passes an empty label to CodeBlockSourceView', () {
      final pre = codeBlockPreConfig(isDark: false);
      final widget = pre.builder!('some code', '') as CodeBlockSourceView;
      expect(widget.language, '');
    });

    test('plain code block is streaming only while it is the open tail', () {
      // Same fence-completion check as mermaid/html: of the two python
      // blocks in the streaming text, only the still-open trailing one is
      // the block currently being generated.
      final pre = codeBlockPreConfig(
        isDark: false,
        isStreaming: true,
        streamingText:
            '```python\nclosed\n```\nthen prose\n```python\nopen\nmore',
      );
      final closed = pre.builder!('closed', 'python') as CodeBlockSourceView;
      expect(closed.isStreaming, isFalse,
          reason: 'a closed block must not auto-scroll');
      final openTail =
          pre.builder!('open\nmore', 'python') as CodeBlockSourceView;
      expect(openTail.isStreaming, isTrue,
          reason: 'the still-open trailing block is the one being generated');
    });

    test('plain code block is streaming when streamingText is unavailable', () {
      // Legacy path (streamingText == null): every code block in the
      // streaming message is treated as still being generated.
      final pre = codeBlockPreConfig(isDark: false, isStreaming: true);
      final widget = pre.builder!('x = 1', 'python') as CodeBlockSourceView;
      expect(widget.isStreaming, isTrue);
    });

    test('plain code block is not streaming when the message is not', () {
      final pre = codeBlockPreConfig(isDark: false, isStreaming: false);
      final widget = pre.builder!('x = 1', 'python') as CodeBlockSourceView;
      expect(widget.isStreaming, isFalse);
    });
  });

  group('BrSyntax - HTML <br> line breaks', () {
    // Regression: models often emit `<br>` inside table cells to force a
    // line break. The markdown package's InlineHtmlSyntax passes inline
    // HTML through as literal text, so `<br>` used to render as the
    // characters "<br>" instead of a line break.

    test('table cell <br> becomes a br element, not literal text', () {
      const md = '| 属性 | 值 |\n| --- | --- |\n| 名称 | 张三<br>李四 |';
      final nodes = _parseLikeMarkdownGenerator(md);

      // Find the cell that contains "张三" (the first td is the "名称" cell).
      m.Element? cellWithBr;
      void findCell(List<m.Node> list) {
        for (final n in list) {
          if (n is m.Element && n.tag == 'td' && n.textContent.contains('张三')) {
            cellWithBr = n;
          }
          if (n is m.Element) findCell(n.children ?? []);
        }
      }

      findCell(nodes);
      expect(cellWithBr, isNotNull);
      final cell = cellWithBr!;

      // The cell must contain a real br element...
      expect(_findElement([cell], 'br'), isNotNull);
      // ...and NO literal "<br>" text anywhere in the cell.
      final texts = <String>[];
      void collectText(List<m.Node> list) {
        for (final n in list) {
          if (n is m.Text) texts.add(n.text);
          if (n is m.Element) collectText(n.children ?? []);
        }
      }

      collectText(cell.children ?? []);
      expect(texts.any((t) => t.contains('<br>')), isFalse,
          reason: '<br> must be parsed as a br element, not literal text');
    });

    test('common <br> variants all become br elements', () {
      for (final br in ['<br>', '<br/>', '<br />', '</br>', '<BR>']) {
        final nodes = _parseLikeMarkdownGenerator('x $br y');
        expect(_findElement(nodes, 'br'), isNotNull,
            reason: '"$br" must be parsed as a line break');
      }
    });

    test('escaped \\<br> stays literal text', () {
      final nodes = _parseLikeMarkdownGenerator(r'a \<br> b');
      expect(_findElement(nodes, 'br'), isNull,
          reason: 'an escaped <br> must render as literal text');
    });

    test('similar tags (<break>, <brx>) are not treated as line breaks', () {
      final nodes = _parseLikeMarkdownGenerator('a <break> b <brx> c');
      expect(_findElement(nodes, 'br'), isNull);
    });

    test('a <br> inside an inline code span stays literal', () {
      final nodes = _parseLikeMarkdownGenerator(r'`a<br>b`');
      expect(_findElement(nodes, 'br'), isNull);
      final code = _findElement(nodes, 'code');
      expect(code, isNotNull);
      expect(code!.textContent, 'a<br>b');
    });

    testWidgets('table cell <br> renders as an in-cell line break',
        (WidgetTester tester) async {
      const md = '| 名称 | 值 |\n| --- | --- |\n| 张三<br>李四 | 1 |\n| 王五 | 2 |';
      final config = buildMarkdownConfig(isDark: false);
      final widgets = markdownGenerator.buildWidgets(md, config: config);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Column(children: widgets),
        ),
      ));

      expect(find.text('张三\n李四', findRichText: true), findsOneWidget,
          reason: 'the cell must render as two lines, not literal <br>');
      expect(find.textContaining('<br>', findRichText: true), findsNothing);
    });

    testWidgets('<br> in a paragraph also renders as a line break',
        (WidgetTester tester) async {
      const md = '第一行<br>第二行';
      final config = buildMarkdownConfig(isDark: false);
      final widgets = markdownGenerator.buildWidgets(md, config: config);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Column(children: widgets),
        ),
      ));

      expect(find.text('第一行\n第二行', findRichText: true), findsOneWidget);
      expect(find.textContaining('<br>', findRichText: true), findsNothing);
    });
  });

  group('USyntax - HTML <u> underline tags', () {
    // Regression: models emit `<u>...</u>` to underline text. The markdown
    // package's InlineHtmlSyntax passes inline HTML through as literal
    // text, so `<u>下划线文本</u>` used to render as the characters
    // "<u>下划线文本</u>" instead of underlined text.

    test('<u>text</u> parses into a u element, not literal text', () {
      final nodes = _parseLikeMarkdownGenerator('这是<u>下划线文本</u>。');

      final u = _findElement(nodes, 'u');
      expect(u, isNotNull,
          reason: '<u>...</u> must be parsed into a u element');
      expect(u!.textContent, '下划线文本');
      // No literal "<u>" / "</u>" text anywhere in the AST.
      expect(
          _collectPlainText(nodes)
              .any((t) => t.contains('<u>') || t.contains('</u>')),
          isFalse,
          reason: 'the tags must not survive as literal text');
    });

    test('nested markdown inside <u>...</u> is still parsed', () {
      final nodes = _parseLikeMarkdownGenerator('<u>**加粗**文本</u>');

      final u = _findElement(nodes, 'u');
      expect(u, isNotNull);
      expect(_findElement([u!], 'strong'), isNotNull,
          reason: '**bold** inside <u> must remain real markdown');
      // The ** delimiters are consumed by the emphasis parser, so the
      // plain text content keeps only "加粗".
      expect(u.textContent, '加粗文本');
    });

    test('unclosed <u> without </u> stays literal text', () {
      final nodes = _parseLikeMarkdownGenerator('a <u> b');
      expect(_findElement(nodes, 'u'), isNull);
      expect(_collectPlainText(nodes).join(), contains('<u>'),
          reason: 'an unclosed tag must render as literal characters');
    });

    test('an opening <u> alone on a line stays literal (HTML block)', () {
      // CommonMark HTML-block rule (type 7): a complete open tag followed
      // only by end-of-line starts an HTML block that is not inline-parsed.
      // Documented in USyntax; pinned here so a future change cannot
      // silently alter it.
      final nodes = _parseLikeMarkdownGenerator('<u>\ntext\n</u>');
      expect(_findElement(nodes, 'u'), isNull);
      expect(_collectPlainText(nodes).join(), '<u>\ntext\n</u>');
    });

    test('similar tags (<ul>, <u class="x">) are not treated as underline', () {
      const md = 'a <ul> b <u class="x">c</u> d';
      final nodes = _parseLikeMarkdownGenerator(md);
      expect(_findElement(nodes, 'u'), isNull,
          reason: 'attributed <u class="x"> and <ul> must not become u '
              'elements');

      // ...and the text is preserved verbatim.
      expect(_collectPlainText(nodes).join(), md,
          reason: 'non-matching tags must render as literal characters');
    });

    test('a <u> inside an inline code span stays literal', () {
      final nodes = _parseLikeMarkdownGenerator(r'`a<u>b</u>c`');
      expect(_findElement(nodes, 'u'), isNull);
      final code = _findElement(nodes, 'code');
      expect(code, isNotNull);
      expect(code!.textContent, 'a<u>b</u>c');
    });

    test('uppercase <U>...</U> is matched case-insensitively', () {
      final nodes = _parseLikeMarkdownGenerator('<U>大写</U>');
      final u = _findElement(nodes, 'u');
      expect(u, isNotNull);
      expect(u!.textContent, '大写');
    });

    testWidgets('<u>text</u> renders underlined text with no literal tags',
        (WidgetTester tester) async {
      const md = '这是<u>下划线文本</u>。';
      final config = buildMarkdownConfig(isDark: false);
      final widgets = markdownGenerator.buildWidgets(md, config: config);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Column(children: widgets),
        ),
      ));

      expect(find.text('这是下划线文本。', findRichText: true), findsOneWidget);
      expect(find.textContaining('<u>', findRichText: true), findsNothing);
      expect(find.textContaining('</u>', findRichText: true), findsNothing);

      // The underline must be scoped to exactly the tagged content: the
      // inner leaf span is underlined, the surrounding text is not.
      final rootSpan = _unwrapLinkRecognizerLifecycle(
        (widgets.single as Padding).child!,
      ) as Text;
      expect(_leafSpanWithText(rootSpan.textSpan!, '下划线文本')!.style?.decoration,
          TextDecoration.underline,
          reason: 'the tagged text must carry TextDecoration.underline');
      expect(_leafSpanWithText(rootSpan.textSpan!, '这是')!.style?.decoration,
          isNot(TextDecoration.underline),
          reason: 'text before <u> must not be underlined');
      expect(_leafSpanWithText(rootSpan.textSpan!, '。')!.style?.decoration,
          isNot(TextDecoration.underline),
          reason: 'text after </u> must not be underlined');
    });

    testWidgets('<u> with nested **bold** renders bold AND underlined',
        (WidgetTester tester) async {
      const md = '<u>普通与**加粗**文本</u>';
      final config = buildMarkdownConfig(isDark: false);
      final widgets = markdownGenerator.buildWidgets(md, config: config);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Column(children: widgets),
        ),
      ));

      final rootSpan = _unwrapLinkRecognizerLifecycle(
        (widgets.single as Padding).child!,
      ) as Text;
      final boldLeaf = _leafSpanWithText(rootSpan.textSpan!, '加粗')!;
      expect(boldLeaf.style?.fontWeight, FontWeight.bold,
          reason: 'nested **bold** must keep the bold weight');
      expect(boldLeaf.style?.decoration, TextDecoration.underline,
          reason: 'nested **bold** inside <u> must keep the underline');
      expect(_leafSpanWithText(rootSpan.textSpan!, '普通与')!.style?.decoration,
          TextDecoration.underline,
          reason: 'non-bold text inside <u> stays underlined');
    });
  });

  // ===========================================================================
  // 2. markdown_table_scroll_test.dart
  // ===========================================================================
  group('TableConfig - horizontal drag scroll wrapper', () {
    test('buildMarkdownConfig includes TableConfig with a wrapper', () {
      final config = buildMarkdownConfig(isDark: false);
      final tableConfig = config.table;
      expect(tableConfig, isA<TableConfig>());
      expect(tableConfig.wrapper, isNotNull,
          reason:
              'TableConfig.wrapper should be set to enable horizontal scrolling');
    });

    test('buildMarkdownConfig wrapper is a WidgetWrapper (function)', () {
      final config = buildMarkdownConfig(isDark: false);
      final wrapper = config.table.wrapper;
      expect(wrapper, isA<Widget Function(Widget child)>());
    });

    test('buildMarkdownConfig dark mode also includes table wrapper', () {
      final config = buildMarkdownConfig(isDark: true);
      expect(config.table.wrapper, isNotNull,
          reason:
              'Dark mode config should also have table wrapper for consistency');
    });

    test(
        'wrapper wraps child in a SingleChildScrollView with horizontal scroll',
        () {
      final config = buildMarkdownConfig(isDark: false);
      final wrapper = config.table.wrapper!;

      const testChild = SizedBox(width: 800, height: 100);
      final wrapped = wrapper(testChild);

      expect(wrapped, isA<SingleChildScrollView>(), reason: 'outermost widget');

      final scrollView = wrapped as SingleChildScrollView;
      expect(scrollView.scrollDirection, Axis.horizontal,
          reason: 'scroll direction should be horizontal');
    });

    test('wrapper clips child with Clip.hardEdge to prevent overflow', () {
      final config = buildMarkdownConfig(isDark: false);
      final wrapper = config.table.wrapper!;

      const testChild = SizedBox(width: 800, height: 100);
      final wrapped = wrapper(testChild);

      final scrollView = wrapped as SingleChildScrollView;
      expect(scrollView.clipBehavior, Clip.hardEdge,
          reason: 'should clip to prevent overflow beyond bubble');
    });
  });
}

class _UnexpectedParseSyntax extends m.InlineSyntax {
  _UnexpectedParseSyntax()
      : super(
          r'普通文本|__literal__|\\__literal__|__start|end__|__x|\[link\]\(https://example\.com/__segment__\)',
        );

  @override
  bool onMatch(m.InlineParser parser, Match match) {
    throw StateError('ordinary long preview should not run Markdown parsing');
  }
}
