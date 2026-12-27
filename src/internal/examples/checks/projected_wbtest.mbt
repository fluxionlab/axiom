// Rows that are there because others are. Nobody writes them.

///|
priv struct Crate {
  shop : @m.Field[Crate, @m.Id[Shop], @m.Link]
  kind : @m.Field[Crate, Int64?, @m.Mutable]
  weight : @m.Field[Crate, Int64, @m.Mutable]
  due : @m.Field[Crate, @m.Time, @m.Fixed]
}

///|
let crate_pen : @m.Pen[Crate] = @m.pen(@m.name("Crate"), c => {
  shop: c.refers("shop_id", shop.name),
  kind: c.mutable("kind", @m.opt(@m.int)),
  weight: c.mutable("weight", @m.int),
  due: c.col("due", @m.time),
})

///|
let crate : @m.Entity[Crate] = crate_pen.entity()

///|
/// All of one kind in one shop.
priv struct Pile {
  shop : @m.Field[Pile, @m.Id[Shop], @m.Link]
  kind : @m.Field[Pile, Int64, @m.Fixed]
  crates : @m.Field[Pile, Int64, @m.Derived]
  weight : @m.Field[Pile, Int64, @m.Derived]
}

///|
let pile : @m.Entity[Pile] = @m.projection(
  @m.name("Pile"),
  of=crate,
  many="crates",
  (g, crates) => {
    shop: g.by_ref("shop_id", crate.f.shop),
    kind: g.maybe_by("kind", crate.f.kind),
    crates,
    weight: g.derived("weight", @m.int),
  },
  where_=x => x[crate.f.weight].more(@m.lit(0L)),
)

///|
/// The crates, their piles, and these.
fn piles(
  beside : Array[@m.Part],
  more~ : (@m.Wiring) -> Unit = _ => (),
) -> Array[@m.Module] {
  [
    @m.module_(
      "piles",
      [crate.part(), pile.part(), shop.part(), bulb.part(), ..beside],
      wires=w => {
        w.compute(
          pile.f.weight,
          @m.sum(
            crate,
            by=@m.alike(crate.f.shop.is_in(pile.f.shop), more=[
              crate.f.kind.maybe_is_in(pile.f.kind),
            ]),
            value=x => x[crate.f.weight],
          ),
        )
        // How many kinds there are.
        w.compute(shop.f.used, @m.count(pile, by=pile.f.shop))
        more(w)
      },
    ),
  ]
}

///|
priv struct Stick {
  pile : @m.Field[Stick, @m.Id[Pile], @m.Link]
}

///|
let stick_pen : @m.Pen[Stick] = @m.pen(@m.name("Stick"), c => {
  pile: c.refers("pile_id", pile.name),
})

///|
let stick : @m.Entity[Stick] = stick_pen.entity()

///|
priv struct Heap {
  crates : @m.Field[Heap, Int64, @m.Derived]
}

///|
let heap : @m.Entity[Heap] = @m.projection(
  @m.name("Heap"),
  of=crate,
  many="crates",
  (_, crates) => { crates, },
)

///|
/// All that fall due in one moment.
priv struct Batch {
  due : @m.Field[Batch, @m.Time, @m.Fixed]
}

///|
let batch : @m.Entity[Batch] = @m.projection(
  @m.name("Batch"),
  of=crate,
  many="crates",
  (g, _) => { due: g.by("due", crate.f.due), },
)

///|
priv struct Piled {
  shop : @m.Field[Piled, @m.Id[Shop], @m.Told]
  kind : @m.Field[Piled, Int64, @m.Told]
}

///|
priv struct Names {
  pile : @m.Field[Names, @m.Id[Pile], @m.Told]
}

///|
/// The pile there is of this kind in this shop.
fn the_pile(i : Piled) -> (@m.Event[Pile, Piled]) -> @m.Target[Pile, Piled] {
  e => {
    @m.by_key(
      [pile.f.shop.matches(e[i.shop]), pile.f.kind.matches(e[i.kind])],
      missing=@m.skip(),
    )
  }
}

///|
fn[V] nothing(of : @m.Entity[V]) -> @m.Step[V] {
  @m.at(of, _ => @m.own_row(), (_, _) => @m.always(@m.skip()))
}

///|
let overdue : @m.Timer[Batch] = @m.timer("Overdue", of=batch, at=f => f.due, while_=_ => {
  @m.lit(true)
})

