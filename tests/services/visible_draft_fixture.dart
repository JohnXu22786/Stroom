import 'dart:convert';

import 'package:stroom/services/visible_chat.dart';

void main() {
  print(jsonEncode({
    for (final site in VisibleTurn.manualSites.entries)
      site.value: VisibleTurn('question', 'turn', site: site.key).fill,
  }));
}
