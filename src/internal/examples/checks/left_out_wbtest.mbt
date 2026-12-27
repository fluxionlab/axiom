// Whoever makes a row says what is in it, wherever he makes it and whatever kind of column it is.

///|
/// A column of each kind.
priv struct Card {
  shop : @m.Field[Card, @m.Id[Shop], @m.Link]
  other : @m.Field[Card, @m.Id[Shop]?, @m.Link]
  n : @m.Field[Card, Int64, @m.Fixed]
  may : @m.Field[Card, Int64?, @m.Fixed]
  open : @m.Field[Card, Int64?, @m.Mutable]
  glow : @m.Field[Card, Glow, @m.Staged]
  begins : @m.Field[Card, Int64, @m.Kept]
  no : @m.Field[Card, Int64, @m.Stamped]
  worked : @m.Field[Card, Int64, @m.Derived]
}

///|
let card_pen : @m.Pen[Card] = @m.pen(
  @m.name("Card"),
  c => {
    let shop_ = c.refers("shop_id", shop.name)
    {
      shop: shop_,
      other: c.refers_opt("other_id", shop.name),
      n: c.col("n", @m.int),
      may: c.col("may", @m.opt(@m.int)),
      open: c.mutable("open", @m.opt(@m.int)),
      glow: c.state("glow", all=[Off, On], born=[Off]),
      begins: c.kept("begins", @m.int, starts=7),
      no: c.sequence("no", within=[shop_.col()]),
      worked: c.derived("worked", @m.int),
    }
  },
  keys=c => [@m.key([c.n.col()], or_refuse=@m.refusal("taken", status=409))],
)

///|
let card : @m.Entity[Card] = card_pen.entity()

///|
/// All that has to be said of one, but for these.
fn[H, V] card_without(left : Array[String]) -> Array[@m.Cell[H, V, Card]] {
  [
    ("other_id", card.f.other.from(@m.none())),
    ("n", card.f.n.from(@m.lit(1))),
    ("may", card.f.may.from(@m.none())),
    ("open", card.f.open.from(@m.none())),
    ("glow", card.f.glow.born(Off)),
  ]
  .filter(c => !left.contains(c.0))
  .map(c => c.1)
}

///|
priv struct Dealt {
  shop : @m.Field[Dealt, @m.Id[Shop], @m.Told]
  maybe : @m.Field[Dealt, @m.Id[Shop]?, @m.Told]
}

///|
/// One interaction with these rules, and a card.
fn dealt(does : (Dealt) -> Array[@m.Step[Dealt]]) -> Array[@m.Module] {
  let deal : @m.Interaction[Dealt, Unit, @m.System] = @m.interaction(
    "Deal",
    who=@m.system,
    outcome=@m.done(),
    i => {
      shop: i.arg_id("shop_id", shop.name, @m.anyones()),
      maybe: i.arg_id_opt("maybe_id", shop.name, @m.anyones()),
    },
  )
  cards([deal.part()], wires=w => w.when_asked(deal, (i, _) => does(i)))
}

///|
fn cards(
  more : Array[@m.Part],
  wires~ : (@m.Wiring) -> Unit = _ => (),
) -> Array[@m.Module] {
  bulbs([card.part(), ..more], wires=w => {
    w.compute(card.f.worked, @m.lookup(card.f.shop.then(shop.f.tax)))
    wires(w)
  })
}

///|
/// A rule about a shop makes one.
fn dealt_without(left : Array[String]) -> Array[@m.Module] {
  dealt(i => {
    [
      @m.at(shop, e => @m.by_id(e[i.shop]), (s, _) => {
        @m.always(shop_pen.apply(makes(s.id(), left)))
      }),
    ]
  })
}

///|
fn[H, V] makes(
  of : @m.Expr[H, V, @m.Id[Shop]],
  left : Array[String],
) -> @m.Effect[H, V] {
  card_pen.born(_ => [card.f.shop.from(of), ..card_without(left)])
}

///|
/// About a bulb, a rule that makes one and leaves its `may` out.
fn[V] deals_of_a_bulb() -> @m.Step[V] {
  @m.at(bulb, _ => @m.own_row(), (b, _) => deals(b))
}

///|
fn[V] deals(b : @m.Host[Bulb, V]) -> @m.Cases[Bulb, V] {
  @m.always(bulb_pen.apply(makes(b[bulb.f.shop], ["may"])))
}

///|
fn not_said(rule : String, column : String, may~ : Bool = true) -> String {
  let empty = if may {
    ", and where it is to be empty write none()"
  } else {
    ""
  }
  "C20 \{rule}: makes a Card and does not say what its \{column} is: say it there\{empty}"
}

