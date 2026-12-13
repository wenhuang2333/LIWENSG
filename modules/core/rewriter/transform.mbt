///|
fn transform_source_name(op : @rule.TransformOp) -> String {
  let raw = match op {
    @rule.Substring(source~, ..) => source
    @rule.Replace(source~, ..) => source
  }
  if raw.has_prefix("$") {
    raw[1:].to_owned()
  } else {
    raw
  }
}

///|
fn resolve_char_index(index : Int32, length : Int32) -> Int32 {
  let n = length
  let raw = index.to_int()
  if raw < 0 {
    let shifted = n + raw
    if shifted < 0 {
      0
    } else {
      shifted
    }
  } else if raw > n {
    n
  } else {
    raw
  }
}

///|
/// UTF-8 character-indexed substring. Negative indices count from the end.
pub fn utf8_substring(
  text : String,
  start_char : Int32?,
  end_char : Int32?,
) -> String {
  let chars = text.to_array()
  let n = chars.length()
  let start = match start_char {
    Some(value) => resolve_char_index(value, n)
    None => 0
  }
  let stop = match end_char {
    Some(value) => resolve_char_index(value, n)
    None => n
  }
  if start >= stop {
    return ""
  }
  String::from_array(chars[start:stop])
}

///|
fn is_group_name_char(c : Char) -> Bool {
  (c >= 'A' && c <= 'Z') ||
  (c >= 'a' && c <= 'z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
/// Expand `$1`, `$0`, `$name` and `${name}` in a replacement string.
fn expand_replacement(by : String, m : @string.MatchResult) -> StringView {
  let chars = by.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c != '$' {
      buf.write_char(c)
      i = i + 1
      continue
    }
    if i + 1 >= n {
      buf.write_char('$')
      i = i + 1
      continue
    }
    let next = chars[i + 1]
    if next == '$' {
      buf.write_char('$')
      i = i + 2
      continue
    }
    if next == '{' {
      let mut j = i + 2
      while j < n && chars[j] != '}' {
        j = j + 1
      }
      let name = String::from_array(chars[i + 2:j])
      match m.named_group(name) {
        Some(value) => buf.write_stringview(value)
        None => ()
      }
      i = if j < n { j + 1 } else { n }
      continue
    }
    if next >= '0' && next <= '9' {
      let mut j = i + 1
      let mut value = 0
      while j < n && chars[j] >= '0' && chars[j] <= '9' {
        value = value * 10 + (chars[j].to_int() - '0'.to_int())
        j = j + 1
      }
      match m.group(value) {
        Some(text) => buf.write_stringview(text)
        None => ()
      }
      i = j
      continue
    }
    if is_group_name_char(next) {
      let mut j = i + 1
      while j < n && is_group_name_char(chars[j]) {
        j = j + 1
      }
      let name = String::from_array(chars[i + 1:j])
      match m.named_group(name) {
        Some(value) => buf.write_stringview(value)
        None => ()
      }
      i = j
      continue
    }
    buf.write_char('$')
    i = i + 1
  }
  buf.to_string()[:]
}

///|
/// Resolve a transform `source` reference against the already-rendered
/// variable map. `source` is normally `$X` (or a bare variable name); anything
/// that is not a known variable is treated as a literal string.
fn transform_source_value(
  source : String,
  resolved : Map[String, String],
) -> String {
  let name = if source.has_prefix("$$$") {
    source[3:].to_owned()
  } else if source.has_prefix("$") {
    source[1:].to_owned()
  } else {
    source
  }
  match resolved.get(name) {
    Some(value) => value
    None => source
  }
}

///|
fn apply_transform_op(
  op : @rule.TransformOp,
  resolved : Map[String, String],
) -> String {
  match op {
    @rule.Substring(source~, start_char~, end_char~) =>
      utf8_substring(
        transform_source_value(source, resolved),
        start_char,
        end_char,
      )
    @rule.Replace(source~, regex~, by~, replace_all~) => {
      let input = transform_source_value(source, resolved)
      let re = @string.Regex::Regex(regex) catch { _ => return input }
      let replaced = if replace_all {
        re.replace_by(input[:], fn(m) { expand_replacement(by, m) })
      } else {
        re.replace_by(input[:], fn(m) { expand_replacement(by, m) }, limit=1)
      }
      replaced.to_owned()
    }
  }
}

///|
/// Evaluate all transforms in dependency (topological) order. `base` supplies
/// the already-rendered text of every capture variable.
pub fn eval_transforms_from(
  base : Map[String, String],
  transforms : Map[String, @rule.TransformOp],
) -> Map[String, String] {
  let resolved : Map[String, String] = base.copy()
  let mut remaining : Array[String] = Array()
  for name in transforms.keys() {
    remaining.push(name)
  }
  while !remaining.is_empty() {
    let next : Array[String] = Array()
    let mut progress = false
    for name in remaining {
      let op = transforms[name]
      let src = transform_source_name(op)
      match resolved.get(src) {
        Some(_) => {
          resolved.set(name, apply_transform_op(op, resolved))
          progress = true
        }
        None => next.push(name)
      }
    }
    if !progress {
      // A cycle or missing dependency: leave unresolved variables empty. Rule
      // validation rejects cycles before we get here.
      for name in next {
        resolved.set(name, "")
      }
      break
    }
    remaining = next
  }
  resolved
}
