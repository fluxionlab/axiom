///|
/// A row with a column of every kind a decision could want to write anew.
priv struct Slip {
  lamp : @m.Field[Slip, @m.Id[Bulb], @m.Link]
  other : @m.Field[Slip, @m.Id[Bulb]?, @m.Link]
  fixed : @m.Field[Slip, Int64, @m.Fixed]
  open : @m.Field[Slip, Int64, @m.Mutable]
  kept : @m.Field[Slip, Int64, @m.Kept]
  glow : @m.Field[Slip, Glow, @m.Staged]
  worked : @m.Field[Slip, Int64, @m.Derived]
  by : @m.Field[Slip, @m.Id[Shop]?, @m.Stamped]
  no : @m.Field[Slip, Int64, @m.Stamped]
}

///|
let slip_pen : @m.Pen[Slip] = @m.pen(@m.name("Slip"), c => {
  let lamp = c.refers("lamp_id", bulb.name)
  {
    lamp,
    other: c.refers_opt("other_id", bulb.name),
    fixed: c.col("fixed", @m.int),
    open: c.mutable("open", @m.int),
    kept: c.kept("kept", @m.int, starts=0),
    glow: c.state("glow", all=[Off, On], born=[Off]),
    worked: c.derived("worked", @m.int),
    by: c.may_caller("by", shop.name),
    no: c.sequence("no", within=[lamp.col()]),
  }
})

///|
let slip : @m.Entity[Slip] = slip_pen.entity()

///|
priv struct Anew {
  to : @m.Rewrites[Anew, Slip]
}

///|
fn anew(columns : (Slip) -> Array[@m.Col[Slip]]) -> Array[@m.Module] {
  let redo : @m.Interaction[Anew, Unit, @m.System] = @m.interaction(
    "Anew",
    who=@m.system,
    outcome=@m.done(),
    i => { to: i.rewrites(slip, columns, blind="a try"), },
    decide=(_, _, _) => [],
  )
  bulbs([redo.part(), slip.part()], wires=w => {
    w.compute(slip.f.worked, @m.lookup(slip.f.lamp.then(bulb.f.times)))
  })
}

///|
/// One value of the shop, over its bulbs.
fn kept_of_bulbs(
  formula : @m.Formula[Shop, Int64, @m.Derived],
) -> Array[@m.Module] {
  bulbs([], counted=false, wires=w => w.compute(shop.f.used, formula))
}

///|
/// Both ends of a line, that goes by the row above, and by a column computed itself.
priv struct Pane {
  shop : @m.Field[Pane, @m.Id[Shop], @m.Link]
  times : @m.Field[Pane, Int64, @m.Mutable]
  worked : @m.Field[Pane, Int64, @m.Derived]
}

///|
let pane_pen : @m.Pen[Pane] = @m.pen(@m.name("Pane"), c => {
  shop: c.refers("shop_id", shop.name),
  times: c.mutable("times", @m.int),
  worked: c.derived("worked", @m.int),
})

///|
let pane : @m.Entity[Pane] = pane_pen.entity()

///|
priv struct Hall {
  last : @m.Field[Hall, Int64?, @m.Derived]
  first : @m.Field[Hall, Int64?, @m.Derived]
}

///|
priv struct Stand {
  hall : @m.Field[Stand, @m.Id[Hall], @m.Link]
  pane : @m.Field[Stand, @m.Id[Pane], @m.Link]
  times : @m.Field[Stand, Int64, @m.Mutable]
  worked : @m.Field[Stand, Int64, @m.Derived]
}

///|
let hall_pen : @m.Pen[Hall] = @m.pen(@m.name("Hall"), c => {
  last: c.derived("last", @m.opt(@m.int)),
  first: c.derived("first", @m.opt(@m.int)),
})

///|
let hall : @m.Entity[Hall] = hall_pen.entity()

///|
let stand_pen : @m.Pen[Stand] = @m.pen(@m.name("Stand"), c => {
  hall: c.refers("hall_id", hall.name),
  pane: c.refers("pane_id", pane.name),
  times: c.mutable("times", @m.int),
  worked: c.derived("worked", @m.int),
})

