// What is computed of rows and kept, and what is checked of a row when it is written, stay right whatever comes
// after: they go by the row alone, however that is said.

///|
struct Troupe {
  /// How many of its dancers still count, asked as whether somebody counts and by the column itself.
  fit : @m.Field[Troupe, Int64, @m.Derived]
  fit_too : @m.Field[Troupe, Int64, @m.Derived]
  /// The points of the last who does.
  last : @m.Field[Troupe, Int64?, @m.Derived]
  /// How many are not erased.
  named : @m.Field[Troupe, Int64, @m.Derived]
  most : @m.Field[Troupe, Int64, @m.Fixed]
}

///|
let troupe_pen : @m.Pen[Troupe] = @m.pen(@m.name("Troupe"), c => {
  fit: c.derived("fit", @m.int),
  fit_too: c.derived("fit_too", @m.int),
  last: c.derived("last", @m.opt(@m.int)),
  named: c.derived("named", @m.int),
  most: c.col("most", @m.int),
})

///|
let troupe : @m.Entity[Troupe] = troupe_pen.entity()

///|
struct Dancer {
  troupe : @m.Field[Dancer, @m.Id[Troupe], @m.Link]
  faults : @m.Field[Dancer, Int64, @m.Mutable]
  name : @m.Field[Dancer, @m.Personal[String], @m.Fixed]
  standing : @m.Field[Dancer, Standing, @m.Staged]
}

///|
let over_the_most : @m.Refusal = @m.refusal("over_the_most", status=409)

///|
/// The most a dancer has is a column of the troupe that never changes.
let dancer_row_pen : @m.Pen[Dancer] = @m.pen(
  @m.name("Dancer"),
  c => {
    troupe: c.refers("troupe_id", troupe.name),
    faults: c.mutable("faults", @m.int),
    name: c.held_by_itself(
      c.col("name", @m.personal(@m.text(least=1, most=20))),
    ),
    standing: c.erases(
      c.state("standing", all=[Welcome, Left], born=[Welcome]),
      on=[Left],
    ),
  },
  checks=p => {
    [
      @m.check(
        x => x[p.faults].at_most(x[p.troupe.then(troupe.f.most)]),
        or_refuse=over_the_most,
      ),
    ]
  },
)

///|
let dancer_row : @m.Entity[Dancer] = dancer_row_pen.entity()

///|
let dancer : @m.Who[Dancer] = @m.callers("dancer", of=dancer_row, live=me => {
  [
    (me[dancer_row.f.standing].among([Welcome]), shut_),
    (me[dancer_row.f.faults].less(@m.lit(3)), shut_),
  ]
})

///|
struct Marked_ {
  dancer : @m.Field[Marked_, @m.Id[Dancer], @m.Told]
  faults : @m.Field[Marked_, Int64, @m.Told]
}

///|
let marks : @m.Interaction[Marked_, Unit, @m.System] = @m.interaction(
  "Marks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    dancer: i.arg_id("dancer_id", dancer_row.name, @m.anyones()),
    faults: i.arg("faults", @m.int),
  },
)

///|
fn marks_rules(
  i : Marked_,
  _ : @m.Me[Marked_, @m.System],
) -> Array[@m.Step[Marked_]] {
  [
    @m.at(dancer_row, e => @m.by_id(e[i.dancer]), (p, e) => {
      @m.always(dancer_row_pen.apply(p.set(dancer_row.f.faults, e[i.faults])))
    }),
  ]
}

///|
struct Forgotten_ {
  dancer : @m.Field[Forgotten_, @m.Id[Dancer], @m.Told]
}

///|
/// All that is his is erased.
let forgotten_ : @m.Interaction[Forgotten_, Unit, @m.System] = @m.interaction(
  "Forgotten",
  who=@m.system,
  outcome=@m.done(),
  i => { dancer: i.arg_id("dancer_id", dancer_row.name, @m.anyones()), },
)

///|
fn forgotten__rules(
  i : Forgotten_,
  _ : @m.Me[Forgotten_, @m.System],
) -> Array[@m.Step[Forgotten_]] {
  [
    @m.at(dancer_row, e => @m.by_id(e[i.dancer]), (p, _) => {
      @m.always(
        dancer_row_pen.apply(
          p.moves(
            dancer_row.f.standing,
            from=[Welcome],
            to=Left,
            or_refuse=not_now,
          ),
        ),
      )
    }),
  ]
}

