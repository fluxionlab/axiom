// What a decision computes itself with values that have a type of their own. As in a rule, what is
// beyond the largest number ends the dispatch and is never cut down to a smaller one.

///|
fn kept(n : @bigint.BigInt) -> Int64 raise {
  guard n >= @bigint.BigInt::from_int64(@int64.MIN_VALUE) &&
    n <= @bigint.BigInt::from_int64(@int64.MAX_VALUE) else {
    raise @code.Misused(
      "the result is beyond the largest number that can be kept",
    )
  }
  n.to_int64()
}

///|
/// Both without their points, told to the same number of digits after it, the greater of the two.
fn aligned(a : Decimal, b : Decimal) -> (@bigint.BigInt, @bigint.BigInt, Int32) {
  let scale = if a.scale > b.scale { a.scale } else { b.scale }
  let to = (d : Decimal) => {
    let mut n = @bigint.BigInt::from_int64(d.units)
    for _ in d.scale..<scale {
      n = n * 10N
    }
    n
  }
  (to(a), to(b), scale)
}

///|
/// Told to as many digits after the point as the one that has more of them.
pub fn Decimal::plus(self : Decimal, other : Decimal) -> Decimal raise {
  let (a, b, scale) = aligned(self, other)
  { units: kept(a + b), scale, }
}

///|
pub fn Decimal::minus(self : Decimal, other : Decimal) -> Decimal raise {
  let (a, b, scale) = aligned(self, other)
  { units: kept(a - b), scale, }
}

///|
pub fn Decimal::times(self : Decimal, n : Int64) -> Decimal raise {
  let units = @bigint.BigInt::from_int64(self.units) *
    @bigint.BigInt::from_int64(n)
  { ..self, units: kept(units), }
}

///|
/// Divided by a whole number, and which way what does not come out even goes: `Down` is towards the
/// smaller number, below zero too, as it is in a rule.
pub fn Decimal::over(
  self : Decimal,
  n : Int64,
  round~ : Round,
) -> Decimal raise {
  guard n != 0 else { raise @code.Misused("a number is divided by zero") }
  // Below, the divisor is always above zero.
  let (a, n) = if n < 0 {
    (-@bigint.BigInt::from_int64(self.units), -@bigint.BigInt::from_int64(n))
  } else {
    (@bigint.BigInt::from_int64(self.units), @bigint.BigInt::from_int64(n))
  }
  let toward_zero = a / n
  let down = if a % n < 0N { toward_zero - 1N } else { toward_zero }
  let left = a - down * n
  let up = match round {
    Down => false
    Up => left > 0N
    HalfEven => {
      let twice = left * 2N
      twice > n || (twice == n && down % 2N != 0N)
    }
  }
  { ..self, units: kept(if up { down + 1N } else { down }), }
}

///|
/// 1.5 and 1.50 are the same number.
pub impl Eq for Decimal with fn equal(a, b) {
  Compare::compare(a, b) == 0
}

///|
pub impl Compare for Decimal with fn compare(a, b) {
  let (a, b, _) = aligned(a, b)
  a.compare(b)
}

///|
/// However much is added to forever, it stays; what goes beyond it is forever.
pub fn Time::plus(self : Time, by : Span) -> Time raise {
  let top = @int64.MAX_VALUE
  if self.ms == top || (by.ms > 0 && self.ms > top - by.ms) {
    { ms: top, }
  } else {
    {
      ms: kept(
        @bigint.BigInt::from_int64(self.ms) + @bigint.BigInt::from_int64(by.ms),
      ),
    }
  }
}

///|
pub fn Time::since(self : Time, earlier : Time) -> Span raise {
  {
    ms: kept(
      @bigint.BigInt::from_int64(self.ms) -
      @bigint.BigInt::from_int64(earlier.ms),
    ),
  }
}
