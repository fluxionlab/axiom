// Every way there is to go by a row, each time by two facts of which one holds at any moment. Between two statements
// others turn both, twice: nobody may ever find that neither holds, or that both do.

///|
let bright : @m.Condition[Spot] = @m.condition("bright", of=spot, s => {
  s[spot.f.lamp.then(lamp.f.on)] | s[spot.f.fire.then(fire.f.on)]
})

///|
/// It is held up once in a hall: two of them change places.
struct Post {
  hall : @m.Field[Post, @m.Id[Hall], @m.Link]
  name : @m.Field[Post, String, @m.Mutable]
  up : @m.Field[Post, Bool, @m.Mutable]
  rank : @m.Field[Post, Int64, @m.Mutable]
}

///|
let taken : @m.Refusal = @m.refusal("taken")

///|
let dark : @m.Refusal = @m.refusal("dark")

///|
let post_pen : @m.Pen[Post] = @m.pen(
  @m.name("Post"),
  c => {
    hall: c.refers("hall_id", hall.name),
    name: c.mutable("name", @m.text(least=1, most=10)),
    up: c.mutable("up", @m.bool),
    rank: c.mutable("rank", @m.int),
  },
  keys=c => [@m.key([c.hall.col(), c.name.col()], or_refuse=taken)],
)

///|
let post : @m.Entity[Post] = post_pen.entity()

///|
struct Puts {
  halls : @m.Appends[Puts, Hall]
  posts : @m.Appends[Puts, Post]
}

///|
/// Two posts, the first of which is in front, up and of the first rank.
let puts : @m.Interaction[Puts, Unit, @m.System] = @m.interaction(
  "Puts",
  who=@m.system,
  outcome=@m.done(),
  i => { halls: i.appends(hall), posts: i.appends(post), },
  decide=(ctx, _, i) => {
    let h = hall_pen.numbered(ctx, i.halls, [hall.f.nr.to(0L)])
    let p = (n : Int64) => {
      post_pen.row(i.posts, [
        post.f.hall.to(h.id()),
        post.f.name.to(if n == 1L { "front" } else { "back" }),
        post.f.up.to(n == 1L),
        post.f.rank.to(n),
      ])
    }
    [h.row(), p(1L), p(2L)]
  },
)

///|
struct Swaps {
  one : @m.Field[Swaps, @m.Id[Post], @m.Told]
  two : @m.Field[Swaps, @m.Id[Post], @m.Told]
}

///|
/// The two change places, and with that which of them is up.
let swaps : @m.Interaction[Swaps, Unit, @m.System] = @m.interaction(
  "Swaps",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_id("one_id", post.name, @m.anyones()),
    two: i.arg_id("two_id", post.name, @m.anyones().on_its_own(why="any")),
  },
)

///|
/// Who names the hall, the lamp, the fire and the spot of it.
struct Asks {
  hall : @m.Field[Asks, @m.Id[Hall], @m.Told]
  lamp : @m.Field[Asks, @m.Id[Lamp], @m.Told]
  fire : @m.Field[Asks, @m.Id[Fire], @m.Told]
  spot : @m.Field[Asks, @m.Id[Spot], @m.Told]
  lamps : @m.Protects[Asks, Lamp]
  fires : @m.Protects[Asks, Fire]
  shown : @m.Protects[Asks, Spot]
  spots : @m.ProtectsSet[Asks, Spot, Hall]
  lit : @m.ProtectsSet[Asks, Spot, Hall]
  says : @m.Appends[Asks, Said]
}

///|
fn[I, R] any() -> @m.Whose[I, R, @m.System, @m.Told] {
  @m.anyones().on_its_own(why="any")
}

///|
/// 1 for what goes by the lamp and 2 for what goes by the fire.
fn both(a : Bool, b : Bool) -> Int64 {
  (if a { 1L } else { 0L }) + (if b { 2L } else { 0L })
}

