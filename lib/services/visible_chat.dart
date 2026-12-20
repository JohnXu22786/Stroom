import 'dart:convert';

import 'package:dio/dio.dart';

const visibleSites = {
  'chatgpt-web': 'ChatGPT Web',
  'chatgpt-web-codex': 'ChatGPT Web Codex',
  'zai-web': 'Z.ai Web',
  'doubao-web': 'Doubao Web',
  'tinycms-web': 'TinyCMS',
  'maxai': 'MaxAI',
  'deepseek-browser': 'DeepSeek Browser',
  'tencent-aistudio-web': 'Tencent AI Studio',
};

typedef VisibleChat = Future<String?> Function(
  String site,
  String accountId,
  String accountName,
  String prompt,
  CancelToken token,
);
VisibleChat? visibleChat;

class VisibleTurn {
  VisibleTurn(this.prompt, this.id, {this.site = 'chatgpt-web'});
  final String site;
  bool get codex => site == 'chatgpt-web-codex';
  static const sliderCheck = r'''const sliders = [...document.querySelectorAll('[data-model-reasoning-effort-slider] [role="slider"], [role="menu"]:has([data-model-picker-view-toggle]) [role="slider"]')].filter(s => s.getClientRects().length);
    if (sliders.length !== 1) return false;
    const slider = sliders[0];
    const attrs = ['aria-valuemin','aria-valuemax','aria-valuenow'].map(a => slider.getAttribute(a));
    if (attrs.some(v => !v || !Number.isInteger(Number(v)))) return false;
    const [min,max,now] = attrs.map(Number);
    if (![3,5].includes(max-min+1) || now<min || now>max || slider.getAttribute('aria-disabled')==='true') return false;
  ''';
  bool get zai => site == 'zai-web';
  bool get doubao => site == 'doubao-web';
  bool get manual => manualSites.containsKey(site);
  static const manualSites = {
    'tinycms-web': 'https://gov.freegpt.win',
    'maxai': 'https://app.maxai.me',
    'deepseek-browser': 'https://chat.deepseek.com',
    'tencent-aistudio-web': 'https://aistudio.tencent.ai',
  };
  String get origin => manual
      ? manualSites[site]!
      : doubao
      ? 'https://www.doubao.com/chat/'
      : zai
      ? 'https://chat.z.ai'
      : 'https://chatgpt.com';
  String get title => visibleSites[site]!;
  static const _doubaoAnswer = r'''(() => {
    if(location.origin !== 'https://www.doubao.com' || !window.stroomTurn ||
       document.querySelector('[data-testid="chat_input_local_break_button"], [data-testid="message_loading"]')) return null;
    const nodes=[...document.querySelectorAll('[data-message-id]')].filter(n=>!n.parentElement.closest('[data-message-id]'));
    if(nodes.length!==2 || !nodes[1].querySelector('[data-testid="message_action_regenerate"]')) return null;
    const text = n => (n.querySelector('[data-testid="message_text_content"]') || n).innerText;
    return [window.stroomTurn,text(nodes[0]),text(nodes[1])];
  })()''';
  String get sendDraft => '''(() => {
    if (location.origin !== '$origin' || window.stroomEmptyTurn !== ${jsonEncode(id)} ||
        window.stroomTurn !== window.stroomEmptyTurn || window.stroomSent === window.stroomTurn ||
        document.querySelector('[data-message-author-role],[data-message-role]')) return false;
    const box = window.stroomDraft;
    if (!box?.isConnected || !box.getClientRects().length || box.disabled || box.readOnly ||
        (box.value ?? box.innerText) !== ${jsonEncode(prompt)}) return false;
    const form = box.closest('form');
    if (!form || form.querySelector('input[type=password]')) return false;
    const buttons = [...form.querySelectorAll('button')].filter(b =>
      b.getClientRects().length && getComputedStyle(b).visibility === 'visible' &&
      !b.matches(':disabled,[aria-disabled=true]') && b.form === form &&
      ['send','send message','发送','发送消息'].includes((b.getAttribute('aria-label') || b.innerText).trim().toLowerCase()));
    if (buttons.length !== 1) return false;
    window.stroomSent = window.stroomTurn;
    buttons[0].click();
    return true;
  })()''';

