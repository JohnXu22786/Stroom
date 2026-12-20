import 'dart:convert';

import 'package:stroom/services/visible_chat.dart';

void main() {
  print(jsonEncode({
    for (final site in VisibleTurn.manualSites.entries)
      site.value: {
        'fill': VisibleTurn('question', 'turn', site: site.key).fill,
        'read': VisibleTurn('question', 'turn', site: site.key).readAnswer,
      },
  }));
}
