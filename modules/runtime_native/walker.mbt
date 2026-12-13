// Copyright 2026 LIWENSG contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// ---------------------------------------------------------------------------
// Linear-time DP glob matcher
// ---------------------------------------------------------------------------
//
// Supports `*` (does not cross `/`), `**` (crosses `/`), `?`, `[...]`
// character classes (with `!`/`^` negation and `a-z` ranges) and `\` escapes.
// Matching is a classic two-row dynamic program, so a single pattern/text pair
// is O(pattern * text) with no backtracking.

///|
priv enum GlobTok {
  GLit(Char)
  GAny
  GStar
  GDoubleStar
  GClass(Array[(Char, Char)], Bool)
}

///|
fn string_chars(text : StringView) -> Array[Char] {
  let out : Array[Char] = Array()
  for i = 0; i < text.length(); i = i + 1 {
    out.push(text.get_char(i).unwrap())
  }
  out
}

///|
fn tokenize_glob(pattern : String) -> Array[GlobTok] {
  let chars = string_chars(pattern[:])
  let n = chars.length()
  let out : Array[GlobTok] = Array()
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c == '*' {
      if i + 1 < n && chars[i + 1] == '*' {
        i = i + 2
        while i < n && chars[i] == '*' {
          i = i + 1
        }
        out.push(GDoubleStar)
      } else {
        out.push(GStar)
        i = i + 1
      }
    } else if c == '?' {
      out.push(GAny)
      i = i + 1
    } else if c == '[' {
      let ranges : Array[(Char, Char)] = Array()
      let mut j = i + 1
      let mut negated = false
      if j < n && (chars[j] == '!' || chars[j] == '^') {
        negated = true
        j = j + 1
      }
      let mut closed = false
      if j < n && chars[j] == ']' {
        ranges.push((']', ']'))
        j = j + 1
      }
      while j < n {
        if chars[j] == ']' {
          closed = true
          j = j + 1
          break
        }
        if j + 2 < n && chars[j + 1] == '-' && chars[j + 2] != ']' {
          ranges.push((chars[j], chars[j + 2]))
          j = j + 3
        } else {
          ranges.push((chars[j], chars[j]))
          j = j + 1
        }
      }
      if closed {
        out.push(GClass(ranges, negated))
        i = j
      } else {
        out.push(GLit('['))
        i = i + 1
      }
    } else if c == '\\' && i + 1 < n {
      out.push(GLit(chars[i + 1]))
      i = i + 2
    } else {
      out.push(GLit(c))
      i = i + 1
    }
  }
  out
}

///|
fn class_contains(ranges : Array[(Char, Char)], c : Char) -> Bool {
  for range in ranges {
    if c >= range.0 && c <= range.1 {
      return true
    }
  }
  false
}

///|
/// Match one POSIX path fragment against a glob pattern.
pub fn glob_match(pattern : String, text : String) -> Bool {
  let tokens = tokenize_glob(pattern)
  let chars = string_chars(text[:])
  let n = chars.length()
  let mut prev : Array[Bool] = Array::make(n + 1, false)
  prev[0] = true
  for token in tokens {
    let cur : Array[Bool] = Array::make(n + 1, false)
    match token {
      GStar => {
        cur[0] = prev[0]
        for j = 1; j <= n; j = j + 1 {
          cur[j] = prev[j] || (cur[j - 1] && chars[j - 1] != '/')
        }
      }
      GDoubleStar => {
        cur[0] = prev[0]
        for j = 1; j <= n; j = j + 1 {
          cur[j] = prev[j] || cur[j - 1]
        }
      }
      GAny => {
        for j = 1; j <= n; j = j + 1 {
          cur[j] = prev[j - 1] && chars[j - 1] != '/'
        }
      }
      GLit(expected) => {
        for j = 1; j <= n; j = j + 1 {
          cur[j] = prev[j - 1] && chars[j - 1] == expected
        }
      }
      GClass(ranges, negated) => {
        for j = 1; j <= n; j = j + 1 {
          let c = chars[j - 1]
          let hit = c != '/' && (class_contains(ranges, c) != negated)
          cur[j] = prev[j - 1] && hit
        }
      }
    }
    prev = cur
  }
  prev[n]
}

