@TestOn('browser')
library;

import 'dart:js_interop';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/widgets/science/science_renderer.dart';
import 'package:stroom/widgets/science/science_worker_web.dart' as worker;
import 'package:stroom/widgets/science/science_cache.dart';
import 'package:stroom/widgets/science/science_cache_native.dart'
    if (dart.library.js_interop) 'package:stroom/widgets/science/science_cache_web.dart';
import 'package:web/web.dart' as web;

void main() {
  test('default web cache revision matches renderer output settings', () {
    expect(
        ScienceCache(store: ScienceStore('stroom-science-web-test')).revision,
        'science-v1-1600');
  });

  test('IndexedDB survives restart and evicts the deleted conversation',
      () async {
    var calls = 0;
    ScienceRenderer restart() => ScienceRenderer((_) async {
          calls++;
          return {'svg': '<svg viewBox="0 0 3 3"></svg>'};
        }, disk: ScienceCache(store: ScienceStore('stroom-science-web-test')));
    const job = (source: 'CCO', language: 'smiles', dark: false);
    final first = restart();
    await first.forget();
    addTearDown(() => first.forget());
    await first.render(job, conversation: 'one');
    await restart().render(job, conversation: 'one');
    expect(calls, 1);
    await first.forget({'one'});
    await restart().render(job, conversation: 'one');
    expect(calls, 2);
  });

  test('can render from the preloaded frame while offline', () async {
    final frame = web.HTMLIFrameElement()
      ..id = 'stroom-science'
      ..srcdoc = '''<!doctype html><script>
      let count = 0;
      window.resetScience = () => count++;
      window.renderScience = async ({source}) => ({svg: source, png: "cached" + count});
    </script>'''
          .toJS;
    addTearDown(() => frame.remove());
    addTearDown(worker.reset);
    final ready = frame.onLoad.first;
    web.document.body!.append(frame);
    await ready;
    expect(await worker.render('smiles', 'CCO', false),
        {'svg': 'CCO', 'png': 'cached0'});
    worker.reset();
    expect(web.document.getElementById(frame.id), same(frame));
    expect(await worker.render('smiles', 'CC', true),
        {'svg': 'CC', 'png': 'cached1'});
    expect(web.document.getElementById(frame.id), same(frame));
  });

  test('replaces an inaccessible preload on retry', () async {
    final broken = web.HTMLIFrameElement()
      ..id = 'stroom-science'
      ..setAttribute('sandbox', '')
      ..srcdoc = '<!doctype html><p>offline</p>'.toJS;
    addTearDown(() => broken.remove());
    addTearDown(worker.reset);
    final ready = broken.onLoad.first;
    web.document.body!.append(broken);
    await ready;
    expect(broken.contentDocument, isNull);
    await expectLater(
      worker
          .render('tikz', 'triangle', false)
          .timeout(const Duration(seconds: 2)),
      throwsA(isA<StateError>()),
    );
    expect(web.document.getElementById(broken.id), isNull);
    final retry = worker.render('tikz', 'triangle', false);
    final fresh =
        web.document.querySelector(r'iframe[src$="/science/render.html"]')
            as web.HTMLIFrameElement;
    addTearDown(() => fresh.remove());
    fresh.srcdoc = '''<!doctype html><script>
      const preloaded = window.name === "stroom-science";
      let count = 0;
      if (preloaded) window.resetScience = () => count++;
      window.renderScience = async () => ({svg: "new", png: preloaded ? "cached" + count : "missing"});
    </script>'''
        .toJS;
    expect(await retry, {'svg': 'new', 'png': 'cached0'});
    worker.reset();
    expect(web.document.getElementById(broken.id), same(fresh));
    expect(await worker.render('smiles', 'CC', true),
        {'svg': 'new', 'png': 'cached1'});
  });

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
    expect(await worker.render('tikz', 'triangle', true),
        {'svg': 'tikz:triangle', 'png': 'dark'});
    expect(web.document.querySelectorAll(selector).length, 1);
    expect(web.document.querySelector(selector), same(frame));
    worker.reset();
    expect(web.document.querySelector(selector), isNull);
  });
}
