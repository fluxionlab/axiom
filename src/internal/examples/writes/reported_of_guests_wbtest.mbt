// A report of a visit with something personal in it, which is of the guest the visit is of. Nothing the
// report does has to do with the guest himself, and he may be erased before it comes, after it and in the
// middle of it.

///|
struct Visit {
  guest : @m.Field[Visit, @m.Id[Guest], @m.Link]
  told : @m.Field[Visit, Bool, @m.Mutable]
}

///|
let visit_pen : @m.Pen[Visit] = @m.pen(@m.name("Visit"), c => {
  guest: c.refers("guest_id", guest_.name),
  told: c.mutable("told", @m.bool),
})

///|
let visit : @m.Entity[Visit] = visit_pen.entity()

///|
struct Remark {
  words : @m.Field[Remark, @m.Personal[String], @m.Fixed]
}

///|
let remark : @m.Group[Remark] = @m.group("Remark", c => {
  words: c.col("words", @m.personal(@m.text(least=1, most=50))),
})

///|
struct Sighting {
  digests : @m.Digests[Sighting]
  letter : @m.Field[Sighting, Int64, @m.Told]
  visit : @m.Field[Sighting, @m.Id[Visit], @m.Found]
  said : @m.Placed[Sighting, Remark, @m.Told]
  early : @m.Field[Sighting, Bool, @m.Told]
}

///|
let no_visit : @m.Refusal = @m.refusal("no_visit", status=404)

///|
let sighting : @m.Interaction[Sighting, Unit, @m.System] = @m.interaction(
  "Sighting",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let of_visit = i.arg_row("visit_id", visit.name, missing=no_visit)
    {
      digests: i.digests(@m.digest_key("told")),
      letter: i.arg("letter", @m.int),
      visit: of_visit,
      said: i.group("said", remark).held_by(of_visit.then(visit.f.guest)),
      early: i.arg("early", @m.bool),
    }
  },
  once=@m.reported(i => [i.letter.col()]),
)

///|
fn sighting_rules(
  i : Sighting,
  _ : @m.Me[Sighting, @m.System],
) -> Array[@m.Step[Sighting]] {
  [
    @m.at(visit, e => @m.by_id(e[i.visit], missing=@m.refuse(no_visit)), (v, e) => {
      @m.when(e[i.early], @m.refuse(too_early)).otherwise(
        visit_pen.apply(v.set(visit.f.told, @m.lit(true))),
      )
    }),
  ]
}

///|
let visits : Array[@m.Module] = [
  @m.module_(
    "visits",
    [
      guest_.part(),
      visit.part(),
      sighting.part(),
      go_away.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.when_asked(sighting, sighting_rules)
      w.when_asked(go_away, go_away_rules)
    },
  ),
]

///|
/// A guest, and a visit of his.
async fn a_visit(t : @trial.Trial) -> (@m.Id[Guest], @m.Id[Visit]) {
  let guest = t.seed(guest_, [
    @trial.holds(guest_.f.name, @m.Personal::of(Some("ANN"))),
    @trial.holds(guest_.f.presence, Here),
  ])
  let one = t.seed(visit, [
    @trial.holds(visit.f.guest, guest),
    @trial.holds(visit.f.told, false),
  ])
  (guest, one)
}

///|
async fn sees(
  t : @trial.Trial,
  letter : Int64,
  one : @m.Id[Visit],
  early : Bool,
) -> String {
  said_by(() => {
    ignore(
      t
      .app()
      .dispatch(sighting, by=t.door().system("the desk"), [
        sighting.f.letter.to(letter),
        sighting.f.visit.to(one),
        sighting.f.said
        .col(remark.f.words)
        .to(@m.Personal::of("BEA of \{letter}.")),
        sighting.f.early.to(early),
      ]),
    )
  })
}

///|
async fn leaves_us(t : @trial.Trial, guest : @m.Id[Guest]) -> Unit {
  ignore(
    t
    .app()
    .dispatch(go_away, by=t.door().system("the desk"), [
      go_away.f.guest_id.to(guest),
    ]),
  )
}

///|
/// How often what was said in this letter is kept.
async fn kept_of(t : @trial.Trial, letter : Int64) -> Int32 {
  t.under().env.driver
  .query(
    "SELECT 1 FROM \{@names.kernel_table(Personal)} WHERE \"value\" LIKE '%BEA of \{letter}.%'",
    [],
  )
  .length()
}

///|
async fn erased_and_done(t : @trial.Trial) -> Unit {
  // Refused, then erased, then tried once more.
  let (ann, first) = a_visit(t)
  assert_eq(sees(t, 1L, first, true), "too_early")
  leaves_us(t, ann)
  guard t.app().unfinished(by=t.door().system("the desk")) is [left] else {
    fail("one is left over")
  }
  assert_eq(
    said_by(() => t.app().try_again(by=t.door().system("the desk"), left)),
    "too_early",
  )
  // It comes when he is gone already.
  assert_eq(sees(t, 2L, first, false), "done")
  assert_true(t.row(visit, first).unwrap()[visit.f.told])
  // And what comes after it does not wait.
  let (_, second) = a_visit(t)
  assert_eq(sees(t, 3L, second, false), "done")
  assert_eq([kept_of(t, 1L), kept_of(t, 2L), kept_of(t, 3L)], [0, 0, 1])
}

///|
async test "sqlite: a report of which something was erased is done without it" {
  let t = @trial.Trial::open(
    visits,
    store=@app.sqlite(":memory:"),
    starts_at=start,
  )
  erased_and_done(t)
  t.close()
}

///|
async test "postgres: a report of which something was erased is done without it" {
  @bench.on_postgres("reported_erased", async fn(url) {
    let t = @trial.Trial::open(
      visits,
      store=@app.postgres(url),
      starts_at=start,
    )
    erased_and_done(t)
    t.close()
  })
}

///|
async test "postgres: whoever is erased while a report of him is done has nothing left in it" {
  @bench.on_postgres("reported_meanwhile", async fn(url) {
    let t = @trial.Trial::open(
      visits,
      store=@app.postgres(url),
      starts_at=start,
    )
    for round in 0L..<60L {
      let (guest, one) = a_visit(t)
      @async.with_task_group(fn(group) {
        for k in 0L..<3L {
          group.spawn_bg(async fn() {
            @async.sleep(((round * 7L + k * 13L) % 50L).to_int())
            assert_eq(sees(t, round * 10L + k, one, false), "done")
          })
        }
        group.spawn_bg(async fn() {
          @async.sleep((round * 11L % 50L).to_int())
          leaves_us(t, guest)
        })
      })
      for k in 0L..<3L {
        let letter = round * 10L + k
        assert_eq((letter, kept_of(t, letter)), (letter, 0))
      }
    }
    t.close()
  })
}

///|
/// What whoever calls is told: `done`, or the code it is refused with.
async fn said_by(f : async () -> Unit) -> String {
  f() catch {
    error => return told_of(error)
  }
  "done"
}
