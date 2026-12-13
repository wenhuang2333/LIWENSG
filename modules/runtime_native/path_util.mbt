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

///|
/// Split a string on a single ASCII separator char.
pub fn split_on_char(text : StringView, sep : Char) -> Array[String] {
  let out : Array[String] = Array()
  let n = text.length()
  let mut start = 0
  let mut i = 0
  while i < n {
    if text.get_char(i).unwrap() == sep {
      out.push(text[start:i].to_owned())
      start = i + 1
    }
    i = i + 1
  }
  out.push(text[start:n].to_owned())
  out
}

///|
/// Replace backslashes with forward slashes so every internal path is POSIX.
pub fn to_posix(path : String) -> String {
  if !path.contains("\\") {
    return path
  }
  let buf = StringBuilder()
  for i = 0; i < path.length(); i = i + 1 {
    let c = path.get_char(i).unwrap()
    if c == '\\' {
      buf.write_char('/')
    } else {
      buf.write_char(c)
    }
  }
  buf.to_string()
}

///|
pub fn path_is_absolute(path : String) -> Bool {
  path.has_prefix("/")
}

///|
pub fn path_dirname(path : String) -> String {
  let n = path.length()
  if n == 0 {
    return "."
  }
  let mut idx = -1
  let mut i = n - 1
  while i >= 0 {
    if path.get_char(i).unwrap() == '/' {
      idx = i
      break
    }
    i = i - 1
  }
  if idx < 0 {
    "."
  } else if idx == 0 {
    "/"
  } else {
    path[0:idx].to_owned()
  }
}

///|
pub fn path_basename(path : String) -> String {
  let n = path.length()
  if n == 0 {
    return ""
  }
  let mut idx = -1
  let mut i = n - 1
  while i >= 0 {
    if path.get_char(i).unwrap() == '/' {
      idx = i
      break
    }
    i = i - 1
  }
  if idx < 0 {
    path
  } else if idx == n - 1 {
    ""
  } else {
    path[idx + 1:n].to_owned()
  }
}

///|
/// Join two POSIX path fragments, collapsing duplicate separators.
pub fn path_join(base : String, child : String) -> String {
  if child == "" {
    return base
  }
  if path_is_absolute(child) {
    return child
  }
  if base == "" || base == "." {
    return child
  }
  if base.get_char(base.length() - 1).unwrap() == '/' {
    base + child
  } else {
    base + "/" + child
  }
}

///|
/// Lexically normalise `.` / `..` / duplicate separators without touching the
/// filesystem. Symlink resolution happens separately through `realpath`.
pub fn lexical_normalize(path : String) -> String {
  let posix = to_posix(path)
  let absolute = path_is_absolute(posix)
  let stack : Array[String] = Array()
  for part in split_on_char(posix[:], '/') {
    if part == "" || part == "." {
      continue
    }
    if part == ".." {
      if !stack.is_empty() && stack[stack.length() - 1] != ".." {
        let _ = stack.pop()
      } else if !absolute {
        stack.push("..")
      }
    } else {
      stack.push(part)
    }
  }
  let joined = stack.join("/")
  if absolute {
    "/" + joined
  } else if joined == "" {
    "."
  } else {
    joined
  }
}

///|
pub fn strip_trailing_slash(path : String) -> String {
  if path.length() > 1 && path.get_char(path.length() - 1).unwrap() == '/' {
    path[0:path.length() - 1].to_owned()
  } else {
    path
  }
}

///|
pub fn has_path_prefix(path : String, prefix : String) -> Bool {
  if prefix == "/" {
    return path_is_absolute(path)
  }
  path == prefix ||
  (
    path.has_prefix(prefix) &&
    path.length() > prefix.length() &&
    path.get_char(prefix.length()).unwrap() == '/'
  )
}

///|
/// Relative POSIX path from `base` to `path` (both canonical). Falls back to
/// `path` when it is not under `base`.
pub fn relative_posix(path : String, base : String) -> String {
  if path == base {
    return ""
  }
  if base != "" && has_path_prefix(path, base) {
    let start = base.length() + 1
    if start <= path.length() {
      return path[start:path.length()].to_owned()
    }
  }
  path
}
