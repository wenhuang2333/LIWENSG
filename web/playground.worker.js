// LIWENSG Playground worker: all parsing, matching and rewriting happens here,
// isolating a runaway fixpoint or a very large file from the UI thread.
import * as wasm from "./pkg/liwensg_wasm.js";

function call(op, payload) {
  const request = JSON.stringify(payload);
  switch (op) {
    case "search":
      return wasm.abi_search(request);
    case "rewrite":
      return wasm.abi_rewrite(request);
    case "dump":
      return wasm.abi_dump_cst(request);
    case "languages":
      return wasm.abi_list_languages();
    case "presets":
      return wasm.abi_list_presets();
    default:
      return JSON.stringify({
        ok: false,
        error: { code: "UNKNOWN_OP", message: `unknown op ${op}` },
        elapsed_ms: 0,
      });
  }
}

self.onmessage = (event) => {
  const { reqId, op, payload } = event.data || {};
  try {
    const raw = call(op, payload);
    const parsed = JSON.parse(raw);
    self.postMessage({ reqId, op, ...parsed });
  } catch (error) {
    self.postMessage({
      reqId,
      op,
      ok: false,
      error: {
        code: "WORKER_EXCEPTION",
        message: error && error.message ? error.message : String(error),
      },
      elapsed_ms: 0,
    });
  }
};
