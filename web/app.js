// LIWENSG zero-build Playground front end.
// No frameworks, no bundler: static files + one ESM worker.

const state = {
  presets: [],
  languages: [],
  activePresetId: null,
  lang: "moonbit",
  source: "",
  pattern: "",
  rewrite: "",
  ruleJson: "",
  mode: "pattern",
  strictness: "smart",
  fixpoint: true,
  incremental: true,
  maxIterations: 16,
  tab: "diff",
  rewriteData: null,
  dumpData: null,
  rewriteError: null,
  tabText: "",
  latest: { rewrite: 0, search: 0, dump: 0 },
};

const els = {
  presetBar: document.getElementById("preset-bar"),
  language: document.getElementById("language-select"),
  theme: document.getElementById("theme-toggle"),
  reset: document.getElementById("reset-worker"),
  gutter: document.getElementById("gutter"),
  editor: document.getElementById("source-editor"),
  highlight: document.getElementById("highlight-layer"),
  sourceStats: document.getElementById("source-stats"),
  modePattern: document.getElementById("mode-pattern"),
  modeRule: document.getElementById("mode-rule"),
  patternPanel: document.getElementById("pattern-panel"),
  rulePanel: document.getElementById("rule-panel"),
  pattern: document.getElementById("pattern-input"),
  rewrite: document.getElementById("rewrite-input"),
  rule: document.getElementById("rule-input"),
  strictness: document.getElementById("strictness-select"),
  maxIterations: document.getElementById("max-iterations"),
  fixpoint: document.getElementById("fixpoint-toggle"),
  incremental: document.getElementById("incremental-toggle"),
  run: document.getElementById("run-button"),
  status: document.getElementById("status"),
  result: document.getElementById("result"),
  resultMeta: document.getElementById("result-meta"),
  timing: document.getElementById("timing"),
  copy: document.getElementById("copy-button"),
  download: document.getElementById("download-button"),
  tabs: Array.from(document.querySelectorAll(".tab")),
};

const escapeHtml = (text) =>
  text
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;");

// ---------------------------------------------------------------------------
// Worker lifecycle + 3 s watchdog
// ---------------------------------------------------------------------------
class EngineWorker {
  constructor(handlers) {
    this.handlers = handlers;
    this.seq = 0;
    this.timers = new Map();
    this.start();
  }

  start() {
    this.worker = new Worker("./playground.worker.js", { type: "module" });
    this.worker.onmessage = (event) => {
      const reqId = event.data && event.data.reqId;
      this.clear(reqId);
      this.handlers.message(event.data || {});
    };
    this.worker.onerror = (event) => {
      this.handlers.error(event.message || "worker error");
    };
  }

  send(op, payload) {
    const reqId = ++this.seq;
    // Catalog calls load the module itself; only compute calls get the 3 s
    // watchdog, otherwise a slow first fetch could kill a healthy worker.
    if (op === "rewrite" || op === "search" || op === "dump") {
      const timer = setTimeout(() => this.timeout(reqId), 3000);
      this.timers.set(reqId, timer);
    }
    this.worker.postMessage({ reqId, op, payload });
    return reqId;
  }

  clear(reqId) {
    const timer = this.timers.get(reqId);
    if (timer !== undefined) {
      clearTimeout(timer);
      this.timers.delete(reqId);
    }
  }

  timeout(reqId) {
    this.clear(reqId);
    this.restart();
    this.handlers.timeout(reqId);
  }

  restart() {
    for (const timer of this.timers.values()) clearTimeout(timer);
    this.timers.clear();
    this.worker.terminate();
    this.start();
  }
}

const engine = new EngineWorker({
  message(data) {
    const { reqId, op } = data;
    if (op in state.latest && reqId !== state.latest[op]) return; // stale discard
    if (op === "languages" || op === "presets") return onCatalog(data);
    if (!data.ok) {
      setStatus(`error: ${data.error ? data.error.code : "UNKNOWN"}`, "err");
      if (op === "rewrite") {
        state.rewriteError = data.error || { code: "ERROR", message: "unknown" };
        state.rewriteData = null;
        render();
      }
      return;
    }
    if (op === "rewrite") onRewrite(data);
    if (op === "dump") {
      state.dumpData = data.data;
      if (state.tab === "cst") render();
    }
    if (op === "search") {
      applyHighlights(data.data.matches || []);
    }
  },
  error(message) {
    setStatus(`worker error: ${message}`, "err");
  },
  timeout() {
    setStatus("watchdog: 3 s exceeded, worker restarted", "err");
    schedule(50);
  },
});