  String get readAnswer => answerScript(allowSelection: true);
  String answerScript({required bool allowSelection}) => manual
      ? '''(() => {
    if (location.origin !== '$origin' || window.stroomTurn !== ${jsonEncode(id)}) return null;
    const selection = $allowSelection ? window.getSelection() : null;
    if (selection && !selection.isCollapsed) {
      const editor = 'textarea,input,[contenteditable=true],[contenteditable=plaintext-only]';
      if ([selection.anchorNode,selection.focusNode].some(n => n?.parentElement?.closest(editor))) return null;
      return selection.toString().trim();
    }
    if (window.stroomEmptyTurn !== window.stroomTurn) return null;
    const nodes = document.querySelectorAll('[data-message-author-role],[data-message-role]');
    const role = n => n.dataset.messageAuthorRole || n.dataset.messageRole;
    if (nodes.length !== 2 || role(nodes[0]) !== 'user' || role(nodes[1]) !== 'assistant' ||
        !nodes[0].getClientRects().length || !nodes[1].getClientRects().length ||
        nodes[0].innerText.trim() !== ${jsonEncode(prompt.trim())} ||
        nodes[1].dataset.status !== 'complete' || nodes[1].querySelector('[aria-busy=true]')) return null;
    const blocks = nodes[1].querySelectorAll('[data-message-content],.markdown,.ds-markdown');
    return blocks.length === 1 && blocks[0].getClientRects().length ? blocks[0].innerText.trim() : null;
  })()'''
      : doubao
      ? _doubaoAnswer
      : zai
      ? _zaiAnswer
      : snapshot;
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

  String get _path => doubao ? '/chat/' : '/';
  String get _messages => doubao
      ? '[data-message-id]'
      : '.user-message, #response-content-container';
  String get _input =>
      doubao ? '[data-testid="chat_input_input"]' : '#chat-input';
  String get _send => doubao
      ? '[data-testid="chat_input_send_button"]'
      : '#send-message-button';
  String get fill => manual
      ? '''(() => {
    if (location.origin !== '$origin') return false;
    const editable = node => node instanceof HTMLTextAreaElement || node?.isContentEditable;
    const usable = node => editable(node) && !node.disabled && !node.readOnly &&
      !node.closest('[hidden],[inert],[aria-hidden=true],[aria-disabled=true],[aria-readonly=true]') &&
      node.getClientRects().length && getComputedStyle(node).visibility === 'visible';
    let box = document.activeElement;
    if (box === document.body || box === document.documentElement) {
      const candidates = [...document.querySelectorAll('textarea,[contenteditable=true],[contenteditable=plaintext-only]')]
        .filter(usable);
      if (candidates.length !== 1) return false;
      box = candidates[0];
      const hint = ['placeholder','aria-label','data-placeholder','data-testid','id']
        .map(name => box.getAttribute(name) || '').join(' ');
      if (!/(^|[^a-z])(chat|message|prompt|ask)([^a-z]|\$)|对话|消息|提问|聊天|询问/i.test(hint) ||
          box.closest('form')?.querySelector('input[type=password]')) return false;
      box.focus();
    }
    if (!usable(box) || document.activeElement !== box ||
        (box.value ?? box.innerText).trim()) return false;
    if (!document.execCommand('insertText',false,${jsonEncode(prompt)})) return false;
    window.stroomTurn = ${jsonEncode(id)};
    window.stroomDraft = box;
    window.stroomEmptyTurn = document.querySelector('[data-message-author-role],[data-message-role]') ? null : window.stroomTurn;
    window.getSelection()?.removeAllRanges();
    return true;
  })()'''
      : zai || doubao
      ? '''(() => {
    if (location.origin !== '${Uri.parse(origin).origin}' || location.pathname !== '$_path' ||
        document.querySelector('$_messages')) return false;
    const box = document.querySelector('$_input');
    if (!(box instanceof HTMLTextAreaElement) || box.value.trim()) return false;
    const text = ${jsonEncode(prompt)};
    Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set.call(box, text);
    box.dispatchEvent(new Event('input', {bubbles:true}));
    window.stroomTurn = ${jsonEncode(id)};
    setTimeout(() => {
      const button = document.querySelector('$_send');
      if (box.isConnected && box.value === text && location.pathname === '$_path' &&
          !document.querySelector('$_messages') &&
          button && !button.disabled) button.click();
    },350);
    return true;
  })()'''
      : '''(() => {
    if (location.origin !== 'https://chatgpt.com' || location.pathname !== '/' ||
        document.querySelector('[data-message-author-role]')) return false;
    ${codex ? sliderCheck : ''}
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
    if (manual)
      return data is String &&
              data.trim().isNotEmpty &&
              data.trim() != prompt.trim()
          ? data.trim()
          : null;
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
