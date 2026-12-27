// Two applications that do not say the same are never taken for one.

///|
priv struct Kind {
  text : String
}

///|
impl @m.Choice for Kind with fn text(self) {
  self.text
}

///|
priv struct Sheet {
  a : @m.Field[Sheet, Int64, @m.Fixed]
  b : @m.Field[Sheet, Int64, @m.Fixed]
  kind : @m.Field[Sheet, Kind, @m.Fixed]
  no : @m.Field[Sheet, Int64, @m.Stamped]
}

///|
/// One entity, in which each of these can be said otherwise.
fn sheets(
  kinds~ : Array[String] = ["one", "two"],
  key_of~ : (Sheet) -> Array[@m.Col[Sheet]] = s => [s.a.col(), s.b.col()],
  within~ : (@m.Col[Sheet], @m.Col[Sheet]) -> Array[@m.Col[Sheet]] = (a, b) => {
    [a, b]
  },
  code~ : String = "there_already",
) -> Array[@m.Module] {
  let sheet_pen : @m.Pen[Sheet] = @m.pen(
    @m.name("Sheet"),
    c => {
      let a = c.col("a", @m.int)
      let b = c.col("b", @m.int)
      {
        a,
        b,
        kind: c.col("kind", @m.one_of(kinds.map(text => { text, }))),
        no: c.sequence("no", within=within(a.col(), b.col())),
      }
    },
    keys=s => [@m.key(key_of(s), or_refuse=@m.refusal(code, status=409))],
  )
  let sheet : @m.Entity[Sheet] = sheet_pen.entity()
  [@m.module_("sheets", [sheet.part()])]
}

///|
fn print_of(modules : Array[@m.Module]) -> String {
  let cap = @kernel.Cap::mint()
  @check.program(@m.plans_of_modules(modules, cap)).fingerprint
}

///|
/// It has this number, said as deep down as this among others.
fn has_been(
  b : @m.Host[Bulb, Turned],
  n : Int64,
  deep : Int32,
) -> @m.Expr[Bulb, Turned, Bool] {
  let mut all = b[bulb.f.times].equals(@m.lit(n))
  for i in 0..<deep {
    all = all | b[bulb.f.times].equals(@m.lit(i.to_int64()))
  }
  all
}

///|
/// A rule that sets this number, for the bulbs that have that one.
fn sets_to(n : Int64, has~ : Int64 = 0, deep~ : Int32 = 0) -> Array[@m.Module] {
  [
    ..bulbs([]),
    turned(i => {
      [
        @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
          @m.when(
            has_been(b, has, deep),
            bulb_pen.apply(b.set(bulb.f.times, @m.lit(n))),
          ).otherwise(@m.skip(why="it has another"))
        }),
      ]
    }),
  ]
}

///|
test "two applications that differ in one thing alone have two fingerprints" {
  let big = 9007199254740992L
  let same_ones = [
    ("a number a rule sets", sets_to(big), sets_to(big + 1L)),
    ("a number a rule asks for", sets_to(1, has=big), sets_to(1, has=big + 1L)),
    (
      "a number deep down in a condition",
      sets_to(1, has=big, deep=60),
      sets_to(1, has=big + 1L, deep=60),
    ),
    ("where a choice ends", sheets(kinds=["a,b"]), sheets(kinds=["a", "b"])),
    ("a quote in a choice", sheets(kinds=["a\",\"b"]), sheets(kinds=["a", "b"])),
    ("the order of a key", sheets(), sheets(key_of=s => [s.b.col(), s.a.col()])),
    (
      "the order of what is counted within",
      sheets(),
      sheets(within=(a, b) => [b, a]),
    ),
    ("the code of a refusal", sheets(), sheets(code="there_alread")),
  ]
  let one = []
  for x in same_ones {
    if print_of(x.1) == print_of(x.2) {
      one.push(x.0)
    }
  }
  assert_eq(one, [])
  assert_eq(print_of(sheets()), print_of(sheets()))
}