// ---------------------------------------------------------------------------
// Catalog: presets + languages
// ---------------------------------------------------------------------------
function onCatalog(data) {
  if (!data.ok) return;
  if (data.data.languages) {
    state.languages = data.data.languages;
    els.language.innerHTML = state.languages
      .map((lang) => `<option value="${lang.id}">${lang.name}</option>`)
      .join("");
    els.language.value = state.lang;
  }
  if (data.data.presets) {
    state.presets = data.data.presets;
    renderPresets();
    if (state.presets.length > 0 && state.source === "") {
      applyPreset(state.presets[0]);
    }
  }
}

function renderPresets() {
  els.presetBar.innerHTML = "";
  for (const preset of state.presets) {
    const button = document.createElement("button");
    button.innerHTML = `${preset.title}<span class="badge">${preset.badge}</span>`;
    button.title = `${preset.id} · ${preset.lang}`;
    button.dataset.preset = preset.id;
    button.addEventListener("click", () => applyPreset(preset));
    if (preset.id === state.activePresetId) button.classList.add("active");
    els.presetBar.appendChild(button);
  }
}

function applyPreset(preset) {
  state.activePresetId = preset.id;
  state.lang = preset.lang;
  state.source = preset.source;
  state.fixpoint = preset.fixpoint;
  state.ruleJson = "";
  state.mode = "pattern";
  state.pattern = preset.rule_or_pattern.startsWith("builtin:")
    ? ""
    : preset.rule_or_pattern;
  state.rewrite = preset.rewrite || "";
  state.maxIterations = preset.fixpoint ? 16 : 1;

  els.editor.value = state.source;
  els.pattern.value = state.pattern;
  els.rewrite.value = state.rewrite;
  els.rule.value = state.ruleJson;
  els.fixpoint.checked = state.fixpoint;
  els.maxIterations.value = String(state.maxIterations);
  if (state.languages.some((lang) => lang.id === state.lang)) {
    els.language.value = state.lang;
  }
  setMode("pattern");
  renderPresets();
  updateEditorChrome();
  schedule(0);
}

// ---------------------------------------------------------------------------
// Editor chrome: line numbers + match highlights
// ---------------------------------------------------------------------------
function updateEditorChrome() {
  const lineCount = state.source.split("\n").length;
  let numbers = "";
  for (let i = 1; i <= lineCount; i += 1) numbers += `${i}\n`;
  els.gutter.textContent = numbers;
  els.sourceStats.textContent = `${lineCount} lines · ${state.source.length} chars`;
  syncScroll();
}

function syncScroll() {
  els.highlight.scrollTop = els.editor.scrollTop;
  els.highlight.scrollLeft = els.editor.scrollLeft;
  els.gutter.scrollTop = els.editor.scrollTop;
}

function applyHighlights(matches) {
  const lines = state.source.split("\n");
  const ranges = Array.from({ length: lines.length }, () => []);
  for (const match of matches) {
    const startLine = Math.max(1, match.start_line | 0);
    const endLine = Math.max(startLine, match.end_line | 0);
    for (let line = startLine; line <= endLine; line += 1) {
      const index = line - 1;
      if (index < 0 || index >= lines.length) continue;
      const from = line === startLine ? Math.max(0, match.start_col - 1) : 0;
      const to = line === endLine ? Math.max(from + 1, match.end_col - 1) : lines[index].length;
      if (to > from) ranges[index].push([from, Math.min(to, lines[index].length)]);
    }
  }
  const html = lines
    .map((line, index) => {
      const parts = ranges[index]
        .sort((a, b) => a[0] - b[0])
        .filter((range, i, all) => i === 0 || range[0] >= all[i - 1][1]);
      if (parts.length === 0) return escapeHtml(line) || " ";
      let out = "";
      let cursor = 0;
      for (const [from, to] of parts) {
        out += escapeHtml(line.slice(cursor, from));
        out += `<span class="match">${escapeHtml(line.slice(from, to))}</span>`;
        cursor = to;
      }
      out += escapeHtml(line.slice(cursor));
      return out || " ";
    })
    .join("\n");
  els.highlight.innerHTML = html;
  syncScroll();
}

// ---------------------------------------------------------------------------
// Request scheduling (180 ms debounce)
// ---------------------------------------------------------------------------
let debounceTimer = null;
function schedule(delay = 180) {
  if (debounceTimer) clearTimeout(debounceTimer);
  debounceTimer = setTimeout(run, delay);
}