///|
let stand : @m.Entity[Stand] = stand_pen.entity()

///|
let stand_worked : @m.Condition[Stand] = @m.condition("worked", of=stand, s => {
  s[stand.f.worked].more(@m.lit(3))
})

///|
let stand_far : @m.Condition[Stand] = @m.condition("far", of=stand, s => {
  s[stand.f.pane.then(pane.f.times)].more(@m.lit(3))
})

///|
/// The last and the first stand of a hall, as far as this holds of it.
fn halls(where_ : @m.Condition[Stand]) -> Array[@m.Module] {
  let holds = (s : @m.Raw[Stand, @m.Plain]) => s.holds(where_)
  bulbs([pane.part(), hall.part(), stand.part()], wires=w => {
    w.compute(pane.f.worked, @m.lookup(pane.f.shop.then(shop.f.tax)))
    w.compute(stand.f.worked, @m.lookup(stand.f.pane.then(pane.f.times)))
    w.compute(
      hall.f.last,
      @m.latest(
        stand,
        by=stand.f.hall,
        value=s => s[stand.f.times],
        order=s => s[stand.f.times],
        where_=holds,
      ),
    )
    w.compute(
      hall.f.first,
      @m.earliest(
        stand,
        by=stand.f.hall,
        value=s => s[stand.f.times],
        order=s => s[stand.f.times],
        where_=holds,
      ),
    )
  })
}

///|
let stand_new : @m.Condition[Stand] = @m.condition("new", of=stand, s => {
  s[stand.f.times].equals(@m.lit(0))
})

///|
/// Who has worked in it, and the last name that was told there.
priv struct Desk {
  whose : @m.Field[Desk, @m.Id[Shop], @m.Link]
  told : @m.Field[Desk, @m.Personal[String]?, @m.Derived]
}

///|
priv struct Word {
  desk : @m.Field[Word, @m.Id[Desk], @m.Link]
  whose : @m.Field[Word, @m.Id[Shop], @m.Link]
  text : @m.Field[Word, @m.Personal[String], @m.Fixed]
  at : @m.Field[Word, Int64, @m.Fixed]
}

///|
let few_words : @m.Type[String] = @m.text(least=0, most=9)

///|
fn desks(held : Bool) -> Array[@m.Module] {
  let desk_pen : @m.Pen[Desk] = @m.pen(@m.name("Desk"), c => {
    let whose = c.refers("whose", shop.name)
    let told = c.derived("told", @m.opt(@m.personal(few_words)))
    { whose, told: if held { c.held_by(told, whose) } else { told }, }
  })
  let desk : @m.Entity[Desk] = desk_pen.entity()
  let word_pen : @m.Pen[Word] = @m.pen(@m.name("Word"), c => {
    let whose = c.refers("whose", shop.name)
    {
      desk: c.refers("desk_id", desk.name),
      whose,
      text: c.held_by(c.col("text", @m.personal(few_words)), whose),
      at: c.col("at", @m.int),
    }
  })
  let word : @m.Entity[Word] = word_pen.entity()
  bulbs([desk.part(), word.part()], wires=w => {
    w.compute(
      desk.f.told,
      @m.latest(word, by=word.f.desk, value=x => x[word.f.text], order=x => {
        x[word.f.at]
      }),
    )
  })
}

///|
/// An interaction of this name whose rule is one a process or a timer could have as well.
fn turned_by_name(name : String) -> @m.Module {
  turned(name~, i => {
    [
      @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
        @m.always(bulb_pen.apply(b.set(bulb.f.times, @m.lit(2))))
      }),
    ]
  })
}

///|
fn rewritten(column : String, why : String) -> Array[String] {
  ["C20 Anew: Slip.\{column} cannot be rewritten: \{why}"]
}

///|
fn two_rules(name : String) -> Array[String] {
  [
    "C2 \{name}: two rules have this name, for an interaction, a process, a timer or a module has the name of another: rename one",
  ]
}