///|
/// Glob matching for workspace-relative paths: patterns without `/` match the
/// basename at any depth, patterns with `/` match the whole relative path.
pub fn glob_match_path(pattern : String, relative_path : String) -> Bool {
  if pattern.contains("/") {
    glob_match(pattern, relative_path)
  } else {
    glob_match(pattern, path_basename(relative_path))
  }
}

// ---------------------------------------------------------------------------
// .gitignore parsing
// ---------------------------------------------------------------------------

///|
priv struct GitIgnoreRule {
  base : String
  pattern : String
  negated : Bool
  dir_only : Bool
  anchored : Bool
}

///|
fn rstrip_spaces(text : String) -> String {
  let mut end = text.length()
  while end > 0 && text.get_char(end - 1).unwrap() == ' ' {
    let escaped = end >= 2 && text.get_char(end - 2).unwrap() == '\\'
    if escaped {
      break
    }
    end = end - 1
  }
  text[0:end].to_owned()
}

///|
fn parse_gitignore_line(line : String, base : String) -> GitIgnoreRule? {
  let trimmed = rstrip_spaces(line)
  if trimmed == "" || trimmed.has_prefix("#") {
    return None
  }
  let mut body = trimmed
  let mut negated = false
  if body.has_prefix("!") {
    negated = true
    body = body[1:body.length()].to_owned()
  } else if body.has_prefix("\\#") || body.has_prefix("\\!") {
    body = body[1:body.length()].to_owned()
  }
  let mut dir_only = false
  if body.has_suffix("/") {
    dir_only = true
    body = body[0:body.length() - 1].to_owned()
  }
  let mut anchored = false
  if body.has_prefix("/") {
    anchored = true
    body = body[1:body.length()].to_owned()
  } else if body.contains("/") {
    anchored = true
  }
  if body == "" {
    return None
  }
  Some({ base, pattern: body, negated, dir_only, anchored })
}

///|
fn parse_gitignore(text : String, base : String) -> Array[GitIgnoreRule] {
  let out : Array[GitIgnoreRule] = Array()
  for line in split_on_char(text[:], '\n') {
    match parse_gitignore_line(line, base) {
      Some(rule) => out.push(rule)
      None => ()
    }
  }
  out
}

///|
fn GitIgnoreRule::matches(self : GitIgnoreRule, rel : String, is_dir : Bool) -> Bool {
  if self.dir_only && !is_dir {
    return false
  }
  let scoped = if self.base == "" {
    rel
  } else {
    if !has_path_prefix(rel, self.base) {
      return false
    }
    rel[self.base.length() + 1:rel.length()].to_owned()
  }
  if self.anchored {
    glob_match(self.pattern, scoped)
  } else {
    glob_match(self.pattern, path_basename(scoped))
  }
}

///|
fn gitignore_is_ignored(
  rel : String,
  is_dir : Bool,
  rules : Array[GitIgnoreRule],
) -> Bool {
  let mut ignored = false
  for rule in rules {
    if rule.matches(rel, is_dir) {
      ignored = !rule.negated
    }
  }
  ignored
}

///|
/// Directories that are always pruned unless `respect_gitignore` is disabled
/// at the walker level (the `.git` jail check in `PathSandbox` still applies).
pub fn is_default_ignored_dir(name : String) -> Bool {
  name == ".git" ||
  name == "_build" ||
  name == "target" ||
  name == "node_modules" ||
  name == "__pycache__" ||
  name == ".mooncakes" ||
  name == ".liwensg"
}

// ---------------------------------------------------------------------------
// Workspace walker
// ---------------------------------------------------------------------------

///|
/// Walker configuration. Defaults mirror the CLI flags: gitignore honoured,
/// no include/exclude filters, 2 MiB files.
pub(all) struct WalkOptions {
  respect_gitignore : Bool
  include_globs : Array[String]
  exclude_globs : Array[String]
  use_default_ignores : Bool
  max_file_bytes : Int64
}

///|
pub fn WalkOptions::default() -> WalkOptions {
  {
    respect_gitignore: true,
    include_globs: Array(),
    exclude_globs: Array(),
    use_default_ignores: true,
    max_file_bytes: DEFAULT_MAX_FILE_BYTES,
  }
}

///|
pub(all) struct WalkedFile {
  path : String
  size : Int64
}

