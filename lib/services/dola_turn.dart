import 'dart:convert';
import 'dart:math';

import 'package:uuid/uuid.dart';

import '../providers/website_event_stream.dart';

enum DolaMode {
  speed('dola-speed', 0, WebsiteEventStream.doubao),
  deepThink('dola-deep-think', 3, WebsiteEventStream.dolaDeepThink);

  const DolaMode(this.id, this._value, this.decoder);
  final String id;
  final int _value;
  final WebsiteEventStream decoder;

  static DolaMode select(String id) => values.firstWhere(
        (mode) => mode.id == id,
        orElse: () => throw const FormatException('Unsupported Dola mode'),
      );

  Map<String, dynamic> createTurn({
    required String prompt,
    required String fingerprint,
  }) {
    if (prompt.trim().isEmpty ||
        fingerprint.trim().isEmpty ||
        fingerprint.contains(RegExp(r'\s'))) {
      throw const FormatException('Invalid Dola turn');
    }
    const uuid = Uuid();
    final random = Random.secure();
    final localId = List.generate(16, (_) => random.nextInt(10)).join();
    final now = DateTime.now().millisecondsSinceEpoch;
    const init = {'need_ack_conversation': true};
    return {
      'client_meta': {
        'local_conversation_id': 'local_$localId',
        'conversation_id': '',
        'bot_id': '7339470689562525703',
        'last_section_id': '',
        'last_message_index': null,
      },
      'messages': [
        {
          'local_message_id': uuid.v4(),
          'message_status': 0,
          'content_block': [
            {
              'block_type': 10000,
              'block_id': uuid.v4(),
              'parent_id': '',
              'meta_info': [],
              'append_fields': [],
              'content': {
                'text_block': {
                  'text': prompt,
                  'icon_url': '',
                  'icon_url_dark': '',
                  'summary': '',
                },
                'pc_event_block': '',
              },
            },
          ],
        },
      ],
      'option': {
        'create_time_ms': now,
        'need_deep_think': _value,
        'unique_key': uuid.v4(),
        'need_create_conversation': true,
        'conversation_init_option': init,
        'sse_recv_event_options': {'support_chunk_delta': true},
        'recovery_option': {
          'is_recovery': false,
          'req_create_time_sec': now ~/ 1000,
          'append_sse_event_scene': 0,
        },
        'message_storage_type': 0,
        'is_regen': false,
        'is_replace': false,
        'start_seq': 0,
      },
      'user_context': [],
      'ext': {
        'use_deep_think': '$_value',
        'fp': fingerprint,
        'sub_conv_firstmet_type': '1',
        'collection_id': '',
        'conversation_init_option': jsonEncode(init),
        'commerce_credit_config_enable': '0',
      },
    };
  }
}
