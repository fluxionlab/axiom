// One rule, caused by many rows at once, that each time finds or makes the row with one and the same key. Whoever has
// its turn later may find the row as any of those before it may have made it, and there are as many ways for it to come
// about. What is known of the row is the same in most of them, and is then looked at once.

///|
struct Arcade {
  nr : @m.Field[Arcade, Int64, @m.Fixed]
}

///|
let arcade_pen : @m.Pen[Arcade] = @m.pen(@m.name("Arcade"), c => {
  nr: c.col("nr", @m.int),
})

///|
let arcade : @m.Entity[Arcade] = arcade_pen.entity()

///|
struct Kiosk {
  arcade : @m.Field[Kiosk, @m.Id[Arcade], @m.Link]
  code : @m.Field[Kiosk, Int64, @m.Mutable]
  kind : @m.Field[Kiosk, Int64, @m.Fixed]
  n : @m.Field[Kiosk, Int64, @m.Mutable]
}

///|
let kiosk_pen : @m.Pen[Kiosk] = @m.pen(
  @m.name("Kiosk"),
  c => {
    arcade: c.refers("arcade_id", arcade.name, on_remove=@m.RemoveToo),
    code: c.mutable("code", @m.int),
    kind: c.col("kind", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=c => [@m.key([c.code.col()], or_refuse=no)],
)

///|
let kiosk : @m.Entity[Kiosk] = kiosk_pen.entity()

///|
struct Patron {
  arcade : @m.Field[Patron, @m.Id[Arcade], @m.Link]
  nr : @m.Field[Patron, Int64, @m.Fixed]
  kind : @m.Field[Patron, Int64, @m.Fixed]
  st : @m.Field[Patron, St, @m.Staged]
}

///|
let patron_pen : @m.Pen[Patron] = @m.pen(@m.name("Patron"), c => {
  arcade: c.refers("arcade_id", arcade.name, on_remove=@m.RemoveToo),
  nr: c.col("nr", @m.int),
  kind: c.col("kind", @m.int),
  st: c.state("st", all=all_st, born=[P]),
})

///|
let patron : @m.Entity[Patron] = patron_pen.entity()

///|
struct Opens {
  arcade : @m.Field[Opens, @m.Id[Arcade], @m.Told]
}

///|
let opens : @m.Interaction[Opens, Unit, @m.System] = @m.interaction(
  "Opens",
  who=@m.system,
  outcome=@m.done(),
  i => { arcade: i.arg_id("arcade_id", arcade.name, @m.anyones()), },
)

///|
/// What each of them does with the kiosk that has the key 1. One that finds none makes it, and does the same with it.
#derive(Eq)
priv enum With_it {
  /// All count in it.
  Counts_
  /// Each gives it another key, so that the next finds none.
  Takes_the_key_away
  /// A kiosk of the first kind gets another key. Beside one of the second kind a new one is set up.
  By_its_kind
  /// Each gives it another key, and sets up the one that the next finds: that one has come about by way of this one.
  Hands_it_on
}

///|
fn With_it::t(self : With_it) -> String {
  match self {
    Counts_ => "count"
    Takes_the_key_away => "take the key away"
    By_its_kind => "go by its kind"
    Hands_it_on => "hand it on"
  }
}

///|
fn with_it(does : With_it) -> @m.Step[Patron] {
  let k = kiosk.f
  let p = patron.f
  let step = @m.at(
    kiosk,
    e => {
      kiosk_pen.or_born([k.code.matches(@m.lit(1L))], [
        k.arcade.from(e[p.arcade]),
        k.kind.from(e[p.kind]),
        k.n.from(@m.lit(0L)),
      ])
    },
    (x, e) => {
      let one_more = (code : @m.Expr[Kiosk, Patron, Int64]) => {
        kiosk_pen.born(_ => {
          [
            k.arcade.from(e[p.arcade]),
            k.code.from(code),
            k.kind.from(@m.lit(9L)),
            k.n.from(@m.lit(0L)),
          ]
        })
      }
      let gets = (code : @m.Expr[Kiosk, Patron, Int64]) => x.set(k.code, code)
      let counts = x.set(k.n, x[k.n] + @m.lit(1L))
      match does {
        Counts_ => @m.always(kiosk_pen.apply(counts))
        Takes_the_key_away =>
          @m.always(
            kiosk_pen.apply(gets(e[p.nr] + @m.lit(1000L)), more=[counts]),
          )
        By_its_kind =>
          @m.when(
            x[k.kind].equals(@m.lit(1L)),
            kiosk_pen.apply(gets(e[p.nr] + @m.lit(1000L)), more=[counts]),
          ).otherwise(
            kiosk_pen.apply(counts, more=[one_more(e[p.nr] + @m.lit(5000L))]),
          )
        Hands_it_on =>
          @m.always(
            kiosk_pen.apply(gets(e[p.nr] + @m.lit(1000L)), more=[
              counts,
              one_more(@m.lit(1L)),
            ]),
          )
      }
    },
  )
  step.in_turn(place=0, by=(e : @m.Event[Patron, Patron]) => {
    [e[p.nr].first_least()]
  })
}

///|
fn many_module(does : With_it) -> @m.Module {
  @m.module_(
    "arcade",
    [arcade.part(), kiosk.part(), patron.part(), opens.part()],
    wires=w => {
      w.when_asked(opens, (i, _) => {
        [
          @m.each(
            patron,
            of=e => e[i.arcade],
            within=patron.f.arcade,
            where_=(_, _) => @m.lit(true),
            order_by=[],
            any_order="alike",
            (x, _) => {
              @m.always(
                patron_pen.apply(
                  x.moves(patron.f.st, from=[P], to=H, or_refuse=no),
                ),
              )
            },
          ),
        ]
      })
      w.on(patron.f.st.enters(H), [with_it(does)])
    },
  )
}

///|
/// `kinds`: of those that come, in their order. `there`: of the kiosk that has the key 1 before, if there is one.
async fn all_come(
  t : @trial.Trial,
  kinds : Array[Int64],
  there : Int64?,
) -> Unit {
  let on = t.seed(arcade, [@trial.holds(arcade.f.nr, 1L)])
  if there is Some(kind) {
    ignore(
      t.seed(kiosk, [
        @trial.holds(kiosk.f.arcade, on),
        @trial.holds(kiosk.f.code, 1L),
        @trial.holds(kiosk.f.kind, kind),
        @trial.holds(kiosk.f.n, 0L),
      ]),
    )
  }
  for i, kind in kinds {
    ignore(
      t.seed(patron, [
        @trial.holds(patron.f.arcade, on),
        @trial.holds(patron.f.nr, i.to_int64() + 1),
        @trial.holds(patron.f.kind, kind),
        @trial.holds(patron.f.st, P),
      ]),
    )
  }
  ignore(
    t.app().dispatch(opens, by=t.door().system("c"), [opens.f.arcade.to(on)]),
  )
}

///|
async test "of many that find or make one row each finds it as those before it have left it" {
  for
    one in (
      [
        ("count, and there is one", Counts_, [1, 1, 1], Some(1L), "1 1 3"),
        ("count, and there is none", Counts_, [1, 2, 1], None, "1 1 3"),
        // Whoever comes next finds none again, and makes another.
        (
          "take the key away",
          Takes_the_key_away,
          [1, 2, 3],
          Some(4L),
          "1001 4 1, 1002 2 1, 1003 3 1",
        ),
        // The second finds none, for the first has given the key away. The third finds what the second has made, and that
        // is of another kind than what the first might have left.
        (
          "go by its kind",
          By_its_kind,
          [1, 2, 1, 2],
          None,
          "1 2 3, 1001 1 1, 5002 9 0, 5003 9 0, 5004 9 0",
        ),
        (
          "go by its kind, and there is one",
          By_its_kind,
          [1, 1, 2, 1],
          Some(1L),
          "1 2 2, 1001 1 1, 1002 1 1, 5003 9 0, 5004 9 0",
        ),
        (
          "hand it on",
          Hands_it_on,
          [1, 2, 3],
          None,
          "1 9 0, 1001 1 1, 1002 9 1, 1003 9 1",
        ),
      ] : Array[(String, With_it, Array[Int64], Int64?, String)]) {
    came(
      one.0,
      one.4,
      many_module(one.1),
      [("Kiosk", "\"code\", \"kind\", \"n\"")],
      t => all_come(t, one.2, one.3),
    )
  }
}

///|
/// What each may do is told from what those before it may do. That a hundred of them come to one row is nothing out of
/// the ordinary, and must not take minutes: it did where each way in which the row may have come about was gone through
/// as if it were another row.
async test "a hundred that find or make one row are done in seconds" {
  for does in [Counts_, Takes_the_key_away, By_its_kind, Hands_it_on] {
    let t = opened_unsaid([many_module(does)], @app.sqlite(":memory:"))
    let from = @env.now()
    all_come(t, Array::makei(100, i => (i % 2).to_int64() + 1), None)
    let took = @env.now() - from
    t.close()
    guard took < 30_000 else { fail("\{does.t()}: \{took} ms") }
  }
}