///|
fn asks_items(i : @m.Asks[Asks, @m.System], bright_only : Bool) -> Asks {
  {
    hall: i.arg_id("hall_id", hall.name, any()),
    lamp: i.arg_id("lamp_id", lamp.name, any()),
    fire: i.arg_id("fire_id", fire.name, any()),
    spot: i.arg_id("spot_id", spot.name, any()),
    lamps: i.protects(lamp, l => [l.on.col()]),
    fires: i.protects(fire, f => [f.on.col()]),
    shown: i.protects(spot, s => [s.by_lamp.col(), s.by_fire.col()]),
    spots: i.protects_set(spot, within=s => s.hall, s => {
      [s.by_lamp.col(), s.by_fire.col()]
    }),
    lit: i.protects_set(
      spot,
      within=s => s.hall,
      where_=(s, _) => {
        if bright_only {
          s.holds(bright)
        } else {
          lit.is_live(s[spot.f.lamp]) | burns.is_live(s[spot.f.fire])
        }
      },
      s => [s.hall.col()],
    ),
    says: i.appends(said),
  }
}

///|
/// A decision that asks in this way and says what it has found.
fn decided(
  name : String,
  finds : async (@m.Ctx[Asks, @m.System], @m.Args[Asks], Asks) -> Int64,
  bright_only~ : Bool = false,
) -> @m.Interaction[Asks, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => asks_items(i, bright_only),
    decide=(ctx, args, i) => {
      [
        said_pen.row(i.says, [
          said.f.hall.to(args[i.hall]),
          said.f.n.to(finds(ctx, args, i)),
        ]),
      ]
    },
  )
}

///|
let one_by_one : @m.Interaction[Asks, Unit, @m.System] = decided("OneByOne", (
  ctx,
  args,
  i,
) => {
  let l = ctx.one(i.lamps, args[i.lamp])
  let f = ctx.one(i.fires, args[i.fire])
  both(l is Some(l) && l[lamp.f.on], f is Some(f) && f[fire.f.on])
})

///|
let copied : @m.Interaction[Asks, Unit, @m.System] = decided("Copied", (
  ctx,
  args,
  i,
) => {
  guard ctx.many(i.shown, [args[i.spot]]) is [Some(s)] else { return 9L }
  both(s[spot.f.by_lamp], s[spot.f.by_fire])
})

///|
let copied_of_all : @m.Interaction[Asks, Unit, @m.System] = decided(
  "CopiedOfAll",
  (ctx, args, i) => {
    guard ctx.all(i.spots, args[i.hall]) is [s] else { return 9L }
    both(s[spot.f.by_lamp], s[spot.f.by_fire])
  },
)

///|
let counted_live : @m.Interaction[Asks, Unit, @m.System] = decided(
  "CountedLive",
  (ctx, args, i) => if ctx.all(i.lit, args[i.hall]) is [_] { 1L } else { 0L },
)

///|
let counted_bright : @m.Interaction[Asks, Unit, @m.System] = decided(
  "CountedBright",
  (ctx, args, i) => if ctx.all(i.lit, args[i.hall]) is [_] { 1L } else { 0L },
  bright_only=true,
)

///|
struct Rules {
  hall : @m.Field[Rules, @m.Id[Hall], @m.Told]
  lamp : @m.Field[Rules, @m.Id[Lamp], @m.Told]
  fire : @m.Field[Rules, @m.Id[Fire], @m.Told]
  spot : @m.Field[Rules, @m.Id[Spot], @m.Told]
}

///|
fn rules_items(i : @m.Asks[Rules, @m.System]) -> Rules {
  {
    hall: i.arg_id("hall_id", hall.name, any()),
    lamp: i.arg_id("lamp_id", lamp.name, any()),
    fire: i.arg_id("fire_id", fire.name, any()),
    spot: i.arg_id("spot_id", spot.name, any()),
  }
}

///|
/// An interaction, and the rules that are done when it is asked.
struct Ruled {
  asks : @m.Interaction[Rules, Unit, @m.System]
  does : (Rules, @m.Me[Rules, @m.System]) -> Array[@m.Step[Rules]]
}

///|
fn asked_for(name : String) -> @m.Interaction[Rules, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), rules_items)
}

///|
/// What is said where this holds of the spot, and where not.
fn arms(
  name : String,
  holds : (@m.Host[Spot, Rules], @m.Event[Spot, Rules], Rules) -> @m.Expr[
    Spot,
    Rules,
    Bool,
  ],
) -> Ruled {
  let says = (e : @m.Event[Spot, Rules], i : Rules, n : Int64) => {
    said_pen.births(_ => [said.f.hall.from(e[i.hall]), said.f.n.to(n)])
  }
  {
    asks: asked_for(name),
    does: (i, _) => {
      [
        @m.at(spot, e => @m.by_id(e[i.spot], missing=@m.refuse(not_found)), (
          x,
          e,
        ) => @m.when(holds(x, e, i), says(e, i, 1L)).otherwise(says(e, i, 0L))),
      ]
    },
  }
}