///|
async test "a total and a check of a row that go by the row alone stay right" {
  let modules = [
    @m.module_(
      "troupes",
      [troupe.part(), dancer_row.part(), marks.part(), forgotten_.part()],
      wires=w => {
        w.when_asked(forgotten_, forgotten__rules)
        w.when_asked(marks, marks_rules)
        let by = dancer_row.f.troupe
        w.compute(
          troupe.f.fit,
          @m.count(dancer_row, by~, where_=p => dancer.is_live(p.id())),
        )
        w.compute(
          troupe.f.fit_too,
          @m.count(dancer_row, by~, where_=p => {
            p[dancer_row.f.faults].less(@m.lit(3))
          }),
        )
        w.compute(
          troupe.f.named,
          @m.count(dancer_row, by~, where_=p => {
            p[dancer_row.f.name].unless_erased(
              n => n.equals(@m.lit("Ann")),
              if_erased=false,
            )
          }),
        )
        w.compute(
          troupe.f.last,
          @m.latest(
            dancer_row,
            by~,
            value=p => p[dancer_row.f.faults],
            order=p => p[dancer_row.f.faults],
            where_=p => dancer.is_live(p.id()),
          ),
        )
      },
    ),
  ]
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    let id = t.seed(troupe, [@trial.holds(troupe.f.most, 7L)])
    let now = async fn() {
      let row = t.row(troupe, id).unwrap()
      (row[troupe.f.fit], row[troupe.f.fit_too], row[troupe.f.last])
    }
    let one = async fn(faults) {
      t.seed(dancer_row, [
        @trial.holds(dancer_row.f.troupe, id),
        @trial.holds(dancer_row.f.faults, faults),
        @trial.holds(dancer_row.f.name, @m.Personal::of("Ann")),
        @trial.holds(dancer_row.f.standing, Welcome),
      ])
    }
    let (a, b, _) = (one(0L), one(1L), one(5L))
    assert_eq(now(), (2, 2, Some(1)))
    let gets = async fn(who, faults) {
      code(() => {
        ignore(
          t
          .app()
          .dispatch(marks, by=t.door().system("the clerk"), [
            marks.f.dancer.to(who),
            marks.f.faults.to(faults),
          ]),
        )
      })
    }
    // One of them no longer counts, then neither, and then one does again.
    assert_eq(gets(b, 4L), "done")
    assert_eq(now(), (1, 1, Some(0)))
    assert_eq(gets(a, 3L), "done")
    assert_eq(now(), (0, 0, None))
    assert_eq(gets(b, 2L), "done")
    assert_eq(now(), (1, 1, Some(2)))
    assert_eq(gets(b, 8L), "over_the_most")
    assert_eq(gets(b, 7L), "done")
    assert_eq(now(), (0, 0, None))
    let named = async fn() { t.row(troupe, id).unwrap()[troupe.f.named] }
    assert_eq(named(), 3)
    ignore(
      t
      .app()
      .dispatch(forgotten_, by=t.door().system("the clerk"), [
        forgotten_.f.dancer.to(b),
      ]),
    )
    assert_eq(named(), 2)
    t.close()
  }
  on_both_kept("kept_right", on)
}

