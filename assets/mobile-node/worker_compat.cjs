'use strict';

const path = require('node:path');
const { fileURLToPath } = require('node:url');

const errorNames = new Set([
  'Error', 'TypeError', 'ReferenceError', 'SyntaxError', 'RangeError',
  'URIError', 'EvalError', 'AggregateError',
]);
const errorCodes = new Set([
  'ERR_MODULE_NOT_FOUND', 'MODULE_NOT_FOUND', 'ERR_UNKNOWN_FILE_EXTENSION',
  'ERR_UNSUPPORTED_DIR_IMPORT', 'ERR_REQUIRE_ESM', 'ERR_INVALID_MODULE_SPECIFIER',
  'ERR_INVALID_PACKAGE_CONFIG', 'ERR_INVALID_PACKAGE_TARGET',
  'ERR_PACKAGE_PATH_NOT_EXPORTED', 'ERR_DLOPEN_FAILED', 'ERR_WORKER_INIT_FAILED',
  'ERR_WORKER_UNSUPPORTED_EXTENSION', 'ERR_WORKER_INVALID_EXEC_ARGV',
  'ERR_WORKER_UNSERIALIZABLE_ERROR', 'ENOENT', 'ENOTDIR', 'EACCES', 'EINVAL',
  'EIO', 'EISDIR', 'ECONNRESET', 'ECONNREFUSED', 'ENETUNREACH', 'EHOSTUNREACH',
  'ETIMEDOUT', 'EAI_AGAIN', 'ENOTFOUND',
]);

function supportsUnicodePropertyEscapes() {
  try {
    new RegExp(String.fromCharCode(92) + 'P{ASCII}', 'u');
    return true;
  } catch (_) {
    return false;
  }
}

function rewriteFastUriSource(source) {
  const backslash = String.fromCharCode(92);
  const expression = '/' + backslash + 'P{ASCII}/u.test(resolvedHost)';
  const replacement = '/[^' + backslash + 'x00-' + backslash + 'x7f]/u.test(resolvedHost)';
  const occurrences = source.split(expression).length - 1;
  if (occurrences !== 1) {
    return {
      source,
      status: occurrences === 0 ? 'PATTERN_NOT_FOUND' : 'PATTERN_AMBIGUOUS',
    };
  }
  return { source: source.replace(expression, replacement), status: 'APPLIED' };
}

function isFastUriModule(url, packageRoot) {
  if (typeof url !== 'string' || !url.startsWith('file:') ||
      typeof packageRoot !== 'string') return false;
  let filename;
  let root;
  try {
    filename = path.resolve(fileURLToPath(url));
    root = path.resolve(packageRoot);
  } catch (_) {
    return false;
  }
  const relative = path.relative(root, filename);
  if (!relative || relative === '..' || relative.startsWith('..' + path.sep) ||
      path.isAbsolute(relative)) return false;
  const suffix = path.join('node_modules', 'fast-uri', 'index.js');
  return relative === suffix || relative.endsWith(path.sep + suffix);
}

function compatibilityCode(state) {
  return 'MCP_WORKER_COMPAT_REGEX_PROPERTY_ESCAPES_' +
    state.regexPropertyEscapes + '_FAST_URI_FALLBACK_' + state.fastUriFallback;
}

