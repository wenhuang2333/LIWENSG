#!/usr/bin/env bash
# Build the LIWENSG Playground: compile the js/wasm-gc bridge and copy the ESM
# artifact into web/pkg/ so the folder can be served statically (GitHub Pages).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="${HOME}/.moon/bin:${PATH}"

echo "==> moon build wasm_bridge (js, release)"
moon -C "${ROOT}/modules/wasm_bridge" build --target js --release

ARTIFACT="${ROOT}/_build/js/release/build/zhanshishan/liwensg_wasm/liwensg_wasm.js"
if [[ ! -f "${ARTIFACT}" ]]; then
  echo "error: expected JS artifact not found: ${ARTIFACT}" >&2
  exit 1
fi

mkdir -p "${ROOT}/web/pkg"
cp "${ARTIFACT}" "${ROOT}/web/pkg/liwensg_wasm.js"

echo "==> wrote ${ROOT}/web/pkg/liwensg_wasm.js ($(wc -c < "${ROOT}/web/pkg/liwensg_wasm.js" | tr -d ' ') bytes)"
echo "==> serve the static playground with:"
echo "    python3 -m http.server 8080 --directory ${ROOT}/web"
