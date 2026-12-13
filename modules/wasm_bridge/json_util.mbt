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
fn wj_str(value : String) -> @json.Json {
  @json.Json::string(value)
}

///|
fn wj_int(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn wj_int32(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn wj_bool(value : Bool) -> @json.Json {
  @json.Json::boolean(value)
}

///|
fn wj_null() -> @json.Json {
  @json.Json::null()
}

///|
fn wj_obj(pairs : Array[(String, @json.Json)]) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  for pair in pairs {
    map.set(pair.0, pair.1)
  }
  @json.Json::object(map)
}

///|
fn wj_arr(items : Array[@json.Json]) -> @json.Json {
  @json.Json::array(items)
}

///|
fn wj_field(json : @json.Json, key : String) -> @json.Json? {
  match json {
    @json.Json::Object(map) => map.get(key)
    _ => None
  }
}

///|
fn wj_string(json : @json.Json) -> String? {
  match json {
    @json.Json::String(value) => Some(value)
    _ => None
  }
}

///|
fn wj_bool_of(json : @json.Json) -> Bool? {
  match json {
    @json.Json::True => Some(true)
    @json.Json::False => Some(false)
    _ => None
  }
}

///|
fn wj_number(json : @json.Json) -> Double? {
  match json {
    @json.Json::Number(value, ..) => Some(value)
    _ => None
  }
}

///|
fn wj_get_string(req : @json.Json, key : String) -> String? {
  match wj_field(req, key) {
    Some(value) => wj_string(value)
    None => None
  }
}

///|
fn wj_get_bool(req : @json.Json, key : String, default : Bool) -> Bool {
  match wj_field(req, key) {
    Some(value) =>
      match wj_bool_of(value) {
        Some(flag) => flag
        None => default
      }
    None => default
  }
}

///|
fn wj_get_int(req : @json.Json, key : String, default : Int32) -> Int32 {
  match wj_field(req, key) {
    Some(value) =>
      match wj_number(value) {
        Some(number) => number.to_int()
        None => default
      }
    None => default
  }
}