function installFastUriCompatibility({
  packageRoot,
  parentPort,
  moduleApi = require('node:module'),
  regexPropertyEscapes = supportsUnicodePropertyEscapes(),
}) {
  const state = {
    regexPropertyEscapes: regexPropertyEscapes ? 'SUPPORTED' : 'UNSUPPORTED',
    fastUriFallback: regexPropertyEscapes ? 'NOT_NEEDED' : 'HOOK_UNAVAILABLE',
  };
  const report = () => parentPort?.postMessage({
    type: 'compatibility',
    value: compatibilityCode(state),
  });
  report();
  if (regexPropertyEscapes || typeof moduleApi.registerHooks !== 'function') return state;

  state.fastUriFallback = 'PENDING';
  try {
    moduleApi.registerHooks({
      load(url, context, nextLoad) {
        const loaded = nextLoad(url, context);
        if (!isFastUriModule(url, packageRoot)) return loaded;
        let source;
        if (typeof loaded.source === 'string') source = loaded.source;
        else if (loaded.source instanceof Uint8Array) {
          source = Buffer.from(loaded.source).toString('utf8');
        }
        if (source === undefined) {
          state.fastUriFallback = 'SOURCE_UNAVAILABLE';
          report();
          return loaded;
        }
        const transformed = rewriteFastUriSource(source);
        state.fastUriFallback = transformed.status;
        report();
        return transformed.status === 'APPLIED'
          ? { ...loaded, source: transformed.source }
          : loaded;
      },
    });
    report();
  } catch (_) {
    state.fastUriFallback = 'HOOK_UNAVAILABLE';
    report();
  }
  return state;
}

function classifyConsoleError(values, state) {
  const error = values.find(value => value && typeof value === 'object' &&
    typeof value.name === 'string' && typeof value.message === 'string');
  const code = typeof error?.code === 'string' && errorCodes.has(error.code)
    ? error.code : null;
  const text = values.filter(value => typeof value === 'string')
    .concat(typeof error?.message === 'string' ? [error.message] : [])
    .join(' ').toLowerCase();
  let reason = 'CONSOLE_ERROR';
  if (code === 'ERR_MODULE_NOT_FOUND' || code === 'MODULE_NOT_FOUND' ||
      /cannot find (?:package|module)/.test(text)) reason = 'MODULE_NOT_FOUND';
  else if (error?.name === 'SyntaxError' &&
      /regular expression|unicode property|invalid escape/.test(text)) reason = 'REGEX_SYNTAX';
  else if (['ERR_UNKNOWN_FILE_EXTENSION', 'ERR_UNSUPPORTED_DIR_IMPORT',
    'ERR_REQUIRE_ESM', 'ERR_INVALID_MODULE_SPECIFIER'].includes(code) ||
      /outside a module|unknown file extension|directory import/.test(text)) reason = 'MODULE_FORMAT';
  else if (['ERR_INVALID_PACKAGE_CONFIG', 'ERR_INVALID_PACKAGE_TARGET',
    'ERR_PACKAGE_PATH_NOT_EXPORTED'].includes(code) || /invalid package/.test(text)) reason = 'PACKAGE_CONFIG';
  else if (code === 'ERR_DLOPEN_FAILED' || /native addon|shared object/.test(text)) reason = 'NATIVE_ADDON';
  else if (code === 'EACCES') reason = 'PERMISSION';
  else if (code === 'ENOENT' || code === 'ENOTDIR') reason = 'FILE_NOT_FOUND';
  else if (['ECONNRESET', 'ECONNREFUSED', 'ENETUNREACH', 'EHOSTUNREACH',
    'ETIMEDOUT', 'EAI_AGAIN', 'ENOTFOUND'].includes(code)) reason = 'NETWORK';
  else if (typeof code === 'string' && code.startsWith('ERR_WORKER_')) reason = 'WORKER_STARTUP';
  const name = errorNames.has(error?.name) ? error.name.toUpperCase() : 'ERROR';
  const safeCode = code ? '_' + code.replace(/[^A-Z0-9]/g, '_') : '';
  const features = state ? '_REGEX_PROPERTY_ESCAPES_' + state.regexPropertyEscapes + '_FAST_URI_FALLBACK_' +
    state.fastUriFallback : '';
  return 'MCP_WORKER_DIAGNOSTIC_' + reason + '_' + name + safeCode + features;
}

module.exports = {
  classifyConsoleError,
  compatibilityCode,
  installFastUriCompatibility,
  isFastUriModule,
  rewriteFastUriSource,
  supportsUnicodePropertyEscapes,
};
