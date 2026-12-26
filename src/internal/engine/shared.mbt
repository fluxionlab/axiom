// A map that costs nothing to copy: each rule of a layer is done over rows of its own, and there may be as many
// rules as rows.

///|
/// Goes through what is in it in the order in which it was put there first, as `Map` does.
priv struct Shared[K, V] {
  mut nth : @hashmap.HashMap[K, Int32]
  mut all : @vector.Vector[(K, V)]
}

///|
fn[K, V] Shared::new() -> Shared[K, V] {
  { nth: @hashmap.HashMap::empty(), all: @vector.Vector::empty(), }
}

///|
/// What is put into the one does not come into the other.
fn[K, V] Shared::copy(self : Shared[K, V]) -> Shared[K, V] {
  { nth: self.nth, all: self.all, }
}

///|
fn[K : Eq + Hash, V] Shared::get(self : Shared[K, V], key : K) -> V? {
  match self.nth.get(key) {
    Some(nth) => Some(self.all[nth].1)
    None => None
  }
}

///|
#alias("_[_]")
fn[K : Eq + Hash, V] Shared::at(self : Shared[K, V], key : K) -> V {
  self.all[self.nth[key]].1
}

///|
/// The how manieth it is.
fn[K : Eq + Hash, V] Shared::place(self : Shared[K, V], key : K) -> Int32? {
  self.nth.get(key)
}

///|
fn[K, V] Shared::by_place(self : Shared[K, V], nth : Int32) -> (K, V) {
  self.all[nth]
}

///|
fn[K : Eq + Hash, V] Shared::contains(self : Shared[K, V], key : K) -> Bool {
  self.nth.contains(key)
}

///|
#alias("_[_]=_")
fn[K : Eq + Hash, V] Shared::set(
  self : Shared[K, V],
  key : K,
  value : V,
) -> Unit {
  match self.nth.get(key) {
    Some(nth) => self.all = self.all.set(nth, (key, value))
    None => {
      self.nth = self.nth.insert(key, self.all.length())
      self.all = self.all.push((key, value))
    }
  }
}

///|
fn[K, V] Shared::length(self : Shared[K, V]) -> Int32 {
  self.all.length()
}

///|
fn[K, V] Shared::is_empty(self : Shared[K, V]) -> Bool {
  self.all.is_empty()
}

///|
fn[K, V] Shared::iter(self : Shared[K, V]) -> Iter[(K, V)] {
  self.all.iter()
}

///|
fn[K, V] Shared::keys(self : Shared[K, V]) -> Iter[K] {
  self.all.iter().map(one => one.0)
}

///|
fn[K, V] Shared::iter2(self : Shared[K, V]) -> Iter2[K, V] {
  let all = self.all.iter()
  Iter2(Iter(() => all.next(), size_hint=self.all.length()))
}
