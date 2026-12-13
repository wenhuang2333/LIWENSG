///|
/// One metavariable binding produced by a successful match.
#derive(Eq, @debug.Debug)
pub(all) enum Capture {
  /// A single node captured by `$NAME`.
  Single(Int32)
  /// A variadic capture (`$$$NAME`) spanning zero or more sibling nodes.
  Multi(nodes~ : Array[Int32], span~ : @cst.ByteSpan?, separator~ : String?)
  /// A single metavariable embedded in a raw token payload (for example
  /// `#derive($PRE, Show)` where the attribute payload is one opaque leaf).
  RawText(text~ : String)
  /// A variadic metavariable embedded in a comma-separated raw payload.
  RawMulti(items~ : Array[String])
}

///|
pub fn Capture::nodes(self : Capture) -> Array[Int32] {
  match self {
    Single(id) => [id]
    Multi(nodes~, ..) => nodes.copy()
    RawText(_) | RawMulti(_) => []
  }
}

///|
pub fn Capture::is_multi(self : Capture) -> Bool {
  match self {
    Single(_) | RawText(_) => false
    Multi(_) | RawMulti(_) => true
  }
}

///|
/// True when the capture bound zero nodes / items.
pub fn Capture::is_empty_multi(self : Capture) -> Bool {
  match self {
    Single(_) | RawText(_) => false
    Multi(nodes~, ..) => nodes.is_empty()
    RawMulti(items~) => items.is_empty()
  }
}

///|
/// Textual value of a raw payload capture, if any.
pub fn Capture::raw_text(self : Capture) -> String? {
  match self {
    RawText(text~) => Some(text)
    RawMulti(items~) => Some(items.join(","))
    _ => None
  }
}

///|
priv struct TrailEntry {
  name : String
  prev : Capture?
}

///|
/// Trail-based metavariable environment. Bindings are recorded on a trail so
/// rollback is O(number of bindings made), never a map clone.
pub struct MetaEnv {
  priv bindings : Map[String, Capture]
  priv trail : Array[TrailEntry]
  priv mut epoch : UInt32
}

///|
pub fn MetaEnv::new() -> MetaEnv {
  { bindings: Map([]), trail: [], epoch: 0, }
}

///|
/// O(1) checkpoint (the current trail length).
pub fn MetaEnv::checkpoint(self : MetaEnv) -> Int32 {
  self.trail.length()
}

///|
/// Undo every binding recorded after `cp`.
pub fn MetaEnv::rollback(self : MetaEnv, cp : Int32) -> Unit {
  while self.trail.length() > cp {
    let entry = self.trail.pop().unwrap()
    match entry.prev {
      Some(prev) => self.bindings.set(entry.name, prev)
      None => self.bindings.remove(entry.name)
    }
  }
  self.epoch = self.epoch + 1U
}

///|
pub fn MetaEnv::bind(self : MetaEnv, name : String, capture : Capture) -> Unit {
  let prev = self.bindings.get(name)
  self.trail.push({ name, prev, })
  self.bindings.set(name, capture)
  self.epoch = self.epoch + 1U
}

///|
pub fn MetaEnv::lookup(self : MetaEnv, name : String) -> Capture? {
  self.bindings.get(name)
}

///|
pub fn MetaEnv::is_bound(self : MetaEnv, name : String) -> Bool {
  self.bindings.contains(name)
}

///|
pub fn MetaEnv::binding_count(self : MetaEnv) -> Int32 {
  self.bindings.length().to_int()
}

///|
pub fn MetaEnv::epoch(self : MetaEnv) -> UInt32 {
  self.epoch
}

///|
pub fn MetaEnv::snapshot(self : MetaEnv) -> Map[String, Capture] {
  self.bindings.copy()
}

///|
pub fn MetaEnv::each(self : MetaEnv, f : (String, Capture) -> Unit) -> Unit {
  for k, v in self.bindings {
    f(k, v)
  }
}

///|
/// Cooperative step budget shared by one top-level rule evaluation.
pub struct MatchBudget {
  mut steps_left : Int32
  mut exceeded : Bool
}

///|
pub fn MatchBudget::new(steps~ : Int32 = 10_000) -> MatchBudget {
  { steps_left: steps, exceeded: false, }
}

///|
/// Consume one step. Returns false once the budget is exhausted.
pub fn MatchBudget::tick(self : MatchBudget) -> Bool {
  if self.steps_left <= 0 {
    self.exceeded = true
    false
  } else {
    self.steps_left = self.steps_left - 1
    true
  }
}
