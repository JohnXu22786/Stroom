import 'package:flutter/services.dart';

Future<void> loadChatIconFont() async {
  await (FontLoader('packages/cupertino_icons/CupertinoIcons')
        ..addFont(rootBundle
            .load('packages/cupertino_icons/assets/CupertinoIcons.ttf')))
      .load();
}