///|
pub struct WorkspaceWalker {
  sandbox : PathSandbox
  options : WalkOptions
}

///|
pub fn WorkspaceWalker::new(
  sandbox : PathSandbox,
  options? : WalkOptions,
) -> WorkspaceWalker {
  let opts = match options {
    Some(value) => value
    None => WalkOptions::default()
  }
  { sandbox, options: opts }
}

///|
pub fn WorkspaceWalker::sandbox(self : WorkspaceWalker) -> PathSandbox {
  self.sandbox
}

///|
fn WorkspaceWalker::passes_globs(self : WorkspaceWalker, rel : String) -> Bool {
  if !self.options.include_globs.is_empty() {
    let mut included = false
    for pattern in self.options.include_globs {
      if glob_match_path(pattern, rel) {
        included = true
        break
      }
    }
    if !included {
      return false
    }
  }
  for pattern in self.options.exclude_globs {
    if glob_match_path(pattern, rel) {
      return false
    }
  }
  true
}

///|
/// Plain code-point lexicographic ordering (String's `Compare` is shortlex,
/// which would put `sub/` before `a.mbt`).
fn compare_path_lex(a : String, b : String) -> Int32 {
  let limit = if a.length() < b.length() { a.length() } else { b.length() }
  for i = 0; i < limit; i = i + 1 {
    let ca = a.get_char(i).unwrap()
    let cb = b.get_char(i).unwrap()
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
  }
  (a.length() - b.length()).to_int()
}

///|
fn WorkspaceWalker::walk_dir(
  self : WorkspaceWalker,
  rel_dir : String,
  inherited : Array[GitIgnoreRule],
  out : Array[WalkedFile],
) -> Unit raise @tx.TxError {
  let abs_dir = if rel_dir == "" {
    self.sandbox.root()
  } else {
    path_join(self.sandbox.root(), rel_dir)
  }
  let names = list_dir(abs_dir)
  names.sort_by(compare_path_lex)
  let rules = inherited.copy()
  if self.options.respect_gitignore {
    let ignore_path = path_join(abs_dir, ".gitignore")
    if file_exists(ignore_path) {
      let text = read_text_file(ignore_path)
      for rule in parse_gitignore(text, rel_dir) {
        rules.push(rule)
      }
    }
  }
  for name in names {
    if name == "" || name == "." || name == ".." {
      continue
    }
    let rel = if rel_dir == "" {
      name
    } else {
      rel_dir + "/" + name
    }
    let abs = path_join(abs_dir, name)
    if is_symlink(abs) {
      continue
    }
    if is_directory(abs) {
      if name == ".git" {
        continue
      }
      if self.options.use_default_ignores && is_default_ignored_dir(name) {
        continue
      }
      if self.options.respect_gitignore && gitignore_is_ignored(rel, true, rules) {
        continue
      }
      self.walk_dir(rel, rules, out)
    } else {
      if self.options.respect_gitignore && gitignore_is_ignored(rel, false, rules) {
        continue
      }
      if !self.passes_globs(rel) {
        continue
      }
      let size = file_size_bytes(abs)
      if size > self.options.max_file_bytes {
        continue
      }
      out.push({ path: rel, size })
    }
  }
}

///|
/// Deterministically sorted (depth-first, lexicographic) list of walkable
/// files relative to the sandbox root.
pub fn WorkspaceWalker::walk(self : WorkspaceWalker) -> Array[WalkedFile] raise @tx.TxError {
  let out : Array[WalkedFile] = Array()
  self.walk_dir("", Array(), out)
  out
}

///|
/// Read one walked file, skipping binary payloads.
pub fn WorkspaceWalker::read_source(
  self : WorkspaceWalker,
  rel : String,
) -> Bytes? raise @tx.TxError {
  self.sandbox.read_source(rel)
}

///|
/// Walk and read every text file. Binary and oversized files are skipped.
pub fn WorkspaceWalker::collect_sources(
  self : WorkspaceWalker,
) -> Array[(String, Bytes)] raise @tx.TxError {
  let out : Array[(String, Bytes)] = Array()
  for file in self.walk() {
    match self.sandbox.read_source(file.path) {
      Some(bytes) => out.push((file.path, bytes))
      None => ()
    }
  }
  out
}
