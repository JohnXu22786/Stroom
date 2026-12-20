import 'dart:convert';

import 'package:dio/dio.dart';

typedef VisibleChat = Future<String?> Function(
  String prompt,
  CancelToken token,
);
VisibleChat? visibleChat;

class VisibleTurn {
  VisibleTurn(this.prompt, this.id);
  final String prompt;
  final String id;

  String get fill =>
      '''(() => {
    if (location.origin !== 'https://chatgpt.com' || location.pathname !== '/' ||
        document.querySelector('[data-message-author-role]')) return false;
    const box = document.querySelector('#prompt-textarea');
    if (!box?.isContentEditable || box.innerText.trim()) return false;
    box.focus();
    if (!document.execCommand('insertText', false, ${jsonEncode(prompt)})) return false;
    window.stroomTurn = ${jsonEncode(id)};
    const submit = () => {
      const button = document.querySelector('[data-testid="send-button"]');
      if (!button || button.disabled || !box.isConnected || location.pathname !== '/' ||
          box.innerText.trim() !== ${jsonEncode(prompt.trim())} ||
          document.querySelector('[data-message-author-role]')) return;
      button.click();
    };
    setTimeout(submit, 350);
    return true;
  })()''';

  static const snapshot = r'''(() => {
    if (location.origin !== 'https://chatgpt.com' || !window.stroomTurn ||
        document.querySelector('[data-testid="stop-button"]')) return null;
    const nodes = document.querySelectorAll('[data-message-author-role]');
    if (nodes.length !== 2 || nodes[0].dataset.messageAuthorRole !== 'user' ||
        nodes[1].dataset.messageAuthorRole !== 'assistant') return null;
    if (!nodes[1].closest('article')?.querySelector('[data-testid="copy-turn-action-button"]')) return null;
    const text = Array.from(nodes[1].querySelectorAll('.markdown'), n => n.innerText).join('\n');
    return [window.stroomTurn, nodes[0].innerText, text];
  })()''';

  String? reply(Object? data) {
    if (data case [String marker, String question, String answer]) {
      String normalize(String s) => s.trim().replaceAll('\r\n', '\n');
      if (marker == id &&
          normalize(question) == normalize(prompt) &&
          answer.trim().isNotEmpty)
        return answer;
    }
    return null;
  }
}
