///|
priv struct FuzzRng {
  mut state : UInt32
}

///|
fn FuzzRng::new(seed : Int32) -> FuzzRng {
  let u = seed.reinterpret_as_uint()
  // Mix seed with golden-ratio constant to spread sequential seeds 1, 2, 3...
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn FuzzRng::next_u32(self : FuzzRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn FuzzRng::next_int(self : FuzzRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn FuzzRng::chance(
  self : FuzzRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] FuzzRng::pick(self : FuzzRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
fn fuzz_seed_count() -> Int32 {
  match @driver.get_env("AXIOM_FUZZ_SEEDS") {
    Some(raw) => {
      let trimmed = raw.trim().to_owned()
      if trimmed.length() == 0 {
        return 40
      }
      let mut acc = 0
      let mut ok = true
      for ch in trimmed {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10 + (ch.to_int() - '0'.to_int())
        } else {
          ok = false
          break
        }
      }
      if ok && acc > 0 {
        acc
      } else {
        40
      }
    }
    None => 40
  }
}

///|
async fn fuzz_reset_pg_public_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
fn fuzz_sort_strings(xs : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for x in xs {
    out.push(x)
  }
  out.sort()
  out
}

///|
fn fuzz_join_strings(xs : Array[String]) -> String {
  "[" + xs.join(", ") + "]"
}

///|
fn fuzz_sql_value_str(v : @driver.SqlValue) -> String {
  match v {
    @driver.SqlValue::Null => "NULL"
    @driver.SqlValue::Int(i) => i.to_string()
    @driver.SqlValue::Float(f) => f.to_string()
    @driver.SqlValue::Decimal(d) => "dec(" + d.to_string() + ")"
    @driver.SqlValue::Text(s) => "\"" + s + "\""
    @driver.SqlValue::Bool(b) => if b { "true" } else { "false" }
    @driver.SqlValue::Bytes(b) => "bytes(" + b.length().to_string() + ")"
  }
}

///|
fn fuzz_sql_value_eq(a : @driver.SqlValue, b : @driver.SqlValue) -> Bool {
  match (a, b) {
    (@driver.SqlValue::Null, @driver.SqlValue::Null) => true
    (@driver.SqlValue::Int(x), @driver.SqlValue::Int(y)) => x == y
    (@driver.SqlValue::Float(x), @driver.SqlValue::Float(y)) => x == y
    (@driver.SqlValue::Decimal(x), @driver.SqlValue::Decimal(y)) => x == y
    (@driver.SqlValue::Text(x), @driver.SqlValue::Text(y)) => x == y
    (@driver.SqlValue::Bool(x), @driver.SqlValue::Bool(y)) => x == y
    (@driver.SqlValue::Bytes(x), @driver.SqlValue::Bytes(y)) => x == y
    _ => false
  }
}
