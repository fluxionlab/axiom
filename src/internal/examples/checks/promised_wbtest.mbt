// What is said of a declaration where it is written, one example for each way to go against it.

///|
/// What one wrote, and one more who may see it once he is named.
priv struct Letter {
  by : @m.Field[Letter, @m.Id[Shop], @m.Link]
  to : @m.Field[Letter, @m.Points[Shop]?, @m.Mutable]
  of : @m.Field[Letter, Int64, @m.Mutable]
  text : @m.Field[Letter, @m.Personal[String], @m.Fixed]
}

///|
let letter : @m.Entity[Letter] = @m.entity(@m.name("Letter"), c => {
  let by = c.refers("by_id", shop.name)
  let to = c.mutable("to", @m.opt(@m.points_to(shop.name, why="told once")))
  let text = c.held_by(c.col("text", @m.personal(few_words)), by)
  {
    by,
    to,
    of: c.mutable("of", @m.int),
    text: c.shared_with(text, to.written_once()),
  }
})

///|
priv struct Passed {
  letter : @m.Field[Passed, @m.Id[Letter], @m.Told]
  by : @m.Field[Passed, @m.Id[Shop], @m.Told]
}

///|
let open_yet : @m.Condition[Letter] = @m.condition("open_yet", of=letter, l => {
  l[letter.f.to].is_none() & l[letter.f.of].more(@m.lit(0))
})

///|
fn letters(does : (Passed) -> Array[@m.Step[Passed]]) -> Array[@m.Module] {
  let pass : @m.Interaction[Passed, Unit, @m.System] = @m.interaction(
    "Pass",
    who=@m.system,
    outcome=@m.done(),
    i => {
      letter: i.arg_id(
        "letter_id",
        letter.name,
        @m.anyones().on_its_own(why="a try"),
      ),
      by: i.arg_id("by_id", shop.name, @m.anyones().on_its_own(why="a try")),
    },
    does=(i, _) => does(i),
  )
  bulbs([letter.part(), pass.part()])
}

///|
/// The one letter, and what becomes of it.
fn passed(
  cases : (@m.Host[Letter, Passed], @m.Event[Letter, Passed], Passed) -> @m.Cases[
    Letter,
    Passed,
  ],
) -> Array[@m.Module] {
  letters(i => {
    [@m.at(letter, e => @m.by_id(e[i.letter]), (l, e) => cases(l, e, i))]
  })
}

///|
/// Written where this holds.
fn passed_when(
  cond : (@m.Host[Letter, Passed]) -> @m.Expr[Letter, Passed, Bool],
) -> Array[@m.Module] {
  passed((l, e, i) => {
    @m.when(cond(l), @m.apply(l.set(letter.f.to, @m.some(e[i.by].pointer())))).otherwise(
      @m.skip(why="somebody has it"),
    )
  })
}

///|
/// All letters of a shop.
fn passed_each(
  where_ : (@m.Raw[Letter, Passed]) -> @m.Expr[Letter, Passed, Bool],
) -> Array[@m.Module] {
  letters(i => {
    [
      @m.each(
        letter,
        within=letter.f.by,
        of=e => e[i.by],
        where_=(l, _) => where_(l),
        any_order="each by itself",
        (l, e) => {
          @m.always(@m.apply(l.set(letter.f.to, @m.some(e[i.by].pointer()))))
        },
      ),
    ]
  })
}

///|
let twice = "C18 Pass#1: writes Letter.to, which is said to be written once (written_once), and does not ask that it is still empty: whoever it named before has seen what is shared with him, and now another would. Put the change under when(..), and ask there that to is_none(), joined by & to whatever else is asked"

