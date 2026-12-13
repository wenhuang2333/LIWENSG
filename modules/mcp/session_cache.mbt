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
// In-memory draft cache for `sg_tx_preview` -> `sg_tx_commit`
// ---------------------------------------------------------------------------
//
// A preview is only an in-memory `PreparedTx`; nothing touches disk until the
// agent explicitly acknowledges `expected_hashes` through `sg_tx_commit`.
// Drafts live for 15 minutes and at most 16 stay resident.

///|
pub const SESSION_TTL_SEC : Int64 = 900

///|
pub const SESSION_MAX_DRAFTS : Int32 = 16

///|
pub(all) struct SessionDraft {
  tx_id : String
  prepared : @tx.PreparedTx
  expected_hashes : Map[String, String]
  created_at_nanos : Int64
}

///|
pub struct SessionCache {
  drafts : Map[String, SessionDraft]
}

///|
pub fn SessionCache::new() -> SessionCache {
  { drafts: Map([]), }
}

///|
pub fn SessionCache::length(self : SessionCache) -> Int32 {
  self.drafts.length().to_int()
}

///|
/// Drop every draft older than the TTL.
fn SessionCache::prune(self : SessionCache, now_nanos : Int64) -> Unit {
  let ttl = SESSION_TTL_SEC * 1_000_000_000
  let expired : Array[String] = Array()
  for tx_id, draft in self.drafts {
    if now_nanos - draft.created_at_nanos >= ttl {
      expired.push(tx_id)
    }
  }
  for tx_id in expired {
    self.drafts.remove(tx_id)
  }
}

///|
/// Insert a draft, evicting the oldest one when the cache is full.
pub fn SessionCache::insert(
  self : SessionCache,
  draft : SessionDraft,
  now_nanos : Int64,
) -> Unit {
  self.prune(now_nanos)
  if self.drafts.length().to_int() >= SESSION_MAX_DRAFTS &&
    !self.drafts.contains(draft.tx_id) {
    let mut oldest_id = ""
    let mut oldest_at : Int64 = 0
    let mut first = true
    for tx_id, existing in self.drafts {
      if first || existing.created_at_nanos < oldest_at {
        oldest_at = existing.created_at_nanos
        oldest_id = tx_id
        first = false
      }
    }
    if oldest_id != "" {
      self.drafts.remove(oldest_id)
    }
  }
  self.drafts.set(draft.tx_id, draft)
}

///|
/// Fetch a draft at an explicit clock value. Expired drafts are removed
/// immediately so a stale `tx_id` yields `TX_NOT_FOUND_OR_EXPIRED`.
pub fn SessionCache::get_at(
  self : SessionCache,
  tx_id : String,
  now_nanos : Int64,
) -> SessionDraft? {
  let ttl = SESSION_TTL_SEC * 1_000_000_000
  match self.drafts.get(tx_id) {
    Some(draft) =>
      if now_nanos - draft.created_at_nanos >= ttl {
        self.drafts.remove(tx_id)
        None
      } else {
        Some(draft)
      }
    None => None
  }
}

///|
pub fn SessionCache::get(self : SessionCache, tx_id : String) -> SessionDraft? {
  self.get_at(tx_id, @liwensg_native.now_nanos())
}

///|
pub fn SessionCache::remove(self : SessionCache, tx_id : String) -> Unit {
  self.drafts.remove(tx_id)
}
