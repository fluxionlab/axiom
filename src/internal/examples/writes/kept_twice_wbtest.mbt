// What is computed of rows that are written more than once in one dispatch, made and written in it, or written
// and taken out in it: once it is done, it is what the rows that are left come to.

///|
struct Pack {
  /// How many of its wolves still count, asked as whether somebody counts and by the column itself.
  fit : @m.Field[Pack, Int64, @m.Derived]
  fit_too : @m.Field[Pack, Int64, @m.Derived]
  /// The most hurts one has who still counts.
  worst : @m.Field[Pack, Int64?, @m.Derived]
}

///|
let pack_pen : @m.Pen[Pack] = @m.pen(@m.name("Pack"), c => {
  fit: c.derived("fit", @m.int),
  fit_too: c.derived("fit_too", @m.int),
  worst: c.derived("worst", @m.opt(@m.int)),
})

///|
let pack : @m.Entity[Pack] = pack_pen.entity()

///|
struct Wolf {
  pack : @m.Field[Wolf, @m.Id[Pack], @m.Link]
  hurts : @m.Field[Wolf, Int64, @m.Mutable]
  standing : @m.Field[Wolf, Standing, @m.Staged]
}

///|
let wolf_pen : @m.Pen[Wolf] = @m.pen(@m.name("Wolf"), c => {
  pack: c.refers("pack_id", pack.name),
  hurts: c.mutable("hurts", @m.int),
  standing: c.state("standing", all=[Welcome, Left], born=[Welcome]),
})

///|
let wolf : @m.Entity[Wolf] = wolf_pen.entity()

///|
let wolves : @m.Who[Wolf] = @m.callers("wolf", of=wolf, live=me => {
  [(me[wolf.f.hurts].less(@m.lit(3)), shut_)]
})

///|
struct Omen {
  of : @m.Field[Omen, @m.Id[Wolf], @m.Link]
  then : @m.Field[Omen, Int64, @m.Fixed]
}

///|
/// What is still to come to a wolf in the same dispatch.
let omen_pen : @m.Pen[Omen] = @m.pen(@m.name("Omen"), c => {
  of: c.refers("wolf_id", wolf.name, on_remove=RemoveToo),
  then: c.col("then", @m.int),
})

///|
let omen : @m.Entity[Omen] = omen_pen.entity()

///|
struct HurtTwice {
  wolf : @m.Field[HurtTwice, @m.Id[Wolf], @m.Told]
  first : @m.Field[HurtTwice, Int64, @m.Told]
  then : @m.Field[HurtTwice, Int64, @m.Told]
  goes : @m.Field[HurtTwice, Bool, @m.Told]
}

///|
/// His hurts are written, and once that is done they are written again or he is taken out.
let hurt_twice : @m.Interaction[HurtTwice, Unit, @m.System] = @m.interaction(
  "HurtTwice",
  who=@m.system,
  outcome=@m.done(),
  i => {
    wolf: i.arg_id("wolf_id", wolf.name, @m.anyones()),
    first: i.arg("first", @m.int),
    then: i.arg("then", @m.int),
    goes: i.arg("goes", @m.bool),
  },
)

///|
fn hurt_twice_rules(
  i : HurtTwice,
  _ : @m.Me[HurtTwice, @m.System],
) -> Array[@m.Step[HurtTwice]] {
  [
    @m.at(wolf, e => @m.by_id(e[i.wolf]), (p, e) => {
      let hurt = p.set(wolf.f.hurts, e[i.first])
      @m.when(
        e[i.goes],
        wolf_pen.apply(hurt, more=[
          p.moves(wolf.f.standing, from=[Welcome], to=Left, or_refuse=not_now),
        ]),
      ).otherwise(
        wolf_pen.apply(hurt, more=[
          omen_pen.born(_ => {
            [omen.f.of.from(e[i.wolf]), omen.f.then.from(e[i.then])]
          }),
        ]),
      )
    }),
  ]
}

///|
struct Whelps {
  pack : @m.Field[Whelps, @m.Id[Pack], @m.Told]
  hurts : @m.Field[Whelps, Int64, @m.Told]
}

///|
/// One is born to the pack.
let whelps : @m.Interaction[Whelps, Unit, @m.System] = @m.interaction(
  "Whelps",
  who=@m.system,
  outcome=@m.done(),
  i => {
    pack: i.arg_id("pack_id", pack.name, @m.anyones()),
    hurts: i.arg("hurts", @m.int),
  },
)

