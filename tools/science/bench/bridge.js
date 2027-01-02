// Adapter for the pinned worker, single-threaded and limited to trusted fixtures.
const self = globalThis;
const setTimeout = callback => Promise.resolve().then(callback);
const clearTimeout = () => {};
var library;
const WebAssembly = {
  compile: module => module,
  Memory: class {
    constructor() { this.buffer = instanceMemory(); }
  },
  instantiate(module, imports) {
    library = imports.library;
    const exports = {};
    for (const name of ["main", "asyncify_start_unwind", "asyncify_stop_unwind",
                       "asyncify_start_rewind", "asyncify_stop_rewind"]) {
      exports[name] = (arg = 0) => invoke(name, arg);
    }
    return {exports};
  },
};

// Match drawTex's outlined glyphs without a DOM. This only handles the exact
// text emitted by the pinned DVI converter and is not a sanitizer.
function outline(match, attributes, text) {
  const values = Object.fromEntries(Array.from(attributes.matchAll(/([\w-]+)="([^"]*)"/g),
                                               m => [m[1], m[2]]));
  const [units, paths] = glyphs[values["font-family"].replace(/\d+$/, "10")];
  const scale = Number(values["font-size"]) / units;
  let x = Number(values.x);
  text = text.replace(/&#x([0-9a-f]+);/gi, (_, hex) => String.fromCodePoint(parseInt(hex, 16)));
  return Array.from(text, char => {
    const [advance, d] = paths[char.codePointAt(0)];
    const transform = `translate(${x} ${Number(values.y)}) scale(${scale} ${-scale})`;
    x += advance * scale;
    return `<path d="${d}" transform="${transform}" fill="${values.fill || "black"}"/>`;
  }).join("");
}

engine();
async function render(line) {
  const {source, options} = JSON.parse(line);
  await tex.load("memory");
  const svg = await tex.texify(source, options);
  return JSON.stringify(svg.replace(/<text\b([^>]*)>([^<]*)<\/text>/g, outline));
}
