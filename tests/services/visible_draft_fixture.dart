import 'dart:convert';

import 'package:stroom/services/visible_chat.dart';

void main() {
  print(jsonEncode({
    for (final site in VisibleTurn.manualSites.entries)
      site.value: {
        'fill': VisibleTurn('question', 'turn', site: site.key).fill,
        'send': VisibleTurn('question', 'turn', site: site.key).sendDraft,
        'poll': VisibleTurn('question', 'turn', site: site.key).answerScript(allowSelection: false),
        'read': VisibleTurn('question', 'turn', site: site.key).readAnswer,
      },
  }));
}
