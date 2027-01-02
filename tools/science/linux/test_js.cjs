// Run with node tools/science/linux/test_js.cjs <build>/science/worker.js
// Exercise the generated worker with its actual vendor scripts. Stub only
// native geometry and the compiler output to test their boundary conditions.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const test = require("node:test");

function worker(bounds = [-45, -17, 200, 10]) {
  const context = vm.createContext({
    svgBounds(svg) {
      assert.doesNotMatch(svg, /script|https:|onload|foreignObject|javascript:/i);
      return bounds;
    },
  });
  vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), context);
  return context;
}

const draw = (context, language, source, dark = false) =>
  context.render(JSON.stringify({language, source, dark}));

test("invalid requests are rejected before loading TeX", async () => {
  const context = worker();
  for (const line of ["{", "null", "{}", '{"warm":"other"}', '{"warm":"tex","source":"x"}']) {
    assert.equal((await context.render(line)).unsupported, true);
  }
  for (const args of [
    ["latex", "x", 1], ["latex", "x".repeat(8193)], ["other", "x"],
    ["tikz", "\\input{file}"], ["latex", "\\special{html:test}"],
    ["pgfplots", "\\addplot[samples=201]{x};"], ["tikz", "\\usetikzlibrary{unknown}"],
    ["smiles", "C("], ["smiles", "C C"], ["smiles", "C".repeat(257)],
    ["smiles", "1".repeat(33)],
  ]) {
    assert.equal((await draw(context, ...args)).unsupported, true);
  }
  assert.equal(context.tex, undefined);
});

test("SMILES keeps gradient colours, atom labels and bond geometry without TeX", async () => {
  const context = worker();
  assert.equal(await context.render('{"warm":"smiles"}'), true);
  for (const dark of [false, true]) {
    const {svg} = await draw(context, "smiles", "CC(=O)Oc1ccccc1C(=O)O", dark);
    assert.equal(svg.match(/<line /g).length, 15);
    assert.match(svg, /<radialGradient /);
    assert.match(svg, /stop-color="#e74c3c"/);
    assert.match(svg, dark ? /stop-color="#ffffff"/ : /stop-color="#222222"/);
    assert.match(svg, /<g transform="translate\(/);
    assert.match(svg, /font-size="14\.66[^"]*">O<\/tspan>/);
    assert.doesNotMatch(svg, /<style| style=/);
  }
  assert.equal(context.tex, undefined);
});

test("TeX wraps the source, outlines text, sanitizes before measuring and fits ink", async () => {
  const context = worker();
  let loads = 0;
  context.tex = {
    load: async mode => { assert.equal(mode, "memory"); loads++; },
    texify: async (source, options) => {
      assert.equal(source, "\\begin{tikzpicture}\\node {$x$};\\end{tikzpicture}");
      assert.equal(options.tikzLibraries, "calc");
      return '<svg><script/><foreignObject/><g onload="alert(1)" stroke="#000">' +
        '<path fill="url(https://example.invalid)" d="M0 0L1 1"/>' +
        '<text font-family="cmr10" font-size="10" x="5" y="3">&#xF021;</text></g></svg>';
    },
  };
  assert.equal(await context.render('{"warm":"tex"}'), true);
  const {svg} = await draw(context, "latex", "\\usetikzlibrary{calc}$x$ % comment", true);
  assert.equal(loads, 2);
  assert.match(svg, /viewBox="-51 -23 212 22"/);
  assert.match(svg, /width="1600" height="167"/);
  assert.match(svg, /stroke="#ededed"/);
  assert.match(svg, /transform="translate\(5 3\) scale\(0.01 -0.01\)" fill="#ededed"/);
  assert.doesNotMatch(svg, /<text|onload|https:|script|foreignObject/);
});

test("invalid compiler markup and excessive geometry fail closed", async () => {
  const context = worker([0, 0, 16000, 1]);
  for (const markup of [
    "<svg><g></svg>", "<svg><!DOCTYPE svg></svg>", "<svg/><svg/>",
    "<svg>" + "<g/>".repeat(5001) + "</svg>",
    "<svg>" + "<g>".repeat(50) + "</g>".repeat(50) + "</svg>",
    "<svg>" + " ".repeat(1000000) + "</svg>",
    '<svg><path d="M0 0L1 1"/></svg>',
  ]) {
    context.tex = {load() {}, texify: () => markup};
    assert.equal((await draw(context, "latex", "x")).unsupported, true);
  }
});
