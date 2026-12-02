import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as markdown;

void main() {
  test('image titles unescape punctuation like link titles', () {
    expect(
      markdown.markdownToHtml(r'[link](url "a \* b") ![image](url "a \* b")'),
      '<p><a href="url" title="a * b">link</a> '
      '<img src="url" alt="image" title="a * b" /></p>\n',
    );
  });
}
