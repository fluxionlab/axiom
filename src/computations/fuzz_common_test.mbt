///|
/// Shared deterministic `mulberry32` PRNG, seed-count configuration (`AXIOM_FUZZ_SEEDS`),
/// PostgreSQL schema reset helper, and SQL value comparison utilities for computation
/// generative fuzz test suites (`computation_generative_fuzz_test.mbt` and
/// `event_computation_generative_fuzz_test.mbt`).
priv struct CompFuzzRng {
  mut state : UInt32
}

///|
fn CompFuzzRng::new(seed : Int32) -> CompFuzzRng {
  let u = seed.reinterpret_as_uint()
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn CompFuzzRng::next_u32(self : CompFuzzRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn CompFuzzRng::next_int(self : CompFuzzRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn CompFuzzRng::chance(
  self : CompFuzzRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] CompFuzzRng::pick(self : CompFuzzRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
fn comp_fuzz_seed_count() -> Int32 {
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
async fn comp_fuzz_reset_pg_schema(
  pg : &@driver.DatabaseDriver,
) -> Unit raise Error {
  let _ = pg.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
fn comp_fuzz_approx_eq(a : Double, b : Double) -> Bool {
  let diff = if a >= b { a - b } else { b - a }
  diff <= 0.000001
}

///|
fn comp_fuzz_sql_eq(a : @driver.SqlValue?, b : @driver.SqlValue?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(@driver.SqlValue::Null), Some(@driver.SqlValue::Null)) => true
    (None, Some(@driver.SqlValue::Null))
    | (Some(@driver.SqlValue::Null), None) => true
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Int(y))) => x == y
    (Some(@driver.SqlValue::Float(x)), Some(@driver.SqlValue::Float(y))) =>
      comp_fuzz_approx_eq(x, y)
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Float(y))) =>
      comp_fuzz_approx_eq(x.to_double(), y)
    (Some(@driver.SqlValue::Float(x)), Some(@driver.SqlValue::Int(y))) =>
      comp_fuzz_approx_eq(x, y.to_double())
    (Some(@driver.SqlValue::Decimal(x)), Some(@driver.SqlValue::Decimal(y))) =>
      x.numeric_eq(y)
    (Some(@driver.SqlValue::Bool(x)), Some(@driver.SqlValue::Bool(y))) => x == y
    (Some(@driver.SqlValue::Bool(x)), Some(@driver.SqlValue::Int(y))) =>
      x == (y != 0L)
    (Some(@driver.SqlValue::Int(x)), Some(@driver.SqlValue::Bool(y))) =>
      (x != 0L) == y
    (Some(@driver.SqlValue::Text(x)), Some(@driver.SqlValue::Text(y))) => x == y
    _ => false
  }
}

///|
fn comp_fuzz_sql_fmt(v : @driver.SqlValue?) -> String {
  match v {
    None => "None"
    Some(@driver.SqlValue::Null) => "Null"
    Some(@driver.SqlValue::Int(i)) => "Int(" + i.to_string() + ")"
    Some(@driver.SqlValue::Float(f)) => "Float(" + f.to_string() + ")"
    Some(@driver.SqlValue::Decimal(d)) => "Decimal(" + d.to_string() + ")"
    Some(@driver.SqlValue::Bool(b)) => "Bool(" + b.to_string() + ")"
    Some(@driver.SqlValue::Text(s)) => "Text(\"" + s + "\")"
    Some(@driver.SqlValue::Bytes(bs)) =>
      "Bytes(" + bs.length().to_string() + ")"
  }
}

///|
fn comp_fuzz_recent_ops(op_log : Array[String], limit : Int32) -> String {
  let n = op_log.length()
  let start = if n > limit { n - limit } else { 0 }
  let slice : Array[String] = []
  for i = start; i < n; i = i + 1 {
    slice.push(op_log[i])
  }
  "[" + slice.join("; ") + "]"
}

///|
fn comp_fuzz_sql_text(v : @driver.SqlValue?) -> String {
  match v {
    Some(@driver.SqlValue::Text(s)) => s
    _ => ""
  }
}

///|
fn comp_fuzz_sql_bool(v : @driver.SqlValue?) -> Bool {
  match v {
    Some(@driver.SqlValue::Bool(b)) => b
    Some(@driver.SqlValue::Int(i)) => i != 0L
    _ => false
  }
}

///|
fn comp_fuzz_sql_double(v : @driver.SqlValue?) -> Double {
  match v {
    Some(@driver.SqlValue::Float(f)) =>
      if f.is_nan() || f.is_inf() {
        0.0
      } else {
        f
      }
    Some(@driver.SqlValue::Int(i)) => i.to_double()
    _ => 0.0
  }
}

///|
fn comp_fuzz_sql_int_opt(v : @driver.SqlValue?) -> Int64? {
  match v {
    Some(@driver.SqlValue::Int(i)) => Some(i)
    Some(@driver.SqlValue::Float(f)) => Some(f.to_int64())
    _ => None
  }
}

///|
fn comp_fuzz_sort_strings(xs : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for x in xs {
    out.push(x)
  }
  out.sort()
  out
}
