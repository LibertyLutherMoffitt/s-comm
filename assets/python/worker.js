// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Runs one program in the web version, for run_web.dart. The program
// is WebAssembly and only gets what is given to it here: files in this
// worker's memory, the time, and the functions of s_comm.c. It can't get at
// JavaScript, so not at the page, its storage or the network either.

import {
  Directory,
  File,
  OpenFile,
  PreopenDirectory,
  WASI,
  WASIProcExit,
} from './browser_wasi_shim/index.js';

// Newer browsers can pause a program while it waits. In others it can't ask
// for input, and sleeping keeps the processor busy.
const canPause = 'Suspending' in WebAssembly && 'promising' in WebAssembly;

const outputLimit = 100 * 1024 * 1024;

async function load(name) {
  const response = await fetch(new URL(name, import.meta.url));
  if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
  const bytes = await response.arrayBuffer();
  const start = new Uint8Array(bytes, 0, 2);
  // Some servers have the browser unpack it already.
  if (start[0] !== 0x1f || start[1] !== 0x8b) return bytes;
  const stream = new Blob([bytes])
    .stream()
    .pipeThrough(new DecompressionStream('gzip'));
  return new Response(stream).arrayBuffer();
}

/** Puts files like `lib/a.py` into folders. */
function folderOf(files, folders) {
  const root = new Map();
  const open = (parts) => {
    let folder = root;
    for (const part of parts) {
      if (!(folder.get(part) instanceof Directory)) {
        folder.set(part, new Directory(new Map()));
      }
      folder = folder.get(part).contents;
    }
    return folder;
  };
  for (const name of folders) open(name.split('/'));
  for (const [name, text] of files) {
    const parts = name.split('/');
    open(parts.slice(0, -1)).set(
      parts.at(-1),
      new File(new TextEncoder().encode(text)),
    );
  }
  return root;
}

function namesIn(folder, prefix = '') {
  return [...folder].flatMap(([name, entry]) =>
    entry instanceof Directory
      ? namesIn(entry.contents, `${prefix}${name}/`)
      : [prefix + name],
  );
}

let onInput;
const input = [];

async function run({
  name,
  libraryName,
  module,
  library,
  files,
  folders,
  program,
  environment,
  filesLimit,
}) {
  if (!module) {
    const [wasm, zip] = await Promise.all([
      load(`../${name}/${name}.wasm.gz`),
      libraryName && load(`../${name}/${libraryName}.gz`),
    ]);
    module = await WebAssembly.compile(wasm);
    library = zip;
    // For the next program, which gets a worker of its own.
    postMessage({ type: 'loaded', module, library });
  }

  const root = folderOf(files, folders);
  const lib = new Map(
    libraryName
      ? [[libraryName, new File(library, { readonly: true })]]
      : [],
  );
  // What goes here comes to the functions below instead. Python must not take
  // these for a terminal, or it prints questions as if they were errors.
  const none = () => new OpenFile(new File([]));
  const wasi = new WASI(
    [name, `/${program}`],
    environment,
    [
      none(),
      none(),
      none(),
      new PreopenDirectory('/', root),
      new PreopenDirectory(`/${name}`, new Map([['lib', new Directory(lib)]])),
    ],
    { debug: false },
  );

  // Each print is shown right away, unless there are very many of them.
  let pending = [];
  let printed = 0;
  let period = 0;
  let inPeriod = 0;
  const flush = () => {
    if (pending.length) postMessage({ type: 'output', parts: pending });
    pending = [];
  };
  const memory = (start, size) =>
    new Uint8Array(wasi.inst.exports.memory.buffer, start >>> 0, size >>> 0);
  let written = 0;

  const functions = {
    write(isError, start, size) {
      const data = memory(start, size).slice();
      printed += data.length;
      if (printed > outputLimit) {
        flush();
        throw new Error('It was stopped because it printed too much.');
      }
      const last = pending.at(-1);
      if (last && last.isError === !!isError) last.data.push(data);
      else pending.push({ isError: !!isError, data: [data] });
      const now = Math.floor(performance.now() / 100);
      if (now !== period) {
        period = now;
        inPeriod = 0;
      }
      if (inPeriod++ < 50) flush();
    },
    read(start, size) {
      const take = () => {
        const n = Math.min(size, input.length);
        memory(start, n).set(input.splice(0, n));
        return n;
      };
      flush();
      if (input.length) return take();
      if (!canPause) {
        postMessage({ type: 'noInput' });
        return 0;
      }
      postMessage({ type: 'wantsInput' });
      return new Promise((resolve) => {
        onInput = () => resolve(take());
      });
    },
    sleep(nanoseconds) {
      flush();
      const time = Number(BigInt.asUintN(64, nanoseconds)) / 1e6;
      const end = performance.now() + time;
      if (canPause) {
        // Longer timers go off at once.
        return new Promise((done) => setTimeout(done, Math.min(time, 2 ** 31 - 1)));
      }
      while (performance.now() < end) {}
    },
    reserve(size) {
      const bytes = BigInt.asUintN(64, size);
      if (bytes > BigInt(filesLimit - written)) return 0;
      written += Number(bytes);
      return 1;
    },
  };
  if (canPause) {
    functions.read = new WebAssembly.Suspending(functions.read);
    functions.sleep = new WebAssembly.Suspending(functions.sleep);
  }

  const instance = await WebAssembly.instantiate(module, {
    wasi_snapshot_preview1: wasi.wasiImport,
    s_comm: functions,
  });
  wasi.inst = instance;
  postMessage({ type: 'started' });
  let code = 0;
  try {
    const main = instance.exports._start;
    await (canPause ? WebAssembly.promising(main) : main)();
  } catch (e) {
    if (!(e instanceof WASIProcExit)) throw e;
    code = e.code;
  }
  flush();
  const given = new Set(files.map(([name]) => name));
  const newFiles = namesIn(root).filter((name) => !given.has(name));
  postMessage({ type: 'ended', code, newFiles });
}

onmessage = ({ data }) => {
  if (data.type === 'input') {
    input.push(...data.bytes);
    onInput?.();
    onInput = undefined;
    return;
  }
  run(data).catch((e) =>
    postMessage({ type: 'failed', message: `${e?.message ?? e}` }),
  );
};