function requestPayload() {
  const payload = {
    lang: state.lang,
    source: state.source,
    strictness: state.strictness,
    fixpoint: state.fixpoint,
    max_iterations: state.maxIterations,
    enable_incremental: state.incremental,
  };
  if (state.mode === "rule") {
    if (state.ruleJson.trim() === "") throw new Error("Rule JSON is empty");
    try {
      payload.rule_json = JSON.parse(state.ruleJson);
    } catch (error) {
      throw new Error(`Rule JSON: ${error.message}`);
    }
    return payload;
  }
  if (state.pattern.trim() !== "") {
    payload.pattern = state.pattern;
    if (state.rewrite.trim() !== "") payload.rewrite = state.rewrite;
    return payload;
  }
  if (state.activePresetId) {
    payload.preset_id = state.activePresetId;
    return payload;
  }
  throw new Error("Pattern is empty");
}

function searchPayload() {
  if (state.mode === "rule") {
    if (state.ruleJson.trim() === "") return null;
    try {
      return {
        lang: state.lang,
        source: state.source,
        strictness: state.strictness,
        rule_json: JSON.parse(state.ruleJson),
      };
    } catch {
      return null;
    }
  }
  if (state.pattern.trim() === "") return null;
  return {
    lang: state.lang,
    source: state.source,
    pattern: state.pattern,
    strictness: state.strictness,
  };
}

function run() {
  updateEditorChrome();
  let payload;
  try {
    payload = requestPayload();
  } catch (error) {
    setStatus(error.message, "err");
    return;
  }
  setStatus("running…", "busy");
  state.latest.rewrite = engine.send("rewrite", payload);
  const search = searchPayload();
  if (search) {
    state.latest.search = engine.send("search", search);
  } else {
    applyHighlights([]);
  }
  state.latest.dump = engine.send("dump", {
    lang: state.lang,
    source: state.source,
    is_expr: false,
    include_trivia: false,
  });
}

function onRewrite(data) {
  state.rewriteError = null;
  state.rewriteData = data.data;
  const payload = data.data;
  const applied = (payload.applied_edits || []).length;
  const rejected = (payload.rejected_edits || []).length;
  setStatus(
    `${payload.stop_reason} · ${payload.iterations} iter · ${applied} applied / ${rejected} rejected`,
    rejected > 0 ? "err" : "ok",
  );
  els.timing.textContent = `last run ${Number(data.elapsed_ms || 0).toFixed(2)} ms`;
  render();
}

function setStatus(text, kind = "") {
  els.status.textContent = text;
  els.status.className = `status ${kind}`;
}

// ---------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------
function render() {
  let text = "";
  if (state.rewriteError) {
    text = `error ${state.rewriteError.code}\n\n${state.rewriteError.message}`;
  } else if (!state.rewriteData) {
    text = "Run a preview to see results.";
  } else {
    const data = state.rewriteData;
    switch (state.tab) {
      case "diff":
        text = data.unified_diff || "(no changes)";
        break;
      case "output":
        text = data.output;
        break;
      case "cst":
        text = state.dumpData
          ? `${state.dumpData.cst_sexp}\n(${state.dumpData.nodes.length} nodes, ${state.dumpData.error_count} parse errors)`
          : "CST pending…";
        break;
      case "trace":
        text = renderTrace(data);
        break;
      case "certificate":
        text = prettyJson(data.certificate_json);
        break;
      default:
        text = "";
    }
  }
  state.tabText = text;
  els.result.innerHTML = highlightResult(state.tab, text);
  els.resultMeta.innerHTML = metaLine();
}

function renderTrace(data) {
  const lines = [];
  lines.push(`stop_reason: ${data.stop_reason}`);
  lines.push(`iterations: ${data.iterations}`);
  lines.push(`used_incremental: ${data.used_incremental}`);
  lines.push("");
  lines.push("iteration traces");
  for (const trace of data.traces || []) {
    lines.push(
      `  #${trace.iter}  applied=${trace.applied_count} rejected=${trace.rejected_count} ` +
        `dirty=${trace.dirty_span_count} parses=${trace.parse_count} incremental=${trace.used_incremental}`,
    );
  }
  if ((data.rejected_edits || []).length > 0) {
    lines.push("");
    lines.push("rejected edits");
    for (const edit of data.rejected_edits) {
      lines.push(
        `  ${edit.rule_id} [${edit.tier}] line ${edit.start_line}: ${edit.reason}`,
      );
      lines.push(`    original: ${edit.original_snippet}`);
      lines.push(`    attempted: ${edit.attempted_snippet}`);
    }
  }
  if ((data.applied_edits || []).length > 0) {
    lines.push("");
    lines.push("applied edits");
    for (const edit of data.applied_edits) {
      lines.push(
        `  ${edit.rule_id} @ [${edit.span[0]}, ${edit.span[1]}) iter ${edit.iteration}`,
      );
    }
  }
  return lines.join("\n");
}