///|
let by_walking : Ruled = arms("ByWalking", (x, _, _) => {
  x[spot.f.lamp.then(lamp.f.on)] | x[spot.f.fire.then(fire.f.on)]
})

///|
let by_copies : Ruled = arms("ByCopies", (x, _, _) => {
  x[spot.f.by_lamp] | x[spot.f.by_fire]
})

///|
let by_what_counts : Ruled = arms("ByWhatCounts", (x, _, _) => {
  lit.is_live(x[spot.f.lamp]) | burns.is_live(x[spot.f.fire])
})

///|
let by_condition : Ruled = arms("ByCondition", (x, _, _) => x.holds(bright))

///|
let by_payload : Ruled = arms("ByPayload", (_, e, i) => {
  lit.is_live(e[i.lamp]) | burns.is_live(e[i.fire])
})

///|
let by_check : @m.Interaction[Rules, Unit, @m.System] = @m.interaction(
  "ByCheck",
  who=@m.system,
  outcome=@m.done(),
  rules_items,
  checks=i => {
    [
      @m.check(
        h => lit.is_live(h[i.lamp]) | burns.is_live(h[i.fire]),
        or_refuse=dark,
      ),
    ]
  },
)

///|
let by_need : @m.Interaction[Rules, Unit, @m.System] = @m.interaction(
  "ByNeed",
  who=@m.system,
  outcome=@m.done(),
  rules_items,
  needs=(i, _) => {
    [
      @m.need(
        spot,
        e => @m.by_id(e[i.spot]),
        (s, _) => {
          s[spot.f.lamp.then(lamp.f.on)] | s[spot.f.fire.then(fire.f.on)]
        },
        or_refuse=dark,
      ),
    ]
  },
)

///|
let by_named : @m.Interaction[Rules, Unit, @m.System] = @m.interaction(
  "ByNamed",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let hall = i.arg_id("hall_id", hall.name, any())
    {
      hall,
      lamp: i.arg_id("lamp_id", lamp.name, any()),
      fire: i.arg_id("fire_id", fire.name, any()),
      spot: i.arg_id(
        "spot_id",
        spot.name,
        @m.anyones().fits(hall, (s, h) => {
          s[spot.f.hall].equals(h.id()) &
          (s[spot.f.lamp.then(lamp.f.on)] | s[spot.f.fire.then(fire.f.on)])
        }),
      ),
    }
  },
)

///|
let through_bright : Ruled = {
  asks: asked_for("ThroughBright"),
  does: (i, _) => {
    [
      @m.each(
        spot,
        within=spot.f.hall,
        of=e => e[i.hall],
        missing=not_found,
        if_none=Some(dark),
        where_=(s, _) => s.holds(bright),
        (x, _) => {
          @m.always(
            spot_pen.apply(x.set(spot.f.seen, x[spot.f.seen] + @m.lit(1L))),
          )
        },
      ),
    ]
  },
}

///|
/// A row that may only be there while the spot is lit.
struct Pass {
  spot : @m.Field[Pass, @m.Id[Spot], @m.Link]
  state : @m.Field[Pass, Stage, @m.Staged]
}

///|
#derive(Eq)
enum Stage {
  Waits
  In
}

///|
impl @m.Choice for Stage with fn text(self) {
  match self {
    Waits => "waits"
    In => "in"
  }
}

///|
impl @m.State for Stage with fn next(self) {
  match self {
    Waits => [In]
    In => []
  }
}

///|
let pass_pen : @m.Pen[Pass] = @m.pen(
  @m.name("Pass"),
  c => {
    spot: c.refers("spot_id", spot.name),
    state: c.state("state", all=[Waits, In], born=[Waits, In]),
  },
  gates=c => {
    [
      @m.gate(
        c.state,
        In,
        h => {
          h[c.spot.then(spot.f.lamp.then(lamp.f.on))] |
          h[c.spot.then(spot.f.fire.then(fire.f.on))]
        },
        or_refuse=dark,
      ),
    ]
  },
)

///|
let pass : @m.Entity[Pass] = pass_pen.entity()

