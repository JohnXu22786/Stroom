// Minimal in-memory SVG tree for SmilesDrawer and render.js's copyChildren.
// No HTML parser, stylesheet engine, network or filesystem is exposed.
class Element {
  constructor(name) {
    this.localName = name;
    this.childNodes = [];
    this.values = new Map();
    this.style = {};
  }

  get attributes() {
    return Array.from(this.values, ([name, value]) => ({name, value}));
  }

  setAttribute(name, value) { this.values.set(name, String(value)); }
  setAttributeNS(_, name, value) { this.setAttribute(name, value); }
  getAttribute(name) { return this.values.get(name); }

  get firstChild() { return this.childNodes[0]; }
  append(child) { this.childNodes.push(child); }
  appendChild(child) { this.append(child); return child; }
  removeChild(child) { this.childNodes.splice(this.childNodes.indexOf(child), 1); }
  set textContent(text) { this.childNodes = [document.createTextNode(text)]; }
  getContext() { return null; }
}

const element = name => new Element(name);
globalThis.window = globalThis;
globalThis.SVGSVGElement = Element;
globalThis.document = {
  createElement: element,
  createElementNS: (_, name) => element(name),
  createTextNode: text => ({nodeType: 3, textContent: String(text)}),
};

function molecule(source, dark) {
  requireValid(source.length <= 256 && /^[\w@+%=#()\[\].:/\\*\-]+$/.test(source));
  requireValid((source.match(/\d/g) || []).length <= 32);
  let tree;
  try { tree = SmilesDrawer.Parser.parse(source); }
  catch { throw new UnsupportedDiagram(); }
  const root = element("svg");
  new SmilesDrawer.SvgDrawer({}).draw(tree, root, dark ? "dark" : "light", false);

  // Materialize the pinned drawer's CSS before copyChildren discards styles.
  const pending = [root];
  let count = 0;
  while (pending.length) {
    const node = pending.pop();
    if (node.nodeType === 3) continue;
    requireValid(++count <= 5001);
    if (node.localName === "g" && node.getAttribute("style")) {
      const match = /^transform: translateX\(([^)]+)px\) translateY\(([^)]+)px\)$/.exec(node.getAttribute("style"));
      requireValid(match && Number.isFinite(+match[1]) && Number.isFinite(+match[2]));
      node.setAttribute("transform", `translate(${+match[1]} ${+match[2]})`);
    }
    if (node.localName === "text" || node.localName === "tspan") {
      // The .element and .sub classes use 11pt and 3pt respectively.
      node.setAttribute("font-size", node.getAttribute("class") === "sub" ? 4 : 11 * 96 / 72);
    }
    pending.push(...node.childNodes);
  }
  return root;
}
