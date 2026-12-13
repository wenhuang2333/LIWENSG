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
fn mj_str(value : String) -> @json.Json {
  @json.Json::string(value)
}

///|
fn mj_int(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn mj_int32(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn mj_bool(value : Bool) -> @json.Json {
  @json.Json::boolean(value)
}

///|
fn mj_null() -> @json.Json {
  @json.Json::null()
}

///|
fn mj_obj(pairs : Array[(String, @json.Json)]) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  for pair in pairs {
    map.set(pair.0, pair.1)
  }
  @json.Json::object(map)
}

///|
fn mj_arr(items : Array[@json.Json]) -> @json.Json {
  @json.Json::array(items)
}

///|
/// Look up a field on a JSON object; `None` for non-objects and missing keys.
fn mj_field(json : @json.Json, key : String) -> @json.Json? {
  match json {
    @json.Json::Object(map) => map.get(key)
    _ => None
  }
}

///|
fn mj_as_string(json : @json.Json) -> String? {
  match json {
    @json.Json::String(value) => Some(value)
    _ => None
  }
}

///|
fn mj_as_bool(json : @json.Json) -> Bool? {
  match json {
    @json.Json::True => Some(true)
    @json.Json::False => Some(false)
    _ => None
  }
}

///|
fn mj_as_number(json : @json.Json) -> Double? {
  match json {
    @json.Json::Number(value, ..) => Some(value)
    _ => None
  }
}

///|
fn mj_as_array(json : @json.Json) -> Array[@json.Json]? {
  match json {
    @json.Json::Array(items) => Some(items)
    _ => None
  }
}

///|
fn mj_string_array(json : @json.Json) -> Array[String]? {
  match mj_as_array(json) {
    Some(items) => {
      let out : Array[String] = Array()
      for item in items {
        match mj_as_string(item) {
          Some(value) => out.push(value)
          None => return None
        }
      }
      Some(out)
    }
    None => None
  }
}

///|
fn mj_get_string(args : @json.Json, key : String) -> String? {
  match mj_field(args, key) {
    Some(value) => mj_as_string(value)
    None => None
  }
}

///|
fn mj_get_bool(args : @json.Json, key : String, default : Bool) -> Bool {
  match mj_field(args, key) {
    Some(value) =>
      match mj_as_bool(value) {
        Some(flag) => flag
        None => default
      }
    None => default
  }
}

///|
fn mj_get_int(args : @json.Json, key : String, default : Int32) -> Int32 {
  match mj_field(args, key) {
    Some(value) =>
      match mj_as_number(value) {
        Some(number) => number.to_int()
        None => default
      }
    None => default
  }
}
