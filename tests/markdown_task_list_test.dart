import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as markdown;

void main() {
  test('task markers at end of line render as checked and unchecked items', () {
    expect(
      markdown.markdownToHtml(
        '- [x]\n- [ ]\n- [x] Existing task\n',
        extensionSet: markdown.ExtensionSet.gitHubWeb,
      ),
      '<ul class="contains-task-list">\n'
      '<li class="task-list-item"><input type="checkbox" checked="true"></input></li>\n'
      '<li class="task-list-item"><input type="checkbox"></input></li>\n'
      '<li class="task-list-item"><input type="checkbox" checked="true"></input>Existing task</li>\n'
      '</ul>\n',
    );
  });

  test('checkbox marker on a continuation line remains literal', () {
    expect(
      markdown.markdownToHtml(
        '-\n  [x] task\n  [ ] literal continuation\n',
        extensionSet: markdown.ExtensionSet.gitHubWeb,
      ),
      '<ul class="contains-task-list">\n'
      '<li class="task-list-item"><input type="checkbox" checked="true"></input>task\n'
      '[ ] literal continuation</li>\n'
      '</ul>\n',
    );
  });

  test(
    'task state survives indented continuation lines after a blank item',
    () {
      expect(
        markdown.markdownToHtml(
          '-\n  [x] Checked task\n    Checked continuation\n'
          '-\n  [ ] Unchecked task\n    Unchecked continuation\n',
          extensionSet: markdown.ExtensionSet.gitHubWeb,
        ),
        '<ul class="contains-task-list">\n'
        '<li class="task-list-item"><input type="checkbox" checked="true"></input>Checked task\n'
        '  Checked continuation</li>\n'
        '<li class="task-list-item"><input type="checkbox"></input>Unchecked task\n'
        '  Unchecked continuation</li>\n'
        '</ul>\n',
      );
    },
  );
}
