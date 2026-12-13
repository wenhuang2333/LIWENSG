///|
fn delim_is_hspace(c : Char) -> Bool {
  c == ' ' || c == '\t'
}

///|
/// Remove a trailing comma/semicolon (and the horizontal whitespace around it)
/// from `text`, returning `None` when there is no separator to remove.
fn trim_trailing_separator(text : String) -> String? {
  let chars = text.to_array()
  let mut i = chars.length() - 1
  while i >= 0 && delim_is_hspace(chars[i]) {
    i = i - 1
  }
  if i >= 0 && (chars[i] == ',' || chars[i] == ';') {
    Some(String::from_array(chars[:i]))
  } else {
    None
  }
}

///|
/// Remove a leading comma/semicolon (and surrounding horizontal whitespace)
/// from `text`.
fn trim_leading_separator(text : String) -> String? {
  let chars = text.to_array()
  let n = chars.length()
  let mut i = 0
  while i < n && delim_is_hspace(chars[i]) {
    i = i + 1
  }
  if i < n && (chars[i] == ',' || chars[i] == ';') {
    let mut j = i + 1
    while j < n && delim_is_hspace(chars[j]) {
      j = j + 1
    }
    Some(String::from_array(chars[j:]))
  } else {
    None
  }
}

///|
/// Remove isolated separators left behind by empty `$$$ARGS` slots.
///
/// `pieces`, `is_literal` and `is_multi` are parallel arrays. Only literal
/// pieces are ever trimmed; slots keep their rendered content untouched.
pub fn clean_empty_multi_delimiters(
  pieces : Array[String],
  is_literal : Array[Bool],
  is_multi : Array[Bool],
) -> Unit {
  let n = pieces.length()
  let mut i = 0
  while i < n {
    if is_multi[i] && pieces[i] == "" {
      let mut handled = false
      // Case A: leading separator to the left.
      let mut j = i - 1
      while j >= 0 && pieces[j] == "" {
        j = j - 1
      }
      if j >= 0 && is_literal[j] {
        match trim_trailing_separator(pieces[j]) {
          Some(trimmed) => {
            pieces[j] = trimmed
            handled = true
          }
          None => ()
        }
      }
      // Case B: trailing separator to the right.
      if !handled {
        let mut k = i + 1
        while k < n && pieces[k] == "" {
          k = k + 1
        }
        if k < n && is_literal[k] {
          match trim_leading_separator(pieces[k]) {
            Some(trimmed) => pieces[k] = trimmed
            None => ()
          }
        }
      }
    }
    i = i + 1
  }
}
