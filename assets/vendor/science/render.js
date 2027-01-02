"use strict";

const libraries = new Map();

const prefetched = new Map();

async function runLibrary(path) {
  // A prefetch can fail independently of the subsequent drawing request.
  const blob = await prefetched.get(path);
  const url = blob ? URL.createObjectURL(blob) : null;
  try {
    await new Promise((resolve, reject) => {
      const script = document.createElement("script");
      script.src = url || path;
      script.onload = resolve;
      script.onerror = () => {
        script.remove();
        reject(Error("Renderer unavailable"));
      };
      document.head.appendChild(script);
    });
    prefetched.delete(path);
  } finally {
    if (url) URL.revokeObjectURL(url);
  }
}

function load(path) {
  if (!libraries.has(path)) {
    libraries.set(path, runLibrary(path).catch(error => {
      libraries.delete(path);
      throw error;
    }));
  }
  return libraries.get(path);
}

async function texWorker() {
  try {
    engine();
    await self.tex.load("memory");
  } catch {
    self.postMessage(null);
    return;
  }
  self.onmessage = async ({data}) => {
    try {
      const result = await self.tex.texify(data.source, {texPackages: data.packages, tikzLibraries: data.libraries});
      if (result.length > 1000000) throw Error();
      self.postMessage(result);
    } catch {
      self.postMessage(null);
    }
  };
  self.postMessage(true);
}

let worker;
let workerUrl;
let cancelCompile;
let idleTimer;
function stopWorker() {
  if (workerUrl) URL.revokeObjectURL(workerUrl);
  workerUrl = null;
  worker?.terminate();
  worker = null;
  clearTimeout(idleTimer);
}

async function compile(source, packages, libraries) {
  const job = busy;
  await Promise.all([load("engine.js"), load("glyphs.js")]);
  if (job !== busy) throw Error("Renderer reset");
  clearTimeout(idleTimer);
  const cold = !worker;
  if (cold) {
    workerUrl = URL.createObjectURL(new Blob([
      engine.toString(), "\n(", texWorker.toString(), ")();"
    ], {type: "text/javascript"}));
    try {
      worker = new Worker(workerUrl);
    } catch (error) {
      stopWorker();
      throw error;
    }
  }
  return new Promise((resolve, reject) => {
    const fail = (reason = "TeX compilation failed") => {
      if (job !== busy) return;
      cancelCompile = null;
      clearTimeout(timer);
      stopWorker();
      reject(Error(reason));
    };
    // On phones, loading the bundled WASM snapshot can take longer than
    // compiling a picture. Only send input once the compiler is ready.
    let timer;
    const finish = data => {
      cancelCompile = null;
      clearTimeout(timer);
      idleTimer = setTimeout(stopWorker, 15000);
      resolve(data);
    };
    const send = () => {
      if (source == null) return finish(true);
      timer = setTimeout(() => fail("TeX timeout"), 8000);
      worker.postMessage({source, packages, libraries});
    };
    cancelCompile = fail;
    worker.onerror = () => fail("TeX worker failed");
    worker.onmessage = ({data}) => {
      if (job !== busy) return;
      if (data === true && workerUrl) {
        URL.revokeObjectURL(workerUrl);
        workerUrl = null;
        clearTimeout(timer);
        send();
        return;
      }
      if (!data) return fail();
      finish(data);
    };
    if (cold) timer = setTimeout(() => fail("TeX startup timeout"), 11000);
    else send();
  });
}

const svgNS = "http://www.w3.org/2000/svg";
const element = name => document.createElementNS(svgNS, name);
class UnsupportedDiagram extends Error {}

function requireValid(value) {
  if (!value) throw new UnsupportedDiagram();
}

// Only drawing and math commands are accepted. No user preamble, macros,
// TeX character escapes, file access, specials, loops or package selection.
const commands = new Set(`
  begin end draw fill filldraw path shade shadedraw clip node coordinate
  addplot addplotthree addlegendentry legend addlegendimage pgfplotsset
  xlabel ylabel axis chemfig ce pu charge setchemfig tdplotsetmaincoords
  frac dfrac tfrac sqrt sum prod int iint oint lim infty binom partial
  cos sin tan log ln exp max min left right overline underline hat vec
  text mathrm mathit mathbf mathcal mathsf mathbb displaystyle textstyle
  alpha beta gamma delta epsilon varepsilon zeta eta theta vartheta iota
  kappa lambda mu nu xi pi rho sigma tau phi varphi chi psi omega
  Gamma Delta Theta Lambda Xi Pi Sigma Phi Psi Omega
  times div pm mp cdot cdots ldots dots le ge leq geq neq approx equiv
  in notin subset subseteq cup cap forall exists to mapsto rightarrow
  leftarrow leftrightarrow Rightarrow Leftarrow Leftrightarrow
  quad qquad sin cos tan color textcolor tiny small large Large bfseries
`.trim().split(/\s+/));