///|
/// Nobody has it: it is made here once more.
let pile_pen : @m.Pen[Pile] = @m.pen(@m.name("Pile"), c => {
  crates: c.derived("crates", @m.int),
  shop: c.refers("shop_id", shop.name),
  kind: c.col("kind", @m.int),
  weight: c.derived("weight", @m.int),
})

///|
/// The rules of whoever asks for it.
fn piling(does : (Piled) -> Array[@m.Step[Piled]]) -> Array[@m.Module] {
  let turn : @m.Interaction[Piled, Unit, @m.System] = @m.interaction(
    "Piles",
    who=@m.system,
    outcome=@m.done(),
    i => {
      shop: i.arg_id("shop_id", shop.name, @m.anyones()),
      kind: i.arg("kind", @m.int),
    },
  )
  piles([turn.part()], more=w => w.when_asked(turn, (i, _) => does(i)))
}

///|
let projected : Array[Example] = [
  yes(
    "projected",
    "what is there for all of one kind, and counted in turn",
    piles([]),
  ),
  yes(
    "projection_asked",
    "a rule goes by how many there are",
    piling(i => {
      [
        @m.at(pile, the_pile(i), (x, _) => {
          @m.when(x[pile.f.crates].more(@m.lit(9L)), @m.refuse(full)).otherwise(
            @m.skip(),
          )
        }),
      ]
    }),
  ),
  no(
    "projection_of_nothing",
    "of all crates, whatever they are",
    [
      @m.module_(
        "heaps",
        [crate.part(), shop.part(), bulb.part(), heap.part()],
        wires=w => w.compute(shop.f.used, @m.count(bulb, by=bulb.f.shop)),
      ),
    ],
    [
      "C8 Heap: is there for all Crate that have the same in some columns, and none is named: name at least one with by(..)",
    ],
  ),
  no(
    "projection_written",
    "made and removed by rules",
    piling(i => {
      [
        @m.at(pile, the_pile(i), (x, _) => @m.always(pile_pen.apply(x.remove()))),
        @m.at(pile, the_pile(i), (_, _) => {
          @m.always(
            pile_pen.births(a => {
              [pile.f.shop.from(a[pile.f.shop]), pile.f.kind.to(1)]
            }),
          )
        }),
      ]
    }),
    [
      "C33.forged_pen Piles#1: it writes a Pile with a pen that is not its own: only what declares it can",
      "C33.forged_pen Piles#2: it writes a Pile with a pen that is not its own: only what declares it can",
      "C8 Piles#2: makes a Pile, which nobody does: it is there as long as there is a Crate of the kind. Write the Crate",
      "C8 Piles#1: removes a Pile, which nobody does: it is there as long as there is a Crate of the kind. Write the Crate",
      "C2 Pile: this entity is declared in two shapes: the one in a module is Pile(crates int; shop_id id -> Shop; kind int; weight int), the one used is Pile(crates int; shop_id id -> Shop; kind int; weight int)",
    ],
  ),
  no(
    "projection_causes",
    "something is done when there is the first of a kind",
    piles([], more=w => w.on(pile.born(), [nothing(pile)])),
    [
      "C8 piles: Pile born#1: is done when a Pile is made, and that is no cause: it is there as long as there is a Crate of the kind. Do it when something happens to the Crate, and ask how many there are",
    ],
  ),
  no(
    "projection_timer",
    "something is done when all of a kind fall due",
    piles([batch.part(), overdue.part()], more=w => {
      w.on(overdue.due(), [
        @m.at(batch, _ => @m.own_row(), (_, _) => @m.always(@m.skip())),
      ])
    }),
    [
      "C8 Overdue: falls due for a Batch, on which nobody can put down that it did: let it fall due for the Crate",
    ],
  ),
  no(
    "projection_named",
    "somebody says which one by its id",
    piles([
      {
        let looks : @m.Interaction[Names, Unit, @m.System] = @m.interaction(
          "Looks",
          who=@m.system,
          outcome=@m.done(),
          i => { pile: i.arg_id("pile_id", pile.name, @m.anyones()), },
        )
        looks.part()
      },
    ]),
    [
      "C8 Looks.pile_id: is the id of a Pile, which may come by itself while somebody finds that there is none: take shop_id, kind instead, and find it by_key",
    ],
  ),
  no(
    "projection_pointed_at",
    "something refers to all of a kind",
    piles([stick.part()]),
    [
      "C8 Stick.pile_id: refers to a Pile, which goes by itself with the last Crate of the kind: keep the columns these have in common instead",
    ],
  ),
]

///|
let full : @m.Refusal = @m.refusal("full")