///|
let promised : Array[Example] = [
  no(
    "written_twice",
    "what is written once, written whatever it holds",
    passed((l, e, i) => {
      @m.always(@m.apply(l.set(letter.f.to, @m.some(e[i.by].pointer()))))
    }),
    [twice],
  ),
  no(
    "written_twice_empty",
    "the same with nothing: after that it could be written again",
    passed((l, _, _) => @m.always(@m.apply(l.set(letter.f.to, @m.none())))),
    [twice],
  ),
  no(
    "written_twice_or",
    "it is asked for in one half of an or",
    passed_when(l => l[letter.f.to].is_none() | l[letter.f.of].more(@m.lit(0))),
    [twice],
  ),
  no(
    "written_twice_not",
    "it is asked that it is not empty",
    passed_when(l => l[letter.f.to].is_none().negate()),
    [twice],
  ),
  no(
    "written_twice_each",
    "many rows, and nothing asked of them",
    passed_each(l => l[letter.f.of].more(@m.lit(0))),
    [twice],
  ),
  no(
    "written_twice_rewritten",
    "it is part of a version a decision hands over",
    versioned(l => l[letter.f.of].more(@m.lit(0))),
    [twice.replace(old="Pass#1", new="Redo#1")],
  ),
  yes(
    "written_once_rewritten",
    "the same, and it is asked that it is still empty",
    versioned(l => l[letter.f.to].is_none()),
  ),
  yes(
    "written_at_birth",
    "a new row names him at once: he is the first",
    letters(i => {
      [
        @m.at(shop, e => @m.by_id(e[i.by]), (s, e) => {
          @m.always(
            @m.apply(
              @m.born(letter, l => {
                [
                  letter.f.by.from(s.id()),
                  letter.f.to.from(@m.some(e[i.by].pointer())),
                  letter.f.of.from(@m.lit(0L)),
                  letter.f.text.from(@m.lit("a word").as_personal()),
                ]
              }),
            ),
          )
        }),
      ]
    }),
  ),
  yes(
    "written_once",
    "it is asked that it is still empty",
    passed_when(l => l[letter.f.to].is_none()),
  ),
  yes(
    "written_once_and",
    "that, and more",
    passed_when(l => l[letter.f.of].more(@m.lit(0)) & l[letter.f.to].is_none()),
  ),
  yes(
    "written_once_named",
    "that, asked by a condition with a name",
    passed_when(l => l.holds(open_yet)),
  ),
  yes(
    "written_once_each",
    "many rows, those only where it is still empty",
    passed_each(l => l.holds(open_yet)),
  ),
  yes(
    "written_beside",
    "another column of the same row",
    passed((l, _, _) => @m.always(@m.apply(l.set(letter.f.of, @m.lit(1))))),
  ),
  // ---- what goes by a setting and is kept
  no(
    "count_by_a_setting",
    "a count of those below what is set",
    counted_by(b => b[bulb.f.times].less(most.now())),
    [kept_by("Shop.used: it is computed, and", in_total)],
  ),
  no(
    "count_by_a_named_setting",
    "the same, asked by a condition with a name",
    counted_by(b => b.holds(below_most)),
    [kept_by("Shop.used: it is computed, and", in_total)],
  ),
  no(
    "last_by_a_setting",
    "the last of what is worked out with what is set",
    latest_by(n => n + most.now(), n => n),
    [kept_by("Roof.last: it is computed, and", in_total)],
  ),
  no(
    "order_by_a_setting",
    "the last, in an order that goes by what is set",
    latest_by(n => n, n => n + most.now()),
    [kept_by("Roof.last: it is computed, and", in_total)],
  ),
  no(
    "check_by_a_setting",
    "a check of the rows that goes by what is set",
    checked_by(n => n.at_most(most.now())),
    [kept_by("Box: a check of its rows", in_check)],
  ),
  yes(
    "count_by_a_number",
    "a count of those below a number that is written there",
    counted_by(b => b[bulb.f.times].less(@m.lit(3))),
  ),
  yes(
    "check_by_a_number",
    "a check of the rows that goes by a number that is written there",
    checked_by(n => n.at_most(@m.lit(3))),
  ),
  yes(
    "rule_by_a_setting",
    "a rule asks for what is set when it is done",
    bulbs([
      most.part(),
      turned(i => {
        [
          @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
            @m.when(
              b[bulb.f.times].less(most.now()),
              @m.apply(b.set(bulb.f.times, most.now())),
            ).otherwise(@m.skip(why="it has them"))
          }),
        ]
      }),
    ]),
  ),
  // ---- what nothing computes
  no(
    "not_computed",
    "a count, and nobody says of what",
    bulbs([], counted=false),
    [
      "C8 Shop.used: is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
    ],
  ),
]

