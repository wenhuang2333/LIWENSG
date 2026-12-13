///|
/// Where `$NAME` sits lexically. Only `Code` (and template interpolation)
/// admits metavariable recognition.
priv enum EscState {
  Code
  LineComment
  BlockComment(Int32)
  Quoted(Char)
  RawString(String)
  MoonMultiline
  Template
  Interp(Int32)
}

///|
/// A decoded sentinel found in compiled pattern text.
#derive(Eq, @debug.Debug)
pub(all) enum Sentinel {
  Single(String)
  AnonSingle(String)
  Multi(String)
  AnonMulti(String)
}

///|
pub fn Sentinel::var_name(self : Sentinel) -> String? {
  match self {
    Single(name) | Multi(name) => Some(name)
    AnonSingle(_) | AnonMulti(_) => None
  }
}

///|
pub fn Sentinel::is_multi(self : Sentinel) -> Bool {
  match self {
    Multi(_) | AnonMulti(_) => true
    _ => false
  }
}

///|
/// Result of the lexer-aware escaping pass.
#derive(Eq, @debug.Debug)
pub(all) struct EscapedPattern {
  text : String
  salt : Int32
  expando : Char
}

///|
fn is_ident_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_'
}

///|
fn is_upper_or_digit(c : Char) -> Bool {
  c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_'
}

///|
fn sentinel_base(salt : Int32) -> String {
  "__LIWENSG_MV" + salt.to_string() + "_"
}

///|
fn make_sentinel(salt : Int32, kind : String, payload : String) -> String {
  sentinel_base(salt) + kind + "_" + payload + "__"
}

///|
/// Decode a whole string as a sentinel (returns None when it is ordinary text).
pub fn decode_sentinel(text : String) -> Sentinel? {
  let prefix = "__LIWENSG_MV"
  let n = prefix.length()
  if text.length() < n + 6 || !text.has_prefix(prefix) || !text.has_suffix("__") {
    return None
  }
  let inner = text[n:text.length() - 2]
  // inner = <salt>_<kind>_<payload>
  let digits_end = inner.find_by(fn(c) { !c.is_ascii_digit() })
  let de = match digits_end {
    Some(i) => i
    None => return None
  }
  if de == 0 || inner.get_char(de) != Some('_') {
    return None
  }
  let rest = inner[de + 1:]
  let payload_of = fn(kind_len : Int32) -> String? {
    let payload = rest[kind_len:]
    if payload.length() < 2 {
      None
    } else {
      Some(payload[1:].to_owned())
    }
  }
  if rest.has_prefix("AM_") {
    match payload_of(2) {
      Some(p) => Some(AnonMulti(p))
      None => None
    }
  } else if rest.has_prefix("A_") {
    match payload_of(1) {
      Some(p) => Some(AnonSingle(p))
      None => None
    }
  } else if rest.has_prefix("M_") {
    match payload_of(1) {
      Some(p) => Some(Multi(p))
      None => None
    }
  } else if rest.has_prefix("S_") {
    match payload_of(1) {
      Some(p) => Some(Single(p))
      None => None
    }
  } else {
    None
  }
}

///|
fn line_starts_at(chars : Array[Char], i : Int32) -> Bool {
  let mut j = i
  while j > 0 {
    j = j - 1
    let c = chars[j]
    if c == '\n' {
      return true
    }
    if c != ' ' && c != '\t' {
      return false
    }
  }
  true
}

///|
fn looks_like_char_literal(chars : Array[Char], i : Int32) -> Bool {
  // `chars[i]` is the opening quote. Look for a closing quote before a
  // newline; Rust lifetimes have no closing quote.
  let mut j = i + 1
  let limit = i + 12
  while j < chars.length() && j < limit {
    let c = chars[j]
    if c == '\\' {
      j = j + 2
      continue
    }
    if c == '\'' {
      return true
    }
    if c == '\n' {
      return false
    }
    j = j + 1
  }
  false
}

///|
fn starts_with_at(chars : Array[Char], i : Int32, lit : String) -> Bool {
  let lc = lit.to_array()
  if i + lc.length() > chars.length() {
    return false
  }
  for k = 0; k < lc.length(); k = k + 1 {
    if chars[i + k] != lc[k] {
      return false
    }
  }
  true
}

///|
fn rust_raw_terminator(chars : Array[Char], i : Int32) -> (Int32, String)? {
  // `r###"` / `br###"` / `cr###"`. Returns (index after opening quote, term).
  let mut j = i
  if j < chars.length() && (chars[j] == 'b' || chars[j] == 'c') {
    j = j + 1
  }
  if j >= chars.length() || chars[j] != 'r' {
    return None
  }
  j = j + 1
  let mut hashes = 0
  while j < chars.length() && chars[j] == '#' {
    hashes = hashes + 1
    j = j + 1
  }
  if j >= chars.length() || chars[j] != '"' {
    return None
  }
  let term = "\"" + String::make(hashes, '#')
  Some((j + 1, term))
}