///|
async fn on_both_kept(name : String, on : async (@app.Store) -> Unit) -> Unit {
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
/// A tent for so many, which may be made smaller.
struct Tent {
  most : @m.Field[Tent, Int64, @m.Mutable]
  largest : @m.Field[Tent, Int64?, @m.Derived]
}

///|
let tent_pen : @m.Pen[Tent] = @m.pen(@m.name("Tent"), c => {
  most: c.mutable("most", @m.int),
  largest: c.derived("largest", @m.opt(@m.int)),
})

///|
let tent : @m.Entity[Tent] = tent_pen.entity()

///|
struct Party {
  tent : @m.Field[Party, @m.Id[Tent], @m.Link]
  many : @m.Field[Party, Int64, @m.Mutable]
}

///|
let party_pen : @m.Pen[Party] = @m.pen(@m.name("Party"), c => {
  tent: c.refers("tent_id", tent.name),
  many: c.mutable("many", @m.int),
})

///|
let party : @m.Entity[Party] = party_pen.entity()

///|
struct Grows {
  party : @m.Field[Grows, @m.Id[Party], @m.Told]
  many : @m.Field[Grows, Int64, @m.Told]
}

///|
struct Shrinks {
  tent : @m.Field[Shrinks, @m.Id[Tent], @m.Told]
  most : @m.Field[Shrinks, Int64, @m.Told]
}

///|
/// A party is never larger than its tent. A check of the party cannot say so, for the tent changes without it. So
/// both ends ask: whoever writes the party asks the tent, and whoever writes the tent asks its largest party.
let grows : @m.Interaction[Grows, Unit, @m.System] = @m.interaction(
  "Grows",
  who=@m.system,
  outcome=@m.done(),
  i => {
    party: i.arg_id("party_id", party.name, @m.anyones()),
    many: i.arg("many", @m.int),
  },
)

///|
fn grows_rules(i : Grows, _ : @m.Me[Grows, @m.System]) -> Array[@m.Step[Grows]] {
  [
    @m.at(party, e => @m.by_id(e[i.party]), (p, e) => {
      @m.when(
        e[i.many].at_most(p[party.f.tent.then(tent.f.most)]),
        party_pen.apply(p.set(party.f.many, e[i.many])),
      ).otherwise(@m.refuse(over_the_most))
    }),
  ]
}

///|
let shrinks : @m.Interaction[Shrinks, Unit, @m.System] = @m.interaction(
  "Shrinks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    tent: i.arg_id("tent_id", tent.name, @m.anyones()),
    most: i.arg("most", @m.int),
  },
)

///|
fn shrinks_rules(
  i : Shrinks,
  _ : @m.Me[Shrinks, @m.System],
) -> Array[@m.Step[Shrinks]] {
  [
    @m.at(tent, e => @m.by_id(e[i.tent]), (t, e) => {
      @m.when(
        t[tent.f.largest].or(@m.lit(0)).at_most(e[i.most]),
        tent_pen.apply(t.set(tent.f.most, e[i.most])),
      ).otherwise(@m.refuse(over_the_most))
    }),
  ]
}

///|
async test "what a check of the row cannot ask of the row above is asked at both ends, and holds ever after" {
  let modules = [
    @m.module_(
      "tents",
      [tent.part(), party.part(), grows.part(), shrinks.part()],
      wires=w => {
        w.when_asked(shrinks, shrinks_rules)
        w.when_asked(grows, grows_rules)
        w.compute(
          tent.f.largest,
          @m.latest(party, by=party.f.tent, value=p => p[party.f.many], order=p => {
            p[party.f.many]
          }),
        )
      },
    ),
  ]
  on_both_kept("both_ends", async fn(store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    let id = t.seed(tent, [@trial.holds(tent.f.most, 5L)])
    let one = t.seed(party, [
      @trial.holds(party.f.tent, id),
      @trial.holds(party.f.many, 2L),
    ])
    let by = t.door().system("the clerk")
    let grows_to = async fn(many) {
      code(() => {
        ignore(
          t
          .app()
          .dispatch(grows, by~, [grows.f.party.to(one), grows.f.many.to(many)]),
        )
      })
    }
    let shrinks_to = async fn(most) {
      code(() => {
        ignore(
          t
          .app()
          .dispatch(shrinks, by~, [
            shrinks.f.tent.to(id),
            shrinks.f.most.to(most),
          ]),
        )
      })
    }
    assert_eq(grows_to(6L), "over_the_most")
    assert_eq(grows_to(4L), "done")
    assert_eq(shrinks_to(3L), "over_the_most")
    assert_eq(shrinks_to(4L), "done")
    // Both at once: whichever comes second is asked of what the first has left.
    assert_eq(grows_to(1L), "done")
    let said = []
    @async.with_task_group(fn(group) {
      group.spawn_bg(async fn() { said.push(grows_to(4L)) })
      group.spawn_bg(async fn() { said.push(shrinks_to(2L)) })
    })
    said.sort()
    assert_eq(said, ["done", "over_the_most"])
    t.close()
  })
}
