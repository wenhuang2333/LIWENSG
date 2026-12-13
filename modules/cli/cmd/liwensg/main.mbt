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
fn print_exact(text : String) -> Unit {
  if text == "" {
    return
  }
  let body = if text.has_suffix("\n") {
    text[0:text.length() - 1].to_owned()
  } else {
    text
  }
  println(body)
}

///|
fn main {
  let raw = @env.args()
  let argv : Array[String] = Array()
  let mut i = 1
  while i < raw.length() {
    argv.push(raw[i])
    i = i + 1
  }
  let cwd = match @env.current_dir() {
    Some(value) => value
    None => "."
  }
  let result = @liwensg_cli.run_cli(argv, cwd)
  print_exact(result.stdout)
  if result.stderr != "" {
    let body = if result.stderr.has_suffix("\n") {
      result.stderr[0:result.stderr.length() - 1].to_owned()
    } else {
      result.stderr
    }
    eprintln(body)
  }
  @env.exit(result.code)
}
