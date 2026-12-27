// Somebody of whom nothing personal is kept but what others report of him, in lists and records at that: he
// is among those who are erased, and it goes with him.

///|
struct Tipster {
  number : @m.Field[Tipster, Int64, @m.Fixed]
  presence : @m.Field[Tipster, Presence, @m.Staged]
}

///|
let tipster_pen : @m.Pen[Tipster] = @m.pen(
  @m.name("Tipster"),
  c => {
    number: c.col("number", @m.int),
    presence: c.erases(
      c.state("presence", all=[Presence::Here, Left], born=[Presence::Here]),
      on=[Presence::Left],
    ),
  },
  keys=t => {
    [@m.key([t.number.col()], or_refuse=@m.refusal("number_taken", status=409))]
  },
)

///|
let tipster : @m.Entity[Tipster] = tipster_pen.entity()

///|
struct Clue {
  text : @m.Field[Clue, @m.Personal[String?], @m.Told]
  page : @m.Field[Clue, Int64, @m.Told]
}

///|
let clue : @m.Record[Clue] = @m.record(@m.anyone, i => {
  text: i.arg("text", words),
  page: i.arg("page", @m.int),
})

///|
struct Tip {
  digests : @m.Digests[Tip]
  nr : @m.Field[Tip, Int64, @m.Told]
  number : @m.Field[Tip, Int64, @m.Told]
  all : @m.Field[Tip, Array[@m.Args[Clue]], @m.Told]
  last : @m.Field[Tip, @m.Args[Clue]?, @m.Told]
  loose : @m.Field[Tip, Array[@m.Personal[String?]], @m.Told]
  early : @m.Field[Tip, Bool, @m.Told]
}

///|
let tip : @m.Interaction[Tip, Unit, @m.System] = @m.interaction(
  "Tip",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let number = i.arg("number", @m.int)
    let by = (t : Tipster) => [t.number.told_by(number)]
    {
      digests: i.digests(@m.digest_key("told")),
      nr: i.arg("nr", @m.int),
      number,
      all: i.held_by_one(i.arg("all", @m.list(clue.ty)), tipster, by~),
      last: i.held_by_one(i.arg("last", @m.opt(clue.ty)), tipster, by~),
      loose: i.held_by_one(i.arg("loose", @m.list(words)), tipster, by~),
      early: i.arg("early", @m.bool),
    }
  },
  once=@m.reported(i => [i.nr.col()]),
)

///|
fn tip_rules(i : Tip, _ : @m.Me[Tip, @m.System]) -> Array[@m.Step[Tip]] {
  [
    @m.at(
      tipster,
      e => {
        @m.by_key(
          [tipster.f.number.matches(e[i.number])],
          missing=@m.refuse(nobody_there),
        )
      },
      (_, e) => {
        @m.when(e[i.early], @m.refuse(too_early)).otherwise(
          @m.skip(why="it is on record"),
        )
      },
    ),
  ]
}

///|
struct Quits {
  tipster : @m.Field[Quits, @m.Id[Tipster], @m.Told]
}

///|
let quits : @m.Interaction[Quits, Unit, @m.System] = @m.interaction(
  "Quits",
  who=@m.system,
  outcome=@m.done(),
  i => { tipster: i.arg_id("tipster_id", tipster.name, @m.anyones()), },
)

///|
fn quits_rules(i : Quits, _ : @m.Me[Quits, @m.System]) -> Array[@m.Step[Quits]] {
  [
    @m.at(
      tipster,
      e => @m.by_id(e[i.tipster], missing=@m.refuse(nobody_there)),
      (t, _) => {
        @m.always(
          tipster_pen.apply(
            t.moves(
              tipster.f.presence,
              from=[Presence::Here],
              to=Presence::Left,
              or_refuse=has_left,
            ),
          ),
        )
      },
    ),
  ]
}

///|
let tips : @m.Module = @m.module_(
  "tips",
  [
    tipster.part(),
    tip.part(),
    quits.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.when_asked(quits, quits_rules)
    w.when_asked(tip, tip_rules)
  },
)

///|
async test "whoever is only reported of is erased as well, and what was in lists and records goes with him" {
  let listing = @app.listing([tips])
  assert_true(listing.contains("Tipster: presence = left"), msg=listing)
  on_new("tips", [tips], async fn(t) {
    let by = t.door().system("the paper")
    let one = t.seed(tipster, [
      @trial.holds(tipster.f.number, 1L),
      @trial.holds(tipster.f.presence, Presence::Here),
    ])
    let said = (text : String) => {
      clue.of([clue.f.text.to(his(Some(text))), clue.f.page.to(3L)])
    }
    let tell = async fn(nr : Int64, early : Bool) {
      said_by(() => {
        ignore(
          t
          .app()
          .dispatch(tip, by~, [
            tip.f.nr.to(nr),
            tip.f.number.to(1L),
            tip.f.all.to([said("SECRET one"), said("SECRET two")]),
            tip.f.last.to(Some(said("SECRET three"))),
            tip.f.loose.to([his(Some("SECRET four")), his(None)]),
            tip.f.early.to(early),
          ]),
        )
      })
    }
    let kept = async fn() {
      let mut n = 0
      for
        place in [
          (@names.kernel_table(Personal), "value"),
          (@names.kernel_table(Received), "cells"),
          (@names.kernel_table(Event), "payload"),
          (@names.kernel_table(Change), "was"),
          (@names.kernel_table(Change), "now"),
        ] {
        n += t.under().env.driver
          .query(
            "SELECT 1 FROM \{place.0} WHERE CAST(\"\{place.1}\" AS TEXT) LIKE '%SECRET%'",
            [],
          )
          .length()
      }
      n
    }
    assert_eq(tell(1L, true), "too_early")
    assert_eq(tell(2L, false), "done")
    assert_true(kept() > 0)
    assert_eq(
      said_by(() => {
        ignore(t.app().dispatch(quits, by~, [quits.f.tipster.to(one)]))
      }),
      "done",
    )
    assert_eq(kept(), 0)
    // It has gone from within the list and the record, and the rest is still what was told: it is looked at
    // as before, and refused for the same reason.
    guard t.app().unfinished(by~) is [left] else { fail("one is left over") }
    assert_eq(said_by(() => t.app().try_again(by~, left)), "too_early")
  })
}
