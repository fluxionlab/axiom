// A row is counted to the one that has the same in some columns.

///|
priv struct Tray[T] {
  a : @m.Field[Tray[T], T, @m.Fixed]
  b : @m.Field[Tray[T], Int64, @m.Fixed]
  here : @m.Field[Tray[T], Glow, @m.Staged]
  many : @m.Field[Tray[T], Int64, @m.Derived]
}

///|
priv struct Seed[T] {
  a : @m.Field[Seed[T], T, @m.Fixed]
  b : @m.Field[Seed[T], Int64, @m.Fixed]
}

///|
/// Says of a column of a row of `E`, which refers to a warden, whose it is.
type Whose[E, T] = (
  @m.Columns[E],
  @m.Field[E, T, @m.Fixed],
  @m.Field[E, @m.Id[Warden], @m.Link],
) -> @m.Field[E, T, @m.Fixed]

///|
fn[T] trays(
  ty : @m.Type[T],
  keys : (Tray[T]) -> Array[@m.Key[Tray[T]]],
  of_one~ : Bool = false,
  of_tray~ : Whose[Tray[T], T] = (_, a, _) => a,
  of_seed~ : Whose[Seed[T], T] = (_, a, _) => a,
) -> Array[@m.Module] {
  let tray_pen : @m.Pen[Tray[T]] = @m.pen(
    @m.name("Tray"),
    c => {
      a: of_tray(c, c.col("a", ty), c.refers("warden_id", warden.name)),
      b: c.col("b", @m.int),
      here: c.state("here", all=[On, Off], born=[On]),
      many: c.derived("many", @m.int),
    },
    keys~,
  )
  let tray : @m.Entity[Tray[T]] = tray_pen.entity()
  let seed_pen : @m.Pen[Seed[T]] = @m.pen(@m.name("Seed"), c => {
    a: of_seed(c, c.col("a", ty), c.refers("warden_id", warden.name)),
    b: c.col("b", @m.int),
  })
  let seed : @m.Entity[Seed[T]] = seed_pen.entity()
  [
    @m.module_("trays", [tray.part(), seed.part(), warden.part()], wires=w => {
      w.compute(
        tray.f.many,
        @m.count(
          seed,
          by=@m.alike(
            seed.f.a.is_in(tray.f.a),
            more=if of_one { [] } else { [seed.f.b.is_in(tray.f.b)] },
          ),
        ),
      )
    }),
  ]
}

///|
let there_already : @m.Refusal = @m.refusal("there_already")

///|
/// Refused in full for a tray that is told by these.
fn no_key(columns : String) -> Array[String] {
  [
    "C8 Tray.many: is computed from each Seed that has the same \{columns}, and that is no key of a Tray in every state, so there may be several: write a key([..]) of just these columns, without while_",
  ]
}

///|
fn hidden() -> Array[String] {
  [
    "C8 Tray.many: is computed from each Seed that has the same a, which is personal or secret: what is counted would tell it. Group them by a column that is neither, or by a reference",
  ]
}

///|
let told_alike : Array[Example] = [
  yes(
    "alike",
    "a key of the same columns, in whichever order",
    trays(@m.int, f => [@m.key([f.b.col(), f.a.col()], or_refuse=there_already)]),
  ),
  no("alike_no_key", "no key at all", trays(@m.int, _ => []), no_key("a, b")),
  no(
    "alike_more",
    "a key that takes one column more",
    trays(
      @m.int,
      f => [@m.key([f.a.col(), f.b.col()], or_refuse=there_already)],
      of_one=true,
    ),
    no_key("a"),
  ),
  no(
    "alike_in_a_state",
    "a key of which there may be two as soon as one is off",
    trays(@m.int, f => {
      [
        @m.key(
          [f.a.col(), f.b.col()],
          or_refuse=there_already,
          while_=f.here.in_([On]),
        ),
      ]
    }),
    no_key("a, b"),
  ),
  no(
    "alike_secret",
    "whoever sees how many there are has guessed a secret",
    trays(@m.secret(@m.int), f => {
      [@m.key([f.a.col(), f.b.col()], or_refuse=there_already)]
    }),
    hidden(),
  ),
  no(
    "alike_personal",
    "and so with what is somebody's",
    trays(
      @m.personal(@m.int),
      f => [@m.key([f.a.col(), f.b.col()], or_refuse=there_already)],
      of_tray=(c, a, warden) => c.held_by(a, warden),
      of_seed=(c, a, warden) => c.held_by(a, warden),
    ),
    hidden(),
  ),
]
