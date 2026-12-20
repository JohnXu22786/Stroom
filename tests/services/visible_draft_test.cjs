// Run with the Flutter SDK's dart on PATH. No real websites or accounts.
const {execFileSync} = require('node:child_process');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const scripts = JSON.parse(execFileSync('dart', ['tests/services/visible_draft_fixture.dart'], {encoding:'utf8'}));
for (const [origin, {fill: source, read, send, poll}] of Object.entries(scripts)) {
  for (const mode of ['send','edited','many','foreign','history','disabled','login','detached','other']) {
    test(origin + ' confirm ' + mode, () => {
      let clicks = 0;
      const form = {querySelector:()=>mode === 'login', querySelectorAll:()=>mode === 'many' ? [button,button] : [button]};
      const button = {form, getClientRects:()=>[1], matches:()=>mode === 'disabled',
        getAttribute:()=>mode === 'other' ? 'Save' : '发送', click:()=>clicks++};
      const box = {isConnected:mode !== 'detached', value:mode === 'edited' ? 'changed' : 'question',
        getClientRects:()=>[1], closest:()=>form};
      const context = {window:{stroomDraft:box, stroomEmptyTurn:'turn', stroomTurn:'turn'},
        location:{origin:mode === 'foreign' ? 'https://other.invalid' : origin},
        document:{querySelector:()=>mode === 'history'}, getComputedStyle:()=>({visibility:'visible'})};
      assert.equal(vm.runInNewContext(send, context), mode === 'send');
      assert.equal(vm.runInNewContext(send, context), false);
      assert.equal(clicks, mode === 'send' ? 1 : 0);
    });
  }
  test(origin + ' polling ignores selected text', () => {
    assert.equal(vm.runInNewContext(poll, {location:{origin}, window:{stroomTurn:'turn',
      getSelection:()=>({isCollapsed:false,toString:()=>'unrelated'})}}), null);
  });
  for (const mode of ['complete','streaming','busy','wrong','extra','hidden','history','stale','selected','foreign']) {
    test(origin + ' import ' + mode, () => {
      const visible = () => [1];
      const question = {dataset:{messageRole:'user'}, innerText:mode === 'wrong' ? 'old' : 'question', getClientRects:visible};
      const answer = {
        dataset:{messageRole:'assistant', status:mode === 'streaming' ? 'pending' : 'complete'},
        getClientRects:visible, querySelector:()=>mode === 'busy',
        querySelectorAll:()=>[{innerText:'result', getClientRects:()=>mode === 'hidden' ? [] : [1]}],
      };
      const result = vm.runInNewContext(read, {
        location:{origin:mode === 'foreign' ? 'https://other.invalid' : origin},
        window:{stroomEmptyTurn:mode === 'history' ? null : 'turn', stroomTurn:mode === 'stale' ? 'other' : 'turn',
          getSelection:()=>({isCollapsed:mode !== 'selected', toString:()=>'manual'})},
        document:{querySelectorAll:()=>mode === 'extra' ? [question,answer,answer] : [question,answer]},
      });
      assert.equal(result, mode === 'complete' ? 'result' : mode === 'selected' ? 'manual' : null);
    });
  }
  for (const mode of ['empty','multiple','draft','login','redirected','task','hidden','manual','foreign']) {
    test(origin + ' ' + mode, () => {
      const writes = [];
      class Box {
        value = mode === 'draft' ? 'typed' : '';
        getAttribute() { return mode === 'task' ? 'task' : 'Chat input'; }
        getClientRects() { return mode === 'hidden' ? [] : [1]; }
        closest(sel) { return mode === 'login' && sel === 'form' ? {querySelector:()=>true} : null; }
        focus() { if (mode !== 'redirected') document.activeElement = this; }
      }
      const box = new Box();
      const body = {};
      const document = {
        body, querySelector:()=>null, activeElement: mode === 'manual' ? box : body,
        querySelectorAll: () => mode === 'multiple' ? [box, new Box()] : [box],
        execCommand(...args) { writes.push(args); return true; },
      };
      const window = {getSelection:()=>null};
      const result = vm.runInNewContext(source, {
        location: {origin:mode === 'foreign' ? 'https://other.invalid' : origin},
        HTMLTextAreaElement:Box, document, window, getComputedStyle:()=>({visibility:'visible'}),
      });
      const filled = mode === 'empty' || mode === 'manual';
      assert.equal(result, filled);
      assert.equal(window.stroomEmptyTurn, filled ? 'turn' : undefined);
      assert.equal(window.stroomTurn, filled ? 'turn' : undefined);
      assert.deepEqual(writes, filled ? [['insertText', false, 'question']] : []);
    });
  }
}