///|
fn not_of_the_row(asks : String) -> Array[String] {
  let why = "and is not computed anew when that one changes: it can only go by columns Stand is given itself"
  ["first", "last"].map(c => "C8 Hall.\{c}: asks \{asks}, \{why}")
}

///|
let each_way : Array[Example] = [
  // Each kind of column that only the kernel writes, or nobody after the row is born.
  no(
    "rewrites_computed",
    "what is computed",
    anew(s => [s.worked.col()]),
    rewritten(
      "worked", "it is computed: take it out of rewrites, and it follows by itself",
    ),
  ),
  no(
    "rewrites_stamped",
    "whoever made the row",
    anew(s => [s.by.col()]),
    rewritten("by", "it is stamped with whoever made the row"),
  ),
  no(
    "rewrites_counted",
    "the number the kernel gives",
    anew(s => [s.no.col()]),
    rewritten("no", "it is counted by the kernel"),
  ),
  no(
    "rewrites_fixed",
    "what stays as it was born",
    anew(s => [s.fixed.col()]),
    rewritten("fixed", "it is not mutable"),
  ),
  no(
    "rewrites_reference",
    "where the row hangs",
    anew(s => [s.lamp.col()]),
    rewritten("lamp_id", "it is not mutable"),
  ),
  no(
    "rewrites_loose_reference",
    "a reference that may be of nothing",
    anew(s => [s.other.col()]),
    rewritten("other_id", "it is not mutable"),
  ),
  no(
    "rewrites_two",
    "one that may be and two that may not: each of the two is told",
    anew(s => [s.fixed.col(), s.open.col(), s.no.col()]),
    [
      ..rewritten("fixed", "it is not mutable"),
      ..rewritten("no", "it is counted by the kernel"),
    ],
  ),
  yes(
    "rewrites_kept",
    "what has a value to start with, and what is mutable",
    anew(s => [s.kept.col(), s.open.col()]),
  ),
  // What a computed column goes by.
  no(
    "last_by_computed",
    "the last and the first, as far as something holds that is computed itself",
    halls(stand_worked),
    not_of_the_row("Stand.worked, which is computed itself"),
  ),
  no(
    "last_by_another_row",
    "the last and the first, by the row above",
    halls(stand_far),
    not_of_the_row("Pane.times of the row Stand.pane_id refers to"),
  ),
  yes("last_by_the_row", "by the row itself", halls(stand_new)),
  yes(
    "sum_of_the_row",
    "a sum without a condition",
    kept_of_bulbs(@m.sum(bulb, by=bulb.f.shop, value=bulb.f.times)),
  ),
  // Names of rules the kernel makes itself.
  no(
    "named_as_completed",
    "an interaction with the name a process gives what it does when it is completed",
    [..bulbs([sends("Send")]), turned_by_name("Send completed")],
    two_rules("Send completed#1"),
  ),
  no(
    "named_as_failed",
    "the same, when it has failed",
    [..bulbs([sends("Send")]), turned_by_name("Send failed")],
    two_rules("Send failed#1"),
  ),
  yes(
    "named_much_alike",
    "names that only begin alike",
    [
      ..bulbs(due=[due("Late")], [sends("Send")]),
      turned_by_name("Sends completed"),
      turned_by_name("Late dues"),
    ],
  ),
  yes(
    "one_name_for_each_kind",
    "a process, a timer, a setting and an interaction of one name",
    [
      ..bulbs(due=[due("Send")], [
        sends("Send"),
        @m.setting("Send", @m.int).part(),
      ]),
      turned_by_name("Send"),
    ],
  ),
  // The row that causes a rule.
  yes("own_row_of_a_timer", "the row that is due", bulbs([], due=[due("Late")])),
  yes(
    "own_row_of_an_answer",
    "the row that is answered",
    bulbs([sends("Send")]),
  ),
  // Personal data that is computed.
  no(
    "computed_of_nobody",
    "the last name that was told, and nobody whose it is",
    desks(false),
    [
      "C18 Desk.told: is personal: say whose it is (held_by), or erasing will not find it",
    ],
  ),
  yes("computed_of_somebody", "the same, and whose", desks(true)),
]
