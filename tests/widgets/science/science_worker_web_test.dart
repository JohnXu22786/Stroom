@TestOn('browser')
library;

import 'dart:js_interop';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/science/science_worker_web.dart' as worker;
import 'package:web/web.dart' as web;

void main() {
  test('serializes data across a reused and disposable science frame',
      () async {
    const selector = r'iframe[src$="/science/render.html"]';
    addTearDown(worker.reset);
    final failed = worker.render('smiles', 'CCO', false);
    final broken =
        web.document.querySelector(selector) as web.HTMLIFrameElement;
    broken.srcdoc = '<!doctype html><p>missing</p>'.toJS;
    await expectLater(failed, throwsA(isA<StateError>()));
    expect(web.document.querySelector(selector), isNull);
    final loading = worker.render('smiles', 'CCO', false);
    final frame = web.document.querySelector(selector) as web.HTMLIFrameElement;
    // flutter test serves a test launcher for every .html URL. Exercise the
    // Dart bridge against a real second JS realm with a tiny responder here.
    // tools/science/browser_test.py runs the shipped document and engines.
    frame.srcdoc = '''<!doctype html><script>
      window.renderScience = async ({language, source, dark}) => source === 'C C' ? {unsupported:true} : ({
        svg: language + ":" + source,
        png: dark ? "dark" : "light"
      });
    </script>'''
        .toJS;
    expect(await loading, {'svg': 'smiles:CCO', 'png': 'light'});
    expect(await worker.render('smiles', 'C C', false), {'unsupported': true});
    expect(await worker.render('mermaid', 'graph TD\nA-->B', true),
        {'svg': 'mermaid:graph TD\nA-->B', 'png': 'dark'});
    expect(web.document.querySelectorAll(selector).length, 1);
    expect(web.document.querySelector(selector), same(frame));
    worker.reset();
    expect(web.document.querySelector(selector), isNull);
  });
}
