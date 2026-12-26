///|
priv enum Glow {
  Off
  On
}

///|
impl @m.Choice for Glow with fn text(self) {
  match self {
    Off => "off"
    On => "on"
  }
}

///|
impl @m.State for Glow with fn next(self) {
  match self {
    Off => [On]
    On => [Off]
  }
}

///|
priv struct Bulb {
  shop : @m.Field[Bulb, @m.Id[Shop], @m.Link]
  times : @m.Field[Bulb, Int64, @m.Mutable]
  glow : @m.Field[Bulb, Glow, @m.Staged]
  lit_at : @m.Field[Bulb, @m.Time, @m.Mutable]
}

///|
let bulb : @m.Entity[Bulb] = @m.entity(@m.name("Bulb"), c => {
  shop: c.refers("shop_id", shop.name),
  times: c.mutable("times", @m.int),
  glow: c.state("glow", all=[Off, On], born=[Off]),
  lit_at: c.mutable("lit_at", @m.time),
})

///|
priv struct Shop {
  tax : @m.Field[Shop, Int64, @m.Mutable]
  used : @m.Field[Shop, Int64, @m.Derived]
}

///|
let shop : @m.Entity[Shop] = @m.entity(@m.name("Shop"), c => {
  tax: c.mutable("tax", @m.int),
  used: c.derived("used", @m.int),
})

///|
priv struct Turned {
  bulb : @m.Field[Turned, @m.Id[Bulb], @m.Told]
}

///|
/// One bulb, and these rules.
fn turned(
  does : (Turned) -> Array[@m.Step[Turned]],
  name~ : String = "Turn",
) -> @m.Part {
  let turn : @m.Interaction[Turned, Unit, @m.System] = @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => { bulb: i.arg_id("bulb_id", bulb.name, @m.anyones()), },
    does=(i, _) => does(i),
  )
  turn.part()
}

///|
fn[V] counted_on() -> @m.Step[V] {
  @m.at(bulb, _ => @m.own_row(), (b, _) => {
    @m.always(@m.apply(b.set(bulb.f.times, @m.lit(1))))
  })
}

///|
/// These beside the bulbs and the shops; `counted=false` where it is said there how the bulbs of a shop are
/// counted.
fn bulbs(
  more : Array[@m.Part],
  wires~ : (@m.Wiring) -> Unit = _ => (),
  counted~ : Bool = true,
) -> Array[@m.Module] {
  [
    @m.module_("m", [bulb.part(), shop.part(), ..more], wires=w => {
      if counted {
        w.compute(shop.f.used, @m.count(bulb, by=bulb.f.shop))
      }
      wires(w)
    }),
  ]
}

///|
/// A shop that is dear, asked of the shop itself.
let dear : @m.Condition[Bulb] = @m.condition("dear", of=bulb, b => {
  b[bulb.f.shop.then(shop.f.tax)].more(@m.lit(1))
})

///|
let new_one : @m.Condition[Bulb] = @m.condition("new", of=bulb, b => {
  b[bulb.f.times].equals(@m.lit(0))
})

///|
/// One sum of the shop, over the bulbs for which this holds.
fn summed(where_ : @m.Condition[Bulb]) -> Array[@m.Module] {
  bulbs([], counted=false, wires=w => {
    w.compute(
      shop.f.used,
      @m.count(bulb, by=bulb.f.shop, where_=b => b.holds(where_)),
    )
  })
}

///|
fn due(name : String) -> @m.Part {
  let timer = @m.timer(
    name,
    of=bulb,
    at=b => b.lit_at,
    while_=_ => @m.lit(true),
    does=[counted_on()],
  )
  timer.part()
}

///|
priv struct Redo {
  to : @m.Rewrites[Redo, Bulb]
}

///|
/// A decision may write these columns of a bulb anew.
fn redone(columns : (Bulb) -> Array[@m.Col[Bulb]]) -> Array[@m.Module] {
  let redo : @m.Interaction[Redo, Unit, @m.System] = @m.interaction(
    "Redo",
    who=@m.system,
    outcome=@m.done(),
    i => { to: i.rewrites(bulb, columns, blind="a try"), },
    decide=(_, _, _) => [],
    does=(_, _) => [],
  )
  bulbs([redo.part()])
}

///|
priv struct Made {
  rows : @m.Appends[Made, Bulb]
}