async function drawTex(language, source) {
  source = source.replace(/\\[^\n]|%[^\n]*/g, part => part[0] === "%" ? "" : part).trim();
  requireValid(source.length > 0 && source.length <= 8192 && !/\^\^|[#\x00]|<\/?[a-z]+\s[^>]*>/i.test(source));
  const packages = [];
  const libraries = [];
  // Accept standard wrappers without passing the preamble to the compiler.
  source = source.replace(/^\\documentclass(?:\[[\w, ]+\])?\{(?:standalone|article)\}/, "")
    .replace(/\\usepackage\{(tikz|tikz-3dplot|pgfplots|chemfig|mhchem|amsmath)\}/g,
      (_, name) => { if (name !== "tikz") packages.push(name); return ""; })
    .replace(/\\usetikzlibrary\{([\w., ]+)\}/g, (_, names) => {
      for (const name of names.split(",").map(s => s.trim())) {
        requireValid(/^(3d|arrows|arrows.meta|positioning|calc|shapes.geometric|angles|quotes|patterns)$/.test(name));
        libraries.push(name);
      }
      return "";
    }).trim().replace(/^\\begin\{document\}([\s\S]*)\\end\{document\}$/, "$1").trim();
  requireValid(packages.length <= 5 && libraries.length <= 8);
  for (const [, name] of source.matchAll(/\\([a-zA-Z]+|.)/gs)) {
    requireValid(commands.has(name) || /^[,;:! $%{}|_()[\]\\]$/.test(name));
  }
  for (const [, name] of source.matchAll(/\\(?:begin|end)\s*\{([^}]*)\}/g)) {
    requireValid(/^(tikzpicture|axis|scope|semilogxaxis|semilogyaxis|loglogaxis)$/.test(name));
  }
  for (const [, count] of source.matchAll(/samples(?:\s+y)?\s*=\s*([^,\]]+)/gi)) {
    requireValid(/^\d+\s*$/.test(count) && Number(count) <= 200);
  }
  if (language === "chemfig" && !source.includes("\\chemfig")) source = "\\chemfig{" + source + "}";
  if (language === "mhchem" && !/\\(?:ce|pu)\s*\{/.test(source)) source = "\\ce{" + source + "}";
  if (/\\(?:ce|pu)\s*\{/.test(source)) packages.push("mhchem");
  if (source.includes("\\chemfig")) packages.push("chemfig");
  if (source.includes("\\tdplotsetmaincoords")) packages.push("tikz-3dplot");
  if (language === "pgfplots" || /\\(?:addplot|begin\{\w*axis\})/.test(source)) {
    packages.push("pgfplots");
    if (!/\\begin\{\w*axis\}/.test(source)) source = "\\begin{axis}" + source + "\\end{axis}";
  }
  if (!source.includes("\\begin{tikzpicture}") && !source.includes("\\chemfig")) {
    if (language === "mhchem" || (language === "latex" && !/\\(draw|fill|path|node|begin)\b/.test(source))) {
      source = source.replace(/^\$\$?([\s\S]+?)\$\$?$/, "$1")
        .replace(/^\\[[(]([\s\S]+)\\[\])]$/, "$1");
      source = "\\node {$" + source + "$};";
    }
    source = "\\begin{tikzpicture}" + source + "\\end{tikzpicture}";
  }
  const markup = await compile(source, [...new Set(packages)], libraries.join(","));
  requireValid(/^\s*<svg\b/.test(markup) && !/<!|<\?/.test(markup));
  const root = new DOMParser().parseFromString(markup, "image/svg+xml").documentElement;
  requireValid(root.localName === "svg");
  for (const node of root.querySelectorAll("text")) {
    const family = node.getAttribute("font-family").replace(/\d+$/, "10");
    const [units, paths] = glyphs[family];
    const scale = Number(node.getAttribute("font-size")) / units;
    let x = Number(node.getAttribute("x"));
    const y = Number(node.getAttribute("y"));
    for (const char of node.textContent) {
      const [advance, d] = paths[char.codePointAt(0)];
      const path = element("path");
      path.setAttribute("d", d);
      path.setAttribute("transform", `translate(${x} ${y}) scale(${scale} ${-scale})`);
      path.setAttribute("fill", node.getAttribute("fill") || "black");
      node.before(path);
      x += advance * scale;
    }
    node.remove();
  }
  return root;
}

async function molecule(source, dark) {
  requireValid(source.length <= 256 && /^[\w@+%=#()\[\].:/\\*\-]+$/.test(source));
  requireValid((source.match(/\d/g) || []).length <= 32);
  await load("smiles.min.js");
  const root = element("svg");
  document.body.append(root);
  try {
    let tree;
    try { tree = SmilesDrawer.Parser.parse(source); }
    catch { throw new UnsupportedDiagram(); }
    new SmilesDrawer.SvgDrawer({}).draw(tree, root, dark ? "dark" : "light", false);
    for (const group of root.querySelectorAll("g[style]")) {
      group.setAttribute("transform", getComputedStyle(group).transform);
    }
    for (const node of root.querySelectorAll("text, tspan")) {
      node.setAttribute("font-size", getComputedStyle(node).fontSize);
    }
    return root;
  } finally {
    root.remove();
  }
}


const tags = new Set(("g path line rect polygon polyline circle ellipse text tspan defs " +
  "linearGradient radialGradient stop mask clipPath marker").split(" "));
const attrs = new Set(("id x y x1 x2 y1 y2 cx cy dx dy rx ry r d points transform width height " +
  "fill fill-rule fill-opacity stroke stroke-width stroke-opacity stroke-linecap stroke-linejoin " +
  "stroke-dasharray stroke-miterlimit opacity font-size font-weight text-anchor dominant-baseline " +
  "mask maskUnits clip-path offset stop-color stop-opacity gradientUnits gradientTransform " +
  "marker-start marker-mid marker-end refX refY markerWidth markerHeight markerUnits orient viewBox").split(" "));

function copyChildren(parent, output, invert, depth = 0) {
  requireValid(depth <= 48);
  for (const node of parent.childNodes) {
    if (node.nodeType === 3 && ["text", "tspan"].includes(parent.localName)) {
      output.append(document.createTextNode(node.textContent));
      continue;
    }
    if (!tags.has(node.localName)) continue;
    const child = element(node.localName);
    for (const {name, value} of node.attributes) {
      if (!attrs.has(name)) continue;
      const fragment = /^url\(["']?#[\w.-]+["']?\)$/.test(value);
      if (!fragment && (!/^[\w., ()+%#-]+$/.test(value) || /url\s*\(|NaN|Infinity/i.test(value))) continue;
      child.setAttribute(name, invert && /^(black|#000|#000000)$/i.test(value) ? "#ededed" : value);
    }
    copyChildren(node, child, invert, depth + 1);
    output.append(child);
  }
}

async function exportImage(input, invert) {
  requireValid(input.querySelectorAll("*").length <= 5000);
  const root = element("svg");
  copyChildren(input, root, invert);
  document.body.append(root);
  let bounds;
  try {
    bounds = root.getBBox();
  } finally {
    root.remove();
  }
  const {x, y, width, height} = bounds;
  requireValid(width + height > 0 && width + height <= 16000);
  const w = width + 12, h = height + 12;
  const scale = Math.min(10, 1600 / Math.max(w, h));
  const canvas = document.createElement("canvas");
  canvas.width = Math.ceil(w * scale);
  canvas.height = Math.ceil(h * scale);
  root.setAttribute("viewBox", [x - 6, y - 6, w, h].join(" "));
  root.setAttribute("width", canvas.width);
  root.setAttribute("height", canvas.height);
  const svg = new XMLSerializer().serializeToString(root);
  requireValid(svg.length <= 2000000);
  const url = URL.createObjectURL(new Blob([svg], {type: "image/svg+xml"}));
  try {
    const image = new Image();
    image.src = url;
    await image.decode();
    canvas.getContext("2d").drawImage(image, 0, 0);
    const png = canvas.toDataURL("image/png").split(",")[1];
    return {svg, png};
  } finally {
    URL.revokeObjectURL(url);
  }
}

let busy = false;
window.renderScience = async ({language, source, dark, warm}) => {
  if (warm !== undefined) {
    requireValid(!busy && source === undefined && (warm === "smiles" || warm === "tex"));
    const token = busy = Symbol();
    try {
      if (warm === "smiles") await load("smiles.min.js");
      else await compile(null);
      return true;
    } finally {
      if (busy === token) busy = false;
    }
  }
  requireValid(!busy && typeof dark === "boolean" && typeof source === "string" &&
    source.length <= 8192 && source.trim() &&
    ["smiles", "tikz", "latex", "pgfplots", "mhchem", "chemfig"].includes(language));
  const job = busy = Symbol();
  try {
    source = source.trim();
    if (language === "smiles") return await exportImage(await molecule(source, dark), false);
    return await exportImage(await drawTex(language, source), dark);
  } catch (error) {
    if (error instanceof UnsupportedDiagram) return {unsupported: true};
    throw error;
  } finally {
    if (busy === job) busy = false;
  }
};

// Only the Web shell preloads the local scripts. The compiler and its
// WebAssembly memory are still created on demand and released when idle.
if (window.name === "stroom-science") {
  // A timeout must not discard the scripts when the page is offline.
  window.resetScience = () => {
    cancelCompile?.();
    stopWorker();
    busy = false;
  };
  // Store bytes only. No script runs, worker starts or WASM heap is
  // allocated until its own language appears in a message.
  for (const path of ["smiles.min.js", "engine.js", "glyphs.js"]) {
    prefetched.set(path, fetch(path, {redirect: "error"}).then(async response => {
      if (!response.ok) return null;
      return new Blob([await response.arrayBuffer()], {type: "text/javascript"});
    }).catch(() => null));
  }
  window.scienceReady = Promise.all(prefetched.values()).then(() => undefined);
}