function metaLine() {
  if (state.rewriteError) return `<span>${escapeHtml(state.rewriteError.code)}</span>`;
  const data = state.rewriteData;
  if (!data) return "";
  return [
    `stop ${data.stop_reason}`,
    `${data.iterations} iterations`,
    `incremental ${data.used_incremental}`,
    `${(data.applied_edits || []).length} applied`,
    `${(data.rejected_edits || []).length} rejected`,
  ]
    .map((item) => `<span>${escapeHtml(String(item))}</span>`)
    .join("");
}

function highlightResult(tab, text) {
  if (tab === "diff") {
    return text
      .split("\n")
      .map((line) => {
        if (line.startsWith("+++") || line.startsWith("---")) {
          return `<span class="meta">${escapeHtml(line)}</span>`;
        }
        if (line.startsWith("@@")) return `<span class="hunk">${escapeHtml(line)}</span>`;
        if (line.startsWith("+")) return `<span class="add">${escapeHtml(line)}</span>`;
        if (line.startsWith("-")) return `<span class="del">${escapeHtml(line)}</span>`;
        return escapeHtml(line);
      })
      .join("\n");
  }
  return escapeHtml(text);
}

function prettyJson(text) {
  try {
    return JSON.stringify(JSON.parse(text), null, 2);
  } catch {
    return text;
  }
}

// ---------------------------------------------------------------------------
// UI wiring
// ---------------------------------------------------------------------------
function setMode(mode) {
  state.mode = mode;
  els.modePattern.classList.toggle("active", mode === "pattern");
  els.modeRule.classList.toggle("active", mode === "rule");
  els.patternPanel.classList.toggle("hidden", mode !== "pattern");
  els.rulePanel.classList.toggle("hidden", mode !== "rule");
}

function selectTab(tab) {
  state.tab = tab;
  for (const button of els.tabs) {
    button.classList.toggle("active", button.dataset.tab === tab);
  }
  render();
}

els.editor.addEventListener("input", () => {
  state.source = els.editor.value;
  updateEditorChrome();
  schedule();
});
els.editor.addEventListener("scroll", syncScroll);

els.pattern.addEventListener("input", () => {
  state.pattern = els.pattern.value;
  state.activePresetId = null;
  renderPresets();
  schedule();
});
els.rewrite.addEventListener("input", () => {
  state.rewrite = els.rewrite.value;
  schedule();
});
els.rule.addEventListener("input", () => {
  state.ruleJson = els.rule.value;
  schedule();
});
els.strictness.addEventListener("change", () => {
  state.strictness = els.strictness.value;
  schedule(0);
});
els.fixpoint.addEventListener("change", () => {
  state.fixpoint = els.fixpoint.checked;
  schedule(0);
});
els.incremental.addEventListener("change", () => {
  state.incremental = els.incremental.checked;
  schedule(0);
});
els.maxIterations.addEventListener("change", () => {
  state.maxIterations = Number(els.maxIterations.value) || 16;
  schedule(0);
});
els.language.addEventListener("change", () => {
  state.lang = els.language.value;
  schedule(0);
});
els.modePattern.addEventListener("click", () => {
  setMode("pattern");
  schedule(0);
});
els.modeRule.addEventListener("click", () => {
  setMode("rule");
  schedule(0);
});
els.run.addEventListener("click", () => schedule(0));

for (const button of els.tabs) {
  button.addEventListener("click", () => selectTab(button.dataset.tab));
}

els.copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(state.tabText);
    setStatus("copied active tab", "ok");
  } catch {
    setStatus("clipboard unavailable", "err");
  }
});

els.download.addEventListener("click", () => {
  const ext = state.tab === "certificate" ? "json" : state.tab === "diff" ? "patch" : "txt";
  const blob = new Blob([state.tabText], { type: "text/plain;charset=utf-8" });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = `liwensg-${state.tab}.${ext}`;
  link.click();
  URL.revokeObjectURL(link.href);
});

els.theme.addEventListener("click", () => {
  const current = document.documentElement.dataset.theme;
  const next = current === "dark" ? "light" : "dark";
  document.documentElement.dataset.theme = next;
  localStorage.setItem("liwensg-theme", next);
});

els.reset.addEventListener("click", () => {
  engine.restart();
  setStatus("worker restarted", "ok");
  schedule(50);
});

const storedTheme = localStorage.getItem("liwensg-theme");
if (storedTheme) document.documentElement.dataset.theme = storedTheme;

engine.send("languages", {});
engine.send("presets", {});