///|
fn choose_salt(text : String) -> Int32 {
  let mut salt = 1
  while true {
    let marker = sentinel_base(salt)
    if !text.contains(marker) {
      return salt
    }
    salt = salt + 1
  }
  1
}

///|
/// Stage 1 of the pattern compiler: substitute `$NAME` / `$$$NAME` with
/// collision-free sentinels while respecting comments and string literals.
pub fn escape_pattern(
  spec : @cst.LexSpec,
  text : String,
  expando : Char,
) -> EscapedPattern {
  let chars = text.to_array()
  let salt = choose_salt(text)
  let out = StringBuilder()
  let states : Array[EscState] = [Code]
  let mut anon_seq = 0
  let mut i = 0
  let n = chars.length()
  while i < n {
    let c = chars[i]
    let state = states[states.length() - 1]
    match state {
      Code | Interp(_) => {
        let in_interp = state is Interp(_)
        // Brace bookkeeping only matters inside a template interpolation.
        if in_interp {
          if c == '{' {
            states[states.length() - 1] = Interp(
              match state {
                Interp(d) => d + 1
                _ => 1
              },
            )
            out.write_char(c)
            i = i + 1
            continue
          }
          if c == '}' {
            match state {
              Interp(d) =>
                if d == 0 {
                  let _ = states.pop()
                } else {
                  states[states.length() - 1] = Interp(d - 1)
                }
              _ => ()
            }
            out.write_char(c)
            i = i + 1
            continue
          }
        }
        // Line comments.
        let mut matched_comment = false
        for prefix in spec.line_comment_prefixes() {
          if starts_with_at(chars, i, prefix) {
            states.push(LineComment)
            for k = 0; k < prefix.to_array().length(); k = k + 1 {
              out.write_char(chars[i + k])
            }
            i = i + prefix.to_array().length()
            matched_comment = true
            break
          }
        }
        if matched_comment {
          continue
        }
        if spec.hash_line_comments() && c == '#' {
          states.push(LineComment)
          out.write_char(c)
          i = i + 1
          continue
        }
        // Block comments (nested when the language allows it).
        if spec.block_comments() && c == '/' && i + 1 < n && chars[i + 1] == '*' {
          states.push(BlockComment(1))
          out.write_char('/')
          out.write_char('*')
          i = i + 2
          continue
        }
        // Rust raw strings.
        if spec.rust_raw_strings() {
          match rust_raw_terminator(chars, i) {
            Some((after, term)) => {
              for k = i; k < after; k = k + 1 {
                out.write_char(chars[k])
              }
              states.push(RawString(term))
              i = after
              continue
            }
            None => ()
          }
        }
        // MoonBit multiline string starters `#|` / `$|` at line start.
        if spec.moonbit_multiline_strings() &&
          (c == '#' || c == '$') &&
          i + 1 < n &&
          chars[i + 1] == '|' &&
          line_starts_at(chars, i) {
          out.write_char(c)
          out.write_char('|')
          states.push(MoonMultiline)
          i = i + 2
          continue
        }
        // Triple-quoted strings (Python).
        if spec.python_triple_strings() &&
          (c == '"' || c == '\'') &&
          i + 2 < n &&
          chars[i + 1] == c &&
          chars[i + 2] == c {
          let term = String::make(3, c)
          out.write_char(c)
          out.write_char(c)
          out.write_char(c)
          states.push(RawString(term))
          i = i + 3
          continue
        }
        // Template strings (JS / TS).
        if spec.template_strings() && c == '`' {
          out.write_char(c)
          states.push(Template)
          i = i + 1
          continue
        }
        // Ordinary quoted strings.
        if c == '"' || c == '\'' {
          let mut allowed = false
          for delim in spec.string_delims() {
            match delim {
              @cst.StringDelim::SingleQuote => if c == '\'' { allowed = true }
              @cst.StringDelim::DoubleQuote => if c == '"' { allowed = true }
              _ => ()
            }
          }
          if allowed {
            if c == '\'' &&
              spec.char_literals() &&
              !looks_like_char_literal(chars, i) {
              // Rust lifetime, not a char literal.
              out.write_char(c)
              i = i + 1
              continue
            }
            states.push(Quoted(c))
            out.write_char(c)
            i = i + 1
            continue
          }
        }
        // Metavariable recognition.
        if c == expando {
          let prev_is_ident = i > 0 && is_ident_char(chars[i - 1])
          let mut run = 0
          while i + run < n && chars[i + run] == expando && run < 4 {
            run = run + 1
          }
          let after = i + run
          let next_is_brace = after < n && chars[after] == '{'
          if !prev_is_ident && !next_is_brace && (run == 1 || run == 3) {
            if run == 1 {
              if after < n && chars[after] == '_' {
                let mut j = after + 1
                while j < n && is_upper_or_digit(chars[j]) {
                  j = j + 1
                }
                let seq = if j > after + 1 {
                  String::from_array(chars[after + 1:j])
                } else {
                  anon_seq.to_string()
                }
                anon_seq = anon_seq + 1
                out.write_string(make_sentinel(salt, "A", seq))
                i = j
                continue
              } else if after < n && chars[after].is_ascii_uppercase() {
                let mut j = after + 1
                while j < n && is_upper_or_digit(chars[j]) {
                  j = j + 1
                }
                let name = String::from_array(chars[after:j])
                out.write_string(make_sentinel(salt, "S", name))
                i = j
                continue
              }
              // run == 3
            } else if after < n && chars[after] == '_' {
              let mut j = after + 1
              while j < n && is_upper_or_digit(chars[j]) {
                j = j + 1
              }
              let seq = if j > after + 1 {
                String::from_array(chars[after + 1:j])
              } else {
                anon_seq.to_string()
              }
              anon_seq = anon_seq + 1
              out.write_string(make_sentinel(salt, "AM", seq))
              i = j
              continue
            } else if after < n && chars[after].is_ascii_uppercase() {
              let mut j = after + 1
              while j < n && is_upper_or_digit(chars[j]) {
                j = j + 1
              }
              let name = String::from_array(chars[after:j])
              out.write_string(make_sentinel(salt, "M", name))
              i = j
              continue
            } else if after >= n || !is_ident_char(chars[after]) {
              let seq = anon_seq.to_string()
              anon_seq = anon_seq + 1
              out.write_string(make_sentinel(salt, "AM", seq))
              i = after
              continue
            }
          }
        }
        out.write_char(c)
        i = i + 1
      }
      LineComment => {
        out.write_char(c)
        i = i + 1
        if c == '\n' {
          let _ = states.pop()
        }
      }
      BlockComment(depth) => {
        if c == '/' && i + 1 < n && chars[i + 1] == '*' {
          if spec.nested_block_comments() {
            states[states.length() - 1] = BlockComment(depth + 1)
            out.write_char('/')
            out.write_char('*')
            i = i + 2
            continue
          }
        }
        if c == '*' && i + 1 < n && chars[i + 1] == '/' {
          out.write_char('*')
          out.write_char('/')
          i = i + 2
          if depth <= 1 {
            let _ = states.pop()
          } else {
            states[states.length() - 1] = BlockComment(depth - 1)
          }
          continue
        }
        out.write_char(c)
        i = i + 1
      }
      Quoted(q) => {
        out.write_char(c)
        i = i + 1
        if c == '\\' && i < n {
          out.write_char(chars[i])
          i = i + 1
        } else if c == q {
          let _ = states.pop()
        }
      }
      RawString(term) =>
        if starts_with_at(chars, i, term) {
          let tc = term.to_array()
          for k = 0; k < tc.length(); k = k + 1 {
            out.write_char(chars[i + k])
          }
          i = i + tc.length()
          let _ = states.pop()
        } else {
          out.write_char(c)
          i = i + 1
        }
      MoonMultiline =>
        if c == '\n' {
          out.write_char(c)
          i = i + 1
          // Continue only while the next non-blank line starts with `#|`/`$|`.
          let mut j = i
          while j < n && (chars[j] == ' ' || chars[j] == '\t') {
            j = j + 1
          }
          if j + 1 < n &&
            (chars[j] == '#' || chars[j] == '$') &&
            chars[j + 1] == '|' {
            continue
          }
          let _ = states.pop()
        } else {
          out.write_char(c)
          i = i + 1
        }
      Template =>
        if c == '\\' && i + 1 < n {
          out.write_char(c)
          out.write_char(chars[i + 1])
          i = i + 2
        } else if c == '`' {
          out.write_char(c)
          i = i + 1
          let _ = states.pop()
        } else if c == '$' && i + 1 < n && chars[i + 1] == '{' {
          out.write_char('$')
          out.write_char('{')
          i = i + 2
          states.push(Interp(0))
        } else {
          out.write_char(c)
          i = i + 1
        }
    }
  }
  { text: out.to_string(), salt, expando, }
}
