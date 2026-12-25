///|
/// Later than any moment. However much is added to it, it stays.
let forever : Int64 = 9223372036854775807L

///|
let too_large = "the result is beyond the largest number that can be kept"

///|
fn plus(a : Int64, b : Int64) -> Int64 raise Short {
  let out = a + b
  // Only two of one sign can go beyond, and then the sign turns.
  guard (a < 0L) != (b < 0L) || (out < 0L) == (a < 0L) else {
    raise Wrong(too_large)
  }
  out
}

///|
fn minus(a : Int64, b : Int64) -> Int64 raise Short {
  let out = a - b
  guard (a < 0L) == (b < 0L) || (out < 0L) == (a < 0L) else {
    raise Wrong(too_large)
  }
  out
}

///|
fn times(a : Int64, b : Int64) -> Int64 raise Short {
  if a == 0L || b == 0L {
    return 0L
  }
  let out = a * b
  // The smallest number has no opposite, so dividing by -1 would not show it.
  guard !(b == -1L && a == -a) && out / b == a else { raise Wrong(too_large) }
  out
}

///|
fn later(at : Int64, by : Int64) -> Int64 raise Short {
  if at == forever || (by > 0L && at > forever - by) {
    forever
  } else {
    plus(at, by)
  }
}

///|
/// `n` is not zero.
fn over(a : Int64, n : Int64, round : @plan.Round) -> Int64 raise Short {
  guard !(n == -1L && a == -a && a != 0L) else { raise Wrong(too_large) }
  let q = a / n
  let left = a % n
  if left == 0L {
    return q
  }
  // Which way zero lies from the exact result.
  let positive = (a < 0L) == (n < 0L)
  let away = if positive { q + 1L } else { q - 1L }
  match round {
    Down => if positive { q } else { away }
    Up => if positive { away } else { q }
    HalfEven => {
      let (part, rest) = (size(left), size(n) - size(left))
      if part > rest || (part == rest && q % 2L != 0L) {
        away
      } else {
        q
      }
    }
  }
}

///|
fn size(n : Int64) -> UInt64 {
  if n < 0L {
    0UL - n.reinterpret_as_uint64()
  } else {
    n.reinterpret_as_uint64()
  }
}