///|
fn made(decides : Bool) -> @m.Part {
  let decide : (async (@m.Ctx[Made, @m.System], @m.Args[Made], Made) -> Array[
    @m.NewRow[Made],
  ])? = if decides { Some((_, _, _) => []) } else { None }
  let make : @m.Interaction[Made, Unit, @m.System] = @m.interaction(
    "Make",
    who=@m.system,
    outcome=@m.done(),
    i => { rows: i.appends(bulb), },
    decide?,
    does=(_, _) => [],
  )
  make.part()
}

///|
priv struct Reply {
  unit : Unit
}

///|
fn sends(name : String) -> @m.Part {
  let p : @m.Process[Bulb, Reply] = @m.process(
    name,
    of=bulb,
    state=b => b.glow,
    starts=[On],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=_ => { unit: (), },
    completed=_ => [@m.at(bulb, _ => @m.own_row(), (b, _) => put_out(b))],
    failed=[@m.at(bulb, _ => @m.own_row(), (b, _) => put_out(b))],
    unknown=Off,
    look_up=@m.never_look_up(why="a try"),
    turned=@m.turned_only_recorded(why="a try"),
  )
  p.part()
}

///|
fn[V] put_out(b : @m.Host[Bulb, V]) -> @m.Cases[Bulb, V] {
  @m.always(@m.apply(b.moves(bulb.f.glow, from=[On], to=Off, or_refuse=late)))
}

///|
priv struct Told {
  digests : @m.Digests[Told]?
  phone : @m.Field[Told, @m.Personal[String], @m.Told]
}

///|
/// Known again by a telephone number, and whether there is a key to make a digest of it with.
fn told_of(key : Bool) -> @m.Interaction[Told, Unit, @m.System] {
  @m.interaction(
    "Told",
    who=@m.system,
    outcome=@m.done(),
    i => {
      digests: if key {
        Some(i.digests(@m.digest_key("k")))
      } else {
        None
      },
      phone: i.arg("phone", @m.personal(@m.text(least=1, most=20))),
    },
    once=@m.reported(i => [i.phone.col()]),
    does=(_, _) => [],
  )
}

///|
/// Another system reports of a bulb, and `seen` whether it has to say which version of it.
fn reported_of(seen : Bool) -> @m.Part {
  let burnt : @m.Interaction[Turned, Unit, @m.System] = @m.interaction(
    "Burnt",
    who=@m.system,
    outcome=@m.done(),
    i => { bulb: i.arg_id("bulb_id", bulb.name, @m.anyones(), seen~), },
    once=@m.reported(i => [i.bulb.col()]),
    does=(i, _) => {
      [
        @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
          @m.always(@m.apply(b.set(bulb.f.times, @m.lit(1))))
        }),
      ]
    },
  )
  burnt.part()
}

///|
/// One of a kind that refers to others of its kind.
struct Ring {
  up : @m.Field[Ring, @m.Id[Ring]?, @m.Link]
  other : @m.Field[Ring, @m.Id[Ring], @m.Link]
  n : @m.Field[Ring, Int64, @m.Fixed]
  top : @m.Field[Ring, Int64?, @m.Derived]
  here : @m.Field[Ring, Int64, @m.Derived]
  there : @m.Field[Ring, Int64, @m.Derived]
}

///|
fn links(wires : (@m.Wiring, Ring) -> Unit) -> Array[@m.Module] {
  let name : @m.Name[Ring] = @m.name("Ring")
  let ring : @m.Entity[Ring] = @m.entity(name, c => {
    up: c.refers_opt("up_id", name),
    other: c.refers("other_id", name),
    n: c.col("n", @m.int),
    top: c.derived("top", @m.opt(@m.int)),
    here: c.derived("here", @m.int),
    there: c.derived("there", @m.int),
  })
  [@m.module_("m", [ring.part()], wires=w => wires(w, ring.f))]
}