///|
let by_gate : Ruled = {
  asks: asked_for("ByGate"),
  does: (i, _) => {
    [
      @m.at(spot, e => @m.by_id(e[i.spot], missing=@m.refuse(not_found)), (x, _) => {
        @m.always(
          pass_pen.births(_ => [pass.f.spot.from(x.id()), pass.f.state.born(In)]),
        )
      }),
    ]
  },
}

///|
struct OfPosts {
  hall : @m.Field[OfPosts, @m.Id[Hall], @m.Told]
  posts : @m.ProtectsSet[OfPosts, Post, Hall]
  ranked : @m.ProtectsSet[OfPosts, Post, Hall]
  by_name : @m.Protects[OfPosts, Post]
  says : @m.Appends[OfPosts, Said]
}

///|
fn of_posts(
  name : String,
  finds : async (@m.Ctx[OfPosts, @m.System], @m.Args[OfPosts], OfPosts) -> Int64,
) -> @m.Interaction[OfPosts, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      hall: i.arg_id("hall_id", hall.name, @m.anyones()),
      posts: i.protects_set(
        post,
        within=p => p.hall,
        where_=(p, _) => p[post.f.up],
        p => [p.rank.col()],
      ),
      ranked: i.protects_set(
        post,
        within=p => p.hall,
        order_by=p => [p.rank.rising()],
        p => [p.rank.col(), p.up.col()],
      ),
      by_name: i.protects(post, p => [p.rank.col(), p.up.col()], by=p => {
        [p.hall.col(), p.name.col()]
      }),
      says: i.appends(said),
    },
    decide=(ctx, args, i) => {
      [
        said_pen.row(i.says, [
          said.f.hall.to(args[i.hall]),
          said.f.n.to(finds(ctx, args, i)),
        ]),
      ]
    },
  )
}

///|
let those_up : @m.Interaction[OfPosts, Unit, @m.System] = of_posts("ThoseUp", (
  ctx,
  args,
  i,
) => {
  let all = ctx.all(i.posts, args[i.hall])
  all.length().to_int64() * 10L +
  all.fold(init=0L, (n, p) => n + p[post.f.rank])
})

///|
let in_order : @m.Interaction[OfPosts, Unit, @m.System] = of_posts("InOrder", (
  ctx,
  args,
  i,
) => {
  guard ctx.all(i.ranked, args[i.hall]) is [a, b] else { return 99L }
  a[post.f.rank] * 10L +
  b[post.f.rank] +
  both(a[post.f.up], b[post.f.up]) * 100L
})

///|
let in_front : @m.Interaction[OfPosts, Unit, @m.System] = of_posts("InFront", (
  ctx,
  args,
  i,
) => {
  let at = async fn(name : String) {
    guard ctx.one_by(i.by_name, [
        post.f.hall.equal_to(args[i.hall]),
        post.f.name.equal_to(name),
      ])
      is Some(p) else {
      return 9L
    }
    p[post.f.rank]
  }
  at("front") * 10L + at("back")
})

///|
let by_rules : Array[Ruled] = [
  by_walking, by_copies, by_what_counts, by_condition, by_payload, through_bright,
  by_gate,
]

///|
let ways : @m.Module = @m.module_(
  "ways",
  [
    lamp.part(),
    fire.part(),
    hall.part(),
    spot.part(),
    said.part(),
    post.part(),
    pass.part(),
    lays.part(),
    turns.part(),
    puts.part(),
    swaps.part(),
    ..[one_by_one, copied, copied_of_all, counted_live, counted_bright].map(w => {
      w.part()
    }),
    ..by_rules.map(r => r.asks.part()),
    ..[by_check, by_need, by_named].map(w => w.part()),
    ..[those_up, in_order, in_front].map(w => w.part()),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    looked_up(w)
    for r in by_rules {
      w.when_asked(r.asks, r.does)
    }
    w.when_asked(turns, (i, _) => turned(i))
    w.when_asked(swaps, (i, _) => {
      let swapped = (
        id : (Swaps) -> @m.Field[Swaps, @m.Id[Post], @m.Told],
        place : Int32,
      ) => {
        @m.at(post, e => @m.by_id(e[id(i)], missing=@m.refuse(not_found)), (
          x,
          _,
        ) => {
          post_pen.in_turn(
            place~,
            @m.always(
              post_pen.apply(
                x.set(
                  post.f.name,
                  @m.choose(
                    x[post.f.name].equals(@m.lit("front")),
                    @m.lit("back"),
                    @m.lit("front"),
                  ),
                ),
                more=[
                  x.set(post.f.up, x[post.f.up].negate()),
                  x.set(post.f.rank, @m.lit(3L) - x[post.f.rank]),
                ],
              ),
            ),
          )
        })
      }
      [swapped(i => i.one, 1), swapped(i => i.two, 2)]
    })
  },
)

