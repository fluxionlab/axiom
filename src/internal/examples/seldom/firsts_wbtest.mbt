// The first and the last of some rows only: a value that may be absent, and one that is somebody's besides.

///|
priv struct Diver {
  first : @m.Field[Diver, Int64?, @m.Derived]
  last : @m.Field[Diver, Int64?, @m.Derived]
  first_word : @m.Field[Diver, @m.Personal[String]?, @m.Derived]
  last_word : @m.Field[Diver, @m.Personal[String]?, @m.Derived]
}

///|
priv struct Dive {
  diver : @m.Field[Dive, @m.Id[Diver], @m.Link]
  nth : @m.Field[Dive, Int64, @m.Fixed]
  depth : @m.Field[Dive, Int64?, @m.Fixed]
  word : @m.Field[Dive, @m.Personal[String?], @m.Fixed]
  void_ : @m.Field[Dive, Bool, @m.Mutable]
}

///|
let short : @m.Type[String] = @m.text(least=1, most=20)

///|
let diver_name : @m.Name[Diver] = @m.name("Diver")

///|
let diver : @m.Entity[Diver] = @m.pen(diver_name, c => {
  first: c.derived("first", @m.opt(@m.int)),
  last: c.derived("last", @m.opt(@m.int)),
  first_word: c.held_by_itself(
    c.derived("first_word", @m.opt(@m.personal(short))),
  ),
  last_word: c.held_by_itself(
    c.derived("last_word", @m.opt(@m.personal(short))),
  ),
}).entity()

///|
let dive_pen : @m.Pen[Dive] = @m.pen(@m.name("Dive"), c => {
  let diver = c.refers("diver_id", diver_name)
  {
    diver,
    nth: c.col("nth", @m.int),
    depth: c.col("depth", @m.opt(@m.int)),
    word: c.held_by(c.col("word", @m.personal(@m.opt(short))), diver),
    void_: c.mutable("void", @m.bool),
  }
})

///|
let dive : @m.Entity[Dive] = dive_pen.entity()

///|
priv struct Voids {
  dive : @m.Field[Voids, @m.Id[Dive], @m.Told]
  void_ : @m.Field[Voids, Bool, @m.Told]
}

///|
let voids : @m.Interaction[Voids, Unit, @m.System] = @m.interaction(
  "Voids",
  who=@m.system,
  outcome=@m.done(),
  i => {
    dive: i.arg_id("dive_id", dive.name, @m.anyones()),
    void_: i.arg("void", @m.bool),
  },
)

///|
/// `only`: void ones do not count.
async fn firsts_and_lasts(store : @app.Store, only : Bool) -> Array[String] {
  let d = dive.f
  let modules = [
    @m.module_("dives", [diver.part(), dive.part(), voids.part()], wires=w => {
      w.when_asked(voids, (i, _) => {
        [
          @m.at(dive, e => @m.by_id(e[i.dive]), (h, e) => {
            @m.always(dive_pen.apply(h.set(d.void_, e[i.void_])))
          }),
        ]
      })
      if only {
        w.compute(
          diver.f.first,
          @m.earliest_opt(
            dive,
            by=d.diver,
            value=x => x[d.depth],
            order=x => x[d.nth],
            where_=x => x[d.void_].equals(@m.lit(false)),
          ),
        )
        w.compute(
          diver.f.last,
          @m.latest_opt(
            dive,
            by=d.diver,
            value=x => x[d.depth],
            order=x => x[d.nth],
            where_=x => x[d.void_].equals(@m.lit(false)),
          ),
        )
        w.compute(
          diver.f.first_word,
          @m.earliest_personal_opt(
            dive,
            by=d.diver,
            value=x => x[d.word],
            order=x => x[d.nth],
            where_=x => x[d.void_].equals(@m.lit(false)),
          ),
        )
        w.compute(
          diver.f.last_word,
          @m.latest_personal_opt(
            dive,
            by=d.diver,
            value=x => x[d.word],
            order=x => x[d.nth],
            where_=x => x[d.void_].equals(@m.lit(false)),
          ),
        )
      } else {
        w.compute(
          diver.f.first,
          @m.earliest_opt(dive, by=d.diver, value=x => x[d.depth], order=x => {
            x[d.nth]
          }),
        )
        w.compute(
          diver.f.last,
          @m.latest_opt(dive, by=d.diver, value=x => x[d.depth], order=x => {
            x[d.nth]
          }),
        )
        w.compute(
          diver.f.first_word,
          @m.earliest_personal_opt(dive, by=d.diver, value=x => x[d.word], order=x => {
            x[d.nth]
          }),
        )
        w.compute(
          diver.f.last_word,
          @m.latest_personal_opt(dive, by=d.diver, value=x => x[d.word], order=x => {
            x[d.nth]
          }),
        )
      }
    }),
  ]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let who = t.seed(diver, [])
  let dives = []
  for nth in 1L..<=4L {
    dives.push(
      t.seed(dive, [
        @trial.holds(d.diver, who),
        @trial.holds(d.nth, nth),
        // The third says nothing.
        @trial.holds(d.depth, if nth == 3L { None } else { Some(nth * 10L) }),
        @trial.holds(
          d.word,
          @m.Personal::of(if nth == 3L { None } else { Some("w\{nth}") }),
        ),
        @trial.holds(d.void_, false),
      ]),
    )
  }
  let told = async fn() -> String {
    let r = t.row(diver, who).unwrap()
    let number = (n : Int64?) => n.map_or("-", n => "\{n}")
    let word = (w : @m.Personal[String]?) => {
      match w {
        Some(Known(w)) => w
        Some(Erased) => "erased"
        None => "-"
      }
    }
    "\{number(r[diver.f.first])}..\{number(r[diver.f.last])} \{word(r[diver.f.first_word])}..\{word(r[diver.f.last_word])}"
  }
  let says = async fn(nth : Int32, void_ : Bool) {
    ignore(
      t
      .app()
      .dispatch(voids, by=t.door().system("the bell"), [
        voids.f.dive.to(dives[nth - 1]),
        voids.f.void_.to(void_),
      ]),
    )
    told()
  }
  let out = [
    told(),
    says(1, true),
    says(4, true),
    says(3, true),
    says(1, false),
    says(2, true),
    says(1, true),
  ]
  t.close()
  out
}

///|
let only_some : Array[String] = [
  "10..40 w1..w4", "20..40 w2..w4", "20..- w2..-", "20..20 w2..w2", "10..20 w1..w2",
  "10..10 w1..w1", "-..- -..-",
]

///|
async test "the first and the last are of the rows that count" {
  @debug.assert_eq(firsts_and_lasts(@app.sqlite(":memory:"), true), only_some)
  @debug.assert_eq(
    firsts_and_lasts(@app.sqlite(":memory:"), false),
    Array::make(7, "10..40 w1..w4"),
  )
}

///|
async test "the first and the last are of the rows that count, on PostgreSQL" {
  @bench.on_postgres("firsts", async fn(url) {
    @debug.assert_eq(firsts_and_lasts(@app.postgres(url), true), only_some)
  })
}
