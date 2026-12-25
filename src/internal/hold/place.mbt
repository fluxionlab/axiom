///|
/// Where something stands in the one order in which everything is locked. Two dispatches that keep
/// to it never wait for each other in a circle.
priv enum Place {
  First(Int64)
  Door(Int32, Int32)
  Key(Int64)
  Row(@plan.RowKey)
}

///|
fn Place::class(self : Place) -> Int32 {
  match self {
    First(_) => 0
    Door(_, _) => 1
    Key(_) => 2
    Row(_) => 3
  }
}

///|
fn Place::before(self : Place, other : Place) -> Bool {
  match (self, other) {
    (First(a), First(b)) | (Key(a), Key(b)) => a < b
    (Door(a, b), Door(c, d)) => a < c || (a == c && b < d)
    (Row(a), Row(b)) => a.before(b)
    _ => self.class() < other.class()
  }
}

///|
/// The number that stands for a name among the advisory locks. Two names with one number only wait
/// for each other for nothing.
fn number_of(schema : String, name : String) -> Int64 {
  let mut out = 0UL
  for c in @digest.sha256_hex("\{schema} \{name}")[:16] {
    out = (out << 4) | nibble(c).to_uint64()
  }
  out.reinterpret_as_int64()
}

///|
fn small_number(name : String) -> Int32 {
  let mut out = 0U
  for c in @digest.sha256_hex(name)[:8] {
    out = (out << 4) | nibble(c).reinterpret_as_uint()
  }
  out.reinterpret_as_int()
}

///|
fn nibble(c : Char) -> Int32 {
  if c is ('0'..<='9') {
    c.to_int() - '0'.to_int()
  } else {
    c.to_int() - 'a'.to_int() + 10
  }
}