///|
let left_out : Array[Example] = [
  yes(
    "says_all",
    "what is computed, counted or begins with a value is not asked for",
    dealt_without([]),
  ),
  no("leaves_out_empty", "one that may be empty", dealt_without(["may"]), [
    not_said("Deal#1", "may"),
  ]),
  no(
    "leaves_out_each",
    "each kind of column there is",
    dealt_without(["other_id", "n", "may", "open", "glow"]),
    [
      not_said("Deal#1", "other_id"),
      not_said("Deal#1", "n", may=false),
      not_said("Deal#1", "may"),
      not_said("Deal#1", "open"),
      not_said("Deal#1", "glow", may=false),
    ],
  ),
  no(
    "leaves_out_or_born",
    "where the row with this key is looked for first",
    dealt(i => {
      [
        @m.at(
          card,
          e => {
            card_pen.or_born(
              [card.f.n.matches(@m.lit(1))],
              [card.f.shop.from(e[i.shop]), ..card_without(["n", "may"])],
            )
          },
          (_, _) => @m.always(@m.skip(why="it is there")),
        ),
      ]
    }),
    [not_said("Deal#1", "may")],
  ),
  no(
    "leaves_out_second_arm",
    "in the second branch",
    dealt(i => {
      [
        @m.at(shop, e => @m.by_id(e[i.shop]), (s, _) => {
          @m.when(
            s[shop.f.tax].more(@m.lit(3)),
            shop_pen.apply(makes(s.id(), [])),
          ).otherwise(shop_pen.apply(makes(s.id(), ["open"])))
        }),
      ]
    }),
    [not_said("Deal#1", "open")],
  ),
  no(
    "leaves_out_nobody",
    "where none is named, and where the one that is named is not there",
    dealt(i => {
      [
        @m.at(
          shop,
          e => {
            @m.by_maybe(
              e[i.maybe],
              none=shop_pen.apply(makes(e[i.shop], ["may"])),
              missing=shop_pen.apply(makes(e[i.shop], ["open"])),
            )
          },
          (_, _) => @m.always(@m.skip(why="it is there")),
        ),
      ]
    }),
    [not_said("Deal#1", "may"), not_said("Deal#1", "open")],
  ),
  no(
    "leaves_out_no_key",
    "where there is none with this key",
    dealt(i => {
      [
        @m.at(
          card,
          e => {
            @m.by_key(
              [card.f.n.matches(@m.lit(1))],
              missing=card_pen.apply(makes(e[i.shop], ["may"])),
            )
          },
          (_, _) => @m.always(@m.skip(why="it is there")),
        ),
      ]
    }),
    [not_said("Deal#1", "may")],
  ),
  no(
    "leaves_out_each_row",
    "for each of several rows",
    dealt(i => {
      [
        @m.each(
          bulb,
          within=bulb.f.shop,
          of=e => e[i.shop],
          where_=(_, _) => @m.lit(true),
          through=@m.any_order(why="each by itself"),
          (b, _) => @m.always(bulb_pen.apply(makes(b[bulb.f.shop], ["may"]))),
        ),
      ]
    }),
    [not_said("Deal#1", "may")],
  ),
  no(
    "leaves_out_wired",
    "by what happens to another row: it is made, and it comes into a state",
    cards([], wires=w => {
      w.on(bulb.born(), [deals_of_a_bulb()])
      w.on(bulb.f.glow.enters(On), [deals_of_a_bulb()])
    }),
    [
      not_said("m: Bulb born#1", "may"),
      not_said("m: Bulb.glow enters on#1", "may"),
    ],
  ),
  no(
    "leaves_out_when_due",
    "by a timer",
    {
      let late = due("Late")
      cards([late.part()], wires=w => w.on(late.due(), [deals_of_a_bulb()]))
    },
    [not_said("m: Late due#1", "may")],
  ),
  no(
    "leaves_out_answered",
    "by each way an answer can go",
    cards([deals_when_answered()]),
    [
      "completed", "failed", "turned completed", "turned failed", "late completed",
      "late failed",
    ].map(ends => not_said("Ask \{ends}#1", "may")),
  ),
]

///|
fn deals_when_answered() -> @m.Part {
  let p : @m.Process[Bulb, Reply] = bulb_pen.process(
    "Ask",
    state=b => b.glow,
    starts=[On],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=_ => { unit: (), },
    completed=(_, b, _) => deals(b),
    failed=(b, _) => deals(b),
    unknown=Off,
    look_up=@m.never_look_up(why="a try"),
    turned=@m.turned_does(completed=(_, b, _) => deals(b), failed=(b, _) => {
      deals(b)
    }),
    late=@m.late_does(completed=(_, b, _) => deals(b), failed=(b, _) => deals(b)),
  )
  p.part()
}