///|
fn sees_in_hall(ids : Ids) -> String {
  let id = ids["Hall"][0]
  "SELECT 'said ' || coalesce((SELECT string_agg(\"n\"::text, ' ') FROM \"Said\" WHERE \"hall_id\" = '\{id}'), 'nothing') || ', marked ' || (SELECT coalesce(sum(\"seen\"), 0) FROM \"Spot\" WHERE \"hall_id\" = '\{id}') || ', let in ' || (SELECT count(*) FROM \"Pass\" p JOIN \"Spot\" s ON s.\"id\" = p.\"spot_id\" WHERE s.\"hall_id\" = '\{id}')"
}

///|
/// Its lamp is lit to begin with, and what stands of it is turned twice.
fn of_a_spot(name : String, looks : async (Yard, Ids) -> Unit) -> Scene {
  {
    name,
    lays: async fn(yard) {
      let ids = yard.hall(1)
      yard.turn(turns, ids, true)
      ids
    },
    looks,
    first: (yard, ids) => yard.turn(turns, ids, false),
    second: (yard, ids) => yard.turn(turns, ids, true),
    sees: sees_in_hall,
  }
}

///|
fn asked(by : @m.Interaction[Asks, Unit, @m.System]) -> Scene {
  of_a_spot(by.name, (yard, ids) => {
    ignore(
      yard.does(by, [
        by.f.hall.to(id(ids, "Hall")),
        by.f.lamp.to(id(ids, "Lamp")),
        by.f.fire.to(id(ids, "Fire")),
        by.f.spot.to(id(ids, "Spot")),
      ]),
    )
  })
}

///|
fn ruled(by : @m.Interaction[Rules, Unit, @m.System]) -> Scene {
  of_a_spot(by.name, (yard, ids) => {
    ignore(
      yard.does(by, [
        by.f.hall.to(id(ids, "Hall")),
        by.f.lamp.to(id(ids, "Lamp")),
        by.f.fire.to(id(ids, "Fire")),
        by.f.spot.to(id(ids, "Spot")),
      ]),
    )
  })
}

///|
fn posted(by : @m.Interaction[OfPosts, Unit, @m.System]) -> Scene {
  let swap = async fn(yard : Yard, ids : Ids) {
    ignore(
      yard.does(swaps, [
        swaps.f.one.to(id(ids, "Post")),
        swaps.f.two.to(id(ids, "Post", n=1)),
      ]),
    )
  }
  {
    name: by.name,
    lays: async fn(yard) { yard.does(puts, []) |> ids_of },
    looks: (yard, ids) => ignore(yard.does(by, [by.f.hall.to(id(ids, "Hall"))])),
    first: swap,
    second: swap,
    sees: sees_in_hall,
  }
}

///|
/// Which of the ways are gone through: those whose name has this in it (`AXIOM_BETWEEN_OF`), or all.
async fn go_through(
  name : String,
  module_ : @m.Module,
  scenes : Array[Scene],
) -> Unit {
  let of = @env.get_env_var("AXIOM_BETWEEN_OF").unwrap_or("")
  let scenes = scenes.filter(s => s.name.contains(of))
  guard scenes is [_, ..] else { return }
  on_two(name, module_, async fn(yard, other) {
    let wrong = []
    for scene in scenes {
      wrong.append(scene.holds(yard, other))
    }
    if wrong is [_, ..] {
      fail(wrong.join("\n"))
    }
  })
}

///|
async test "whichever way a decision goes by two rows, it goes by what they were at one moment" {
  go_through(
    "ways of deciding",
    ways,
    [
      ..[one_by_one, copied, copied_of_all, counted_live, counted_bright].map(
        asked,
      ),
      ..[those_up, in_order, in_front].map(posted),
    ],
  )
}

///|
async test "whichever way a rule goes by two rows, it goes by what they were at one moment" {
  go_through(
    "ways of ruling",
    ways,
    [..by_rules.map(r => r.asks), by_check, by_need, by_named].map(ruled),
  )
}