///|
let silent : Array[Example] = [
  no(
    "report_of_a_version",
    "a report that would have to say which version was looked at",
    bulbs([reported_of(true)]),
    [
      "C30 Burnt: is reported by another system, which has looked at no version of ours, and bulb_id asks for one: leave seen= out",
    ],
  ),
  yes("report", "the same without", bulbs([reported_of(false)])),
  no(
    "known_without_a_key",
    "a report that is known by a telephone number, and no key to make the digest with",
    [@m.module_("m", [told_of(false).part()])],
    [
      "C41 Told: is known again by what is in it, and phone is personal or secret: that takes a key of the application, and none is declared. Declare one with digests(..), here or in another interaction",
    ],
  ),
  yes("known_by_a_key", "the same with a key", [
    @m.module_("m", [told_of(true).part()]),
  ]),
  no(
    "appends_undecided",
    "rows of a decision that is not there",
    bulbs([made(false)]),
    [
      "C13 Make: says that its decision makes Bulb, and has neither a decision nor a rule: it would be accepted and nothing be done",
    ],
  ),
  yes("appends", "rows of a decision", bulbs([made(true)])),
  no(
    "rewrites_state",
    "a decision that would write the state itself",
    redone(b => [b.times.col(), b.glow.col()]),
    [
      "C20 Redo: Bulb.glow cannot be rewritten: a state only goes from one to the next, by moves(..): take it out of rewrites",
    ],
  ),
  yes("rewrites", "what it may", redone(b => [b.times.col()])),
  no(
    "computed_twice",
    "two sums for one column",
    bulbs([], counted=false, wires=w => {
      w.compute(shop.f.used, @m.count(bulb, by=bulb.f.shop))
      w.compute(
        shop.f.used,
        @m.sum(bulb, by=bulb.f.shop, value=x => x[bulb.f.times]),
      )
    }),
    ["C8 Shop.used: is computed twice: one of the two would never be seen"],
  ),
  no(
    "goes_round",
    "what is above is looked up where that has looked it up, and what is on the other side likewise",
    links((w, f) => {
      w.compute(f.top, @m.lookup(f.up.maybe_then_opt(f.top)))
      w.compute(f.here, @m.lookup(f.other.then(f.there)))
      w.compute(f.there, @m.lookup(f.other.then(f.here)))
    }),
    ["top", "here", "there"].map(c => {
      "C8 Ring.\{c}: is looked up by way of itself, and so there is nowhere a value could come from: look up a column that is written, or keep what is above in the row where it is made"
    }),
  ),
  yes(
    "goes_up",
    "what is looked up is written there, or looked up there from a column that is",
    links((w, f) => {
      w.compute(f.top, @m.lookup(f.up.maybe_then(f.here)))
      w.compute(f.here, @m.lookup(f.other.then(f.there)))
      w.compute(f.there, @m.lookup(f.other.then(f.n)))
    }),
  ),
  no(
    "sum_by_another_row",
    "a count that goes by the row above, through a condition with a name",
    summed(dear),
    [
      "C8 Shop.used: asks Shop.tax of the row Bulb.shop_id refers to, and is not computed anew when that one changes: it can only go by columns Bulb is given itself",
    ],
  ),
  yes(
    "sum_by_the_row",
    "a count that goes by a condition of the row itself",
    summed(new_one),
  ),
  no(
    "own_row_asked",
    "the row that caused it, where an interaction did",
    bulbs([turned(_ => [counted_on()])]),
    [
      "C62 Turn#1: takes own_row(), and what causes it is the interaction Turn, which is no row: name the Bulb it is about, by_id(e[..])",
    ],
  ),
  no(
    "own_row_of_another",
    "the row that caused it, which is one of another entity",
    bulbs([], wires=w => w.on(shop.born(), [counted_on()])),
    [
      "C62 m: Shop born#1: takes own_row(), which is a Shop, as the row that causes it is; this rule is about a Bulb: write at(..) with Shop, or name the Bulb, by_id(e[..])",
    ],
  ),
  yes(
    "own_row",
    "the row that caused it",
    bulbs([], wires=w => w.on(bulb.born(), [counted_on()])),
  ),
  no(
    "named_as_a_timer",
    "an interaction with the name a timer gives its rules",
    bulbs([
      due("Late"),
      turned(name="Late due", i => {
        [
          @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
            @m.always(@m.apply(b.set(bulb.f.times, @m.lit(2))))
          }),
        ]
      }),
    ]),
    [
      "C2 Late due#1: two rules have this name, for an interaction, a process, a timer or a module has the name of another: rename one",
    ],
  ),
  no("two_timers", "two of one name", bulbs([due("Late"), due("late")]), [
    "C2 late: two timers have this name",
  ]),
  no(
    "two_processes",
    "two of one name",
    bulbs([sends("Send"), sends("Send")]),
    [
      "C2 Send: two processes have this name", "C2 Send unknown: two rules have this name, for an interaction, a process, a timer or a module has the name of another: rename one",
      "C2 Send failed#1: two rules have this name, for an interaction, a process, a timer or a module has the name of another: rename one",
      "C2 Send completed#1: two rules have this name, for an interaction, a process, a timer or a module has the name of another: rename one",
    ],
  ),
  no(
    "two_settings",
    "two of one name",
    bulbs([@m.setting("most", @m.int).part(), @m.setting("most", @m.int).part()]),
    ["C2 most: two settings have this name"],
  ),
]

///|
let late : @m.Refusal = @m.refusal("late", status=409)