///|
fn whelps_rules(
  i : Whelps,
  _ : @m.Me[Whelps, @m.System],
) -> Array[@m.Step[Whelps]] {
  [
    @m.at(pack, e => @m.by_id(e[i.pack]), (_, e) => {
      @m.always(
        wolf_pen.births(_ => {
          [
            wolf.f.pack.from(e[i.pack]),
            wolf.f.hurts.from(e[i.hurts]),
            wolf.f.standing.born(Welcome),
          ]
        }),
      )
    }),
  ]
}

///|
async test "a total stays right where a row is written twice in one dispatch, or made or taken out in it" {
  let modules = [
    @m.module_(
      "packs",
      [pack.part(), wolf.part(), omen.part(), hurt_twice.part(), whelps.part()],
      wires=w => {
        w.when_asked(whelps, whelps_rules)
        w.when_asked(hurt_twice, hurt_twice_rules)
        let by = wolf.f.pack
        w.compute(
          pack.f.fit,
          @m.count(wolf, by~, where_=p => wolves.is_live(p.id())),
        )
        w.compute(
          pack.f.fit_too,
          @m.count(wolf, by~, where_=p => p[wolf.f.hurts].less(@m.lit(3))),
        )
        w.compute(
          pack.f.worst,
          @m.latest(
            wolf,
            by~,
            value=p => p[wolf.f.hurts],
            order=p => p[wolf.f.hurts],
            where_=p => wolves.is_live(p.id()),
          ),
        )
        w.on(omen.born(), [
          @m.at(wolf, e => @m.by_id(e[omen.f.of]), (p, e) => {
            @m.always(wolf_pen.apply(p.set(wolf.f.hurts, e[omen.f.then])))
          }),
        ])
        w.on(wolf.f.standing.enters(Left), [
          @m.at(wolf, _ => @m.own_row(), (p, _) => {
            @m.always(wolf_pen.apply(p.remove()))
          }),
        ])
        // One born with 6 hurts has 1 before it is done, and one born with 2 has 5.
        w.on(wolf.born(), [
          @m.at(wolf, _ => @m.own_row(), (p, _) => {
            @m.when(
              p[wolf.f.hurts].equals(@m.lit(6)),
              wolf_pen.apply(p.set(wolf.f.hurts, @m.lit(1))),
            )
            .when(
              p[wolf.f.hurts].equals(@m.lit(2)),
              wolf_pen.apply(p.set(wolf.f.hurts, @m.lit(5))),
            )
            .otherwise(@m.skip(why="it is as it is"))
          }),
        ])
      },
    ),
  ]
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start)
    let by = t.door().system("the clerk")
    let id = t.seed(pack, [])
    let right = async fn(when : String) {
      let left = t.rows(wolf).map(p => p[wolf.f.hurts]).filter(n => n < 3)
      left.sort()
      let row = t.row(pack, id).unwrap()
      assert_eq(
        (row[pack.f.fit], row[pack.f.fit_too], row[pack.f.worst]),
        (left.length().to_int64(), left.length().to_int64(), left.last()),
        msg=when,
      )
    }
    for hurts in [0L, 4L, 6L, 2L, 1L] {
      ignore(
        t
        .app()
        .dispatch(whelps, by~, [whelps.f.pack.to(id), whelps.f.hurts.to(hurts)]),
      )
      right("born with \{hurts}")
    }
    assert_eq(t.row(pack, id).unwrap()[pack.f.fit], 3)
    let all = t.rows(wolf).map(p => p.id())
    let from = [0L, 2L, 4L, 7L]
    for first in from {
      for then in from {
        for n, one in all {
          ignore(
            t
            .app()
            .dispatch(hurt_twice, by~, [
              hurt_twice.f.wolf.to(one),
              hurt_twice.f.first.to(first),
              hurt_twice.f.then.to(then),
              hurt_twice.f.goes.to(false),
            ]),
          )
          right("the \{n}th, \{first} and then \{then}")
        }
      }
    }
    for n, one in all {
      ignore(
        t
        .app()
        .dispatch(hurt_twice, by~, [
          hurt_twice.f.wolf.to(one),
          hurt_twice.f.first.to(from[n % 4]),
          hurt_twice.f.then.to(from[(n + 1) % 4]),
          hurt_twice.f.goes.to(true),
        ]),
      )
      right("the \{n}th is taken out")
    }
    assert_eq(t.rows(wolf).length(), 0)
    t.close()
  }
  on_both_kept("kept_twice", on)
}
