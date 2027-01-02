// QuickJS runs one job at a time. Only the pinned TeX module is available.
const self = globalThis;
const setTimeout = callback => Promise.resolve().then(callback);
const clearTimeout = () => {};
var library; // WAMR callbacks look this up on the global object.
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

async function loadTex() {
  if (!self.tex) engine();
  await self.tex.load("memory");
}

async function compile(source, texPackages, tikzLibraries) {
  await loadTex();
  const markup = await self.tex.texify(source, {texPackages, tikzLibraries});
  requireValid(markup.length <= 1000000);
  return markup;
}

// Parse only the pinned DVI converter's double-quoted SVG subset. Never
// splice the original markup into the result. The shared browser allowlist
// is applied to the tree after text has been converted to glyph outlines.
function parseDrawing(markup) {
  const container = element(null);
  const stack = [container];
  const token = /\s*<(\/?)([\w-]+)/y;
  const attr = /\s+([\w:-]+)\s*=\s*"([^"<]*)"/y;
  const end = /\s*(\/?)>/y;
  const text = /([^<]*)<\/text>/y;
  let pos = 0, count = 0, pathLength = 0;
  markup = markup.trim();
  while (pos < markup.length) {
    token.lastIndex = pos;
    const start = token.exec(markup);
    requireValid(start);
    const [, closing, name] = start;
    pos = token.lastIndex;
    if (closing) {
      requireValid(markup[pos++] === ">" && stack.length > 1 && stack.pop().localName === name);
      continue;
    }
    requireValid(++count <= 5001 && stack.length <= 50);
    const node = element(name);
    attr.lastIndex = pos;
    let pair;
    while ((pair = attr.exec(markup))) {
      requireValid(!node.values.has(pair[1]));
      node.setAttribute(pair[1], pair[2]);
      pos = attr.lastIndex;
    }
    end.lastIndex = pos;
    const finish = end.exec(markup);
    requireValid(finish);
    pos = end.lastIndex;
    const parent = stack[stack.length - 1];
    if (name !== "text") {
      parent.append(node);
      if (!finish[1]) stack.push(node);
      continue;
    }

    text.lastIndex = pos;
    const content = text.exec(markup);
    requireValid(content && !finish[1]);
    pos = text.lastIndex;
    const family = node.getAttribute("font-family")?.replace(/\d+$/, "10");
    requireValid(Object.hasOwn(glyphs, family));
    const [units, paths] = glyphs[family];
    const scale = Number(node.getAttribute("font-size")) / units;
    let x = Number(node.getAttribute("x"));
    const y = Number(node.getAttribute("y"));
    requireValid([scale, x, y].every(Number.isFinite) && scale > 0);
    const chars = content[1].replace(/&#x([0-9a-f]+);/gi, (_, hex) => String.fromCodePoint(parseInt(hex, 16)));
    count--;
    for (const char of chars) {
      const glyph = paths[char.codePointAt(0)];
      requireValid(glyph && ++count <= 5001 && (pathLength += glyph[1].length) <= 2000000);
      const [advance, d] = glyph;
      const path = element("path");
      path.setAttribute("d", d);
      path.setAttribute("transform", `translate(${x} ${y}) scale(${scale} ${-scale})`);
      path.setAttribute("fill", node.getAttribute("fill") || "black");
      parent.append(path);
      x += advance * scale;
    }
  }
  requireValid(stack.length === 1 && container.childNodes.length === 1 && container.firstChild.localName === "svg");
  return container.firstChild;
}

function escapeXml(text) {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function serialize(node) {
  if (node.nodeType === 3) return escapeXml(node.textContent);
  let result = "<" + node.localName;
  for (const [name, value] of node.values) result += ` ${name}="${escapeXml(value)}"`;
  if (!node.childNodes.length) return result + "/>";
  return result + ">" + node.childNodes.map(serialize).join("") + `</${node.localName}>`;
}

function exportImage(input, invert) {
  const root = element("svg");
  copyChildren(input, root, invert);
  root.setAttribute("xmlns", "http://www.w3.org/2000/svg");
  // DVI paper sizes can exclude translated paths. Measure the sanitized
  // ink with the same backend that will render the final image.
  root.setAttribute("width", 1600);
  root.setAttribute("height", 1600);
  const drawing = serialize(root);
  requireValid(drawing.length <= 2000000);
  const [x, y, width, height] = svgBounds(drawing);
  requireValid([x, y, width, height].every(Number.isFinite) && width >= 0 && height >= 0 &&
    width + height > 0 && width + height <= 16000);
  const w = width + 12, h = height + 12;
  const scale = Math.min(10, 1600 / Math.max(w, h));
  root.setAttribute("viewBox", [x - 6, y - 6, w, h].join(" "));
  root.setAttribute("width", Math.min(1600, Math.ceil(w * scale)));
  root.setAttribute("height", Math.min(1600, Math.ceil(h * scale)));
  const svg = serialize(root);
  requireValid(svg.length <= 2000000);
  return {svg};
}

async function render(line) {
  let request;
  try { request = JSON.parse(line); }
  catch { return {unsupported: true}; }
  try {
    requireValid(request && typeof request === "object");
    let {language, source, dark, warm} = request;
    if (warm !== undefined) {
      requireValid(source === undefined && (warm === "smiles" || warm === "tex"));
      if (warm === "tex") await loadTex();
      return true;
    }
    requireValid(typeof dark === "boolean" && typeof source === "string" && source.length <= 8192 &&
      source.trim() && ["smiles", "tikz", "latex", "pgfplots", "mhchem", "chemfig"].includes(language));
    source = source.trim();
    if (language === "smiles") return exportImage(molecule(source, dark), false);
    return exportImage(parseDrawing(await drawTex(language, source)), dark);
  } catch (error) {
    if (error instanceof UnsupportedDiagram) return {unsupported: true};
    throw error;
  } finally {
    library = undefined;
  }
}
