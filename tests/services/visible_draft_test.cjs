// Run with the Flutter SDK's dart on PATH. No real websites or accounts.
const {execFileSync} = require('node:child_process');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const scripts = JSON.parse(execFileSync('dart', ['tests/services/visible_draft_fixture.dart'], {encoding:'utf8'}));
for (const [origin, source] of Object.entries(scripts)) {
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
        body, activeElement: mode === 'manual' ? box : body,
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
      assert.equal(window.stroomTurn, filled ? 'turn' : undefined);
      assert.deepEqual(writes, filled ? [['insertText', false, 'question']] : []);
    });
  }
}
