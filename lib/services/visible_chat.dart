import 'dart:convert';

import 'package:dio/dio.dart';

typedef VisibleChat = Future<String?> Function(
  String site,
  String prompt,
  CancelToken token,
);
VisibleChat? visibleChat;

class VisibleTurn {
  VisibleTurn(this.prompt, this.id, {this.site = 'chatgpt-web'});
  final String site;
  bool get zai => site == 'zai-web';
  String get origin => zai ? 'https://chat.z.ai' : 'https://chatgpt.com';
  String get title => zai ? 'Z.ai Web' : 'ChatGPT Web';
  String get readAnswer => zai ? _zaiAnswer : snapshot;
  static const _zaiAnswer = r'''(() => {
    if(location.origin !== 'https://chat.z.ai' || !window.stroomTurn) return null;
    const root = document.querySelector('#messages-container');
    if (!root || !root.querySelector('.copy-response-button')) return null;
    const questions = root.querySelectorAll('.user-message .whitespace-pre-wrap');
    const answers = root.querySelectorAll('#response-content-container');
    if (questions.length !== 1 || answers.length !== 1) return null;
    const blocks = [...answers[0].querySelectorAll('.markdown, .markdown-body, .prose')];
    const text = blocks.length ? blocks.filter(b => !blocks.some(p => p !== b && p.contains(b)))
      .map(b => b.innerText).join('\n') : answers[0].innerText;
    return [window.stroomTurn, questions[0].innerText, text];
  })()''';
  final String prompt;
  final String id;

  String get fill => zai
      ? '''(() => {
    if (location.origin !== 'https://chat.z.ai' || location.pathname !== '/' ||
        document.querySelector('.user-message, #response-content-container')) return false;
    const box = document.querySelector('#chat-input');
    if (!(box instanceof HTMLTextAreaElement) || box.value.trim()) return false;
    const text = ${jsonEncode(prompt)};
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(box, text);
    box.dispatchEvent(new Event('input', {bubbles:true}));
    window.stroomTurn = ${jsonEncode(id)};
    setTimeout(() => {
      const button = document.querySelector('#send-message-button');
      if (box.isConnected && box.value === text && location.pathname === '/' &&
          !document.querySelector('.user-message, #response-content-container') &&
          button && !button.disabled) button.click();
    },350);
    return true;
  })()'''
      : '''(() => {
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
