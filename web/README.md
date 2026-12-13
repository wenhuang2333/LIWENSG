# LIWENSG Playground

100 % static, zero-build Playground. Everything runs locally through the
`modules/wasm_bridge` JS artifact (`pkg/liwensg_wasm.js`); no npm, no bundler,
no network calls.

## Serve

```bash
./scripts/build_web.sh
python3 -m http.server 8080 --directory web
# then open http://localhost:8080/
```

`scripts/build_web.sh` rebuilds `modules/wasm_bridge` for `js --release` and
copies the ESM artifact into `web/pkg/liwensg_wasm.js`.

## Layout

- `index.html` — 3-pane shell, preset bar, language picker, theme/reset controls.
- `style.css` — dark/light design tokens, responsive grid.
- `app.js` — 180 ms debounce, per-request `reqId` stale discard, 3 s watchdog
  that terminates and rebuilds the worker, tabs, copy/download.
- `playground.worker.js` — isolated ESM worker calling the five `abi_*` exports.

The right pane renders Unified Diff, Output Code, CST Tree, Fixpoint/Bisect
Traces and the PatchCertificate JSON.
