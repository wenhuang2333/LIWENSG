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
fn jstr(value : String) -> @json.Json {
  @json.Json::string(value)
}

///|
fn jnum(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn jnum32(value : Int32) -> @json.Json {
  @json.Json::number(value.to_double())
}

///|
fn jbool(value : Bool) -> @json.Json {
  @json.Json::boolean(value)
}

///|
fn jnull() -> @json.Json {
  @json.Json::null()
}

///|
fn jobj(pairs : Array[(String, @json.Json)]) -> @json.Json {
  let map : Map[String, @json.Json] = Map([])
  for pair in pairs {
    map.set(pair.0, pair.1)
  }
  @json.Json::object(map)
}

///|
fn jarr(items : Array[@json.Json]) -> @json.Json {
  @json.Json::array(items)
}