///|
let most : @m.Setting[Int64] = @m.setting("most", @m.int)

///|
let below_most : @m.Condition[Bulb] = @m.condition("below_most", of=bulb, b => {
  b[bulb.f.times].less(most.now())
})

///|
let in_total = "keep the value in a column of the row, or ask for it in the rule or the decision that uses the total"

///|
let in_check = "ask for it in the checks of the interaction, or in the rule that writes the row"

///|
fn kept_by(what : String, instead : String) -> String {
  "C72 \{what} goes by the setting most, which may be another the next time the application is opened, and what is stored already would stay as it is: \{instead}"
}

///|
fn counted_by(
  where_ : (@m.Raw[Bulb, @m.Plain]) -> @m.Expr[Bulb, @m.Plain, Bool],
) -> Array[@m.Module] {
  bulbs([most.part()], counted=false, wires=w => {
    w.compute(shop.f.used, @m.count(bulb, by=bulb.f.shop, where_~))
  })
}

///|
priv struct Box {
  n : @m.Field[Box, Int64, @m.Mutable]
}

///|
fn checked_by(
  cond : (@m.Expr[Box, @m.Plain, Int64]) -> @m.Expr[Box, @m.Plain, Bool],
) -> Array[@m.Module] {
  let box : @m.Entity[Box] = @m.entity(
    @m.name("Box"),
    c => { n: c.mutable("n", @m.int), },
    checks=b => {
      [
        @m.check(
          x => cond(x[b.n]),
          or_refuse=@m.refusal("too_many", status=409),
        ),
      ]
    },
  )
  bulbs([most.part(), box.part()])
}

///|
priv struct Roof {
  last : @m.Field[Roof, Int64?, @m.Derived]
}

///|
let roof : @m.Entity[Roof] = @m.entity(@m.name("Roof"), c => {
  last: c.derived("last", @m.opt(@m.int)),
})

///|
priv struct Tile {
  roof : @m.Field[Tile, @m.Id[Roof], @m.Link]
  times : @m.Field[Tile, Int64, @m.Mutable]
}

///|
let tile : @m.Entity[Tile] = @m.entity(@m.name("Tile"), c => {
  roof: c.refers("roof_id", roof.name),
  times: c.mutable("times", @m.int),
})

///|
/// This of the last tile of a roof, in this order.
fn latest_by(
  value : (@m.Expr[Tile, @m.Plain, Int64]) -> @m.Expr[Tile, @m.Plain, Int64],
  order : (@m.Expr[Tile, @m.Plain, Int64]) -> @m.Expr[Tile, @m.Plain, Int64],
) -> Array[@m.Module] {
  bulbs([most.part(), roof.part(), tile.part()], wires=w => {
    w.compute(
      roof.f.last,
      @m.latest(tile, by=tile.f.roof, value=t => value(t[tile.f.times]), order=t => {
        order(t[tile.f.times])
      }),
    )
  })
}

///|
priv struct Redone {
  letter : @m.Field[Redone, @m.Id[Letter], @m.Told]
  version : @m.Rewrites[Redone, Letter]
}

///|
/// A decision makes a new version of a letter, and it is written where this holds.
fn versioned(
  cond : (@m.Host[Letter, Redone]) -> @m.Expr[Letter, Redone, Bool],
) -> Array[@m.Module] {
  let redo : @m.Interaction[Redone, Unit, @m.System] = @m.interaction(
    "Redo",
    who=@m.system,
    outcome=@m.done(),
    i => {
      letter: i.arg_id("letter_id", letter.name, @m.anyones()),
      version: i.rewrites(letter, l => [l.to.col()], blind="a try"),
    },
    decide=(_, _, _) => [],
    does=(i, _) => {
      [
        @m.at(letter, e => @m.by_id(e[i.letter]), (l, _) => {
          @m.when(cond(l), @m.apply(l.rewrite(i.version))).otherwise(
            @m.skip(why="somebody has it"),
          )
        }),
      ]
    },
  )
  bulbs([letter.part(), redo.part()])
}
