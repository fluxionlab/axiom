// What is said of a declaration where it is written, one example for each way to go against it.

///|
/// What one wrote, and one more who may see it once he is named.
priv struct Letter {
  by : @m.Field[Letter, @m.Id[Shop], @m.Link]
  to : @m.Field[Letter, @m.Points[Shop]?, @m.Mutable]
  of : @m.Field[Letter, Int64, @m.Mutable]
  /// The one it answers.
  answers : @m.Field[Letter, @m.Id[Letter], @m.Link]
  day : @m.Field[Letter, @m.Time, @m.Fixed]
  glow : @m.Field[Letter, Glow, @m.Staged]
  text : @m.Field[Letter, @m.Personal[String], @m.Fixed]
}

///|
let letter_pen : @m.Pen[Letter] = @m.pen(@m.name("Letter"), c => {
  let by = c.refers("by_id", shop.name)
  let to = c.mutable("to", @m.opt(@m.points_to(shop.name, why="told once")))
  let text = c.held_by(c.col("text", @m.personal(few_words)), by)
  {
    by,
    to,
    of: c.mutable("of", @m.int),
    answers: c.refers("answers_id", @m.name("Letter")),
    day: c.col("day", @m.time),
    glow: c.state("glow", all=[Off, On], born=[Off]),
    text: c.shared_with(text, to.written_once()),
  }
})

///|
let letter : @m.Entity[Letter] = letter_pen.entity()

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
fn letters(
  does : (Passed) -> Array[@m.Step[Passed]],
  checks~ : Array[@m.Check[Passed]] = [],
) -> Array[@m.Module] {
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
    checks=_ => checks,
  )
  bulbs([letter.part(), pass.part()], wires=w => {
    w.when_asked(pass, (i, _) => does(i))
  })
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
    @m.when(
      cond(l),
      letter_pen.apply(l.set(letter.f.to, @m.some(e[i.by].pointer()))),
    ).otherwise(@m.skip(why="somebody has it"))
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
        through=@m.any_order(why="each by itself"),
        (l, e) => {
          @m.always(
            letter_pen.apply(l.set(letter.f.to, @m.some(e[i.by].pointer()))),
          )
        },
      ),
    ]
  })
}

///|
/// Written with nothing, and nothing asked.
fn[V] emptied() -> @m.Step[V] {
  @m.at(letter, _ => @m.own_row(), (l, _) => empties(l))
}

///|
fn[V] empties(l : @m.Host[Letter, V]) -> @m.Cases[Letter, V] {
  @m.always(letter_pen.apply(l.set(letter.f.to, @m.none())))
}

///|
fn posted() -> @m.Part {
  let post : @m.Process[Letter, Reply] = letter_pen.process(
    "Post",
    state=l => l.glow,
    starts=[On],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=_ => { unit: (), },
    completed=(_, l, _) => empties(l),
    failed=(l, _) => empties(l),
    unknown=Off,
    look_up=@m.never_look_up(why="a try"),
    turned=@m.turned_does(completed=(_, l, _) => empties(l), failed=(l, _) => {
      empties(l)
    }),
    late=@m.late_does(completed=(_, l, _) => empties(l), failed=(l, _) => {
      empties(l)
    }),
  )
  post.part()
}

///|
let twice = "C18 Pass#1: writes Letter.to, which is said to be written once (written_once), and does not ask that it is still empty: whoever it named before has seen what is shared with him, and now another would. Put the change under when(..), and ask there that to is_none(), joined by & to whatever else is asked"

///|
let promised : Array[Example] = [
  no(
    "nothing_when_due",
    "a timer, and nobody says what is done then",
    bulbs([due("Late").part()]),
    [
      "C1 Late: no module says what is done when it is due: say it in the wires of one, with on(timer.due(), ..), or leave the timer out",
    ],
  ),
  yes(
    "due_told_elsewhere",
    "another module says it, and a third says more",
    {
      let late = due("Late")
      let more = (name : String) => {
        @m.module_(name, [], wires=w => w.on(late.due(), [counted_on()]))
      }
      [..bulbs([late.part()]), more("one"), more("two")]
    },
  ),
  no(
    "written_twice",
    "what is written once, written whatever it holds",
    passed((l, e, i) => {
      @m.always(
        letter_pen.apply(l.set(letter.f.to, @m.some(e[i.by].pointer()))),
      )
    }),
    [twice],
  ),
  no(
    "written_twice_empty",
    "the same with nothing: after that it could be written again",
    passed((l, _, _) => {
      @m.always(letter_pen.apply(l.set(letter.f.to, @m.none())))
    }),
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
            letter_pen.births(l => {
              [
                letter.f.by.from(s.id()),
                letter.f.to.from(@m.some(e[i.by].pointer())),
                letter.f.of.from(@m.lit(0L)),
                letter.f.answers.from(e[i.letter]),
                letter.f.day.from(e.now()),
                letter.f.glow.born(Off),
                letter.f.text.from(@m.lit("a word").as_personal()),
              ]
            }),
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
  no(
    "written_twice_second_branch",
    "the first branch asks that it is still empty, and the second one writes it",
    passed((l, e, i) => {
      let to = letter_pen.apply(l.set(letter.f.to, @m.some(e[i.by].pointer())))
      @m.when(l[letter.f.to].is_none(), to)
      .when(l[letter.f.of].more(@m.lit(0)), to)
      .otherwise(@m.skip(why="somebody has it"))
    }),
    [twice],
  ),
  no(
    "written_twice_above",
    "it is asked of the row a reference leads to",
    passed_when(l => l[letter.f.answers.then(letter.f.to)].is_none()),
    [twice],
  ),
  no(
    "written_twice_above_named",
    "the same by a condition with a name",
    passed_when(l => l.holds_at(letter.f.answers, open_yet)),
    [twice],
  ),
  no(
    "written_twice_wired",
    "a rule wired to what happens to the row",
    bulbs([letter.part()], wires=w => w.on(letter.born(), [emptied()])),
    [twice.replace(old="Pass#1", new="m: Letter born#1")],
  ),
  no(
    "written_twice_when_due",
    "a rule of a timer",
    {
      let late = @m.timer("Late", of=letter, at=l => l.day, while_=_ => {
        @m.lit(true)
      })
      bulbs([letter.part(), late.part()], wires=w => {
        w.on(late.due(), [emptied()])
      })
    },
    [twice.replace(old="Pass#1", new="m: Late due#1")],
  ),
  no(
    "written_twice_answered",
    "a rule for each way an answer can go, those for one that is taken back and one that comes late among them",
    bulbs([letter.part(), posted()]),
    [
      "completed", "failed", "turned completed", "turned failed", "late completed",
      "late failed",
    ].map(ends => twice.replace(old="Pass#1", new="Post \{ends}#1")),
  ),
  yes(
    "written_beside",
    "another column of the same row",
    passed((l, _, _) => {
      @m.always(letter_pen.apply(l.set(letter.f.of, @m.lit(1))))
    }),
  ),
  // ---- whether a row was made in this dispatch
  no(
    "newborn_walked_to",
    "of a row that is walked to from the one the rule is about",
    tagged(t => t.holds_at(tag.f.shop, new_shop)),
    ["C62 Pass#1: \{not_afar}"],
  ),
  no(
    "newborn_given",
    "of what is given, which is no row",
    letters(_ => [], checks=[
      @m.check(i => i.newborn(), or_refuse=@m.refusal("old", status=409)),
    ]),
    [
      "C62 Pass: asks whether what is given was made in this dispatch (newborn), and it is no row: ask it in a rule about the row that is meant",
    ],
  ),
  yes("newborn", "of the one the rule is about", tagged(t => t.newborn())),
  yes(
    "newborn_held",
    "the same by a condition with a name",
    tagged(t => t.holds(new_tag)),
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
    [
      ..bulbs([most.part()]),
      turned(i => {
        [
          @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
            @m.when(
              b[bulb.f.times].less(most.now()),
              bulb_pen.apply(b.set(bulb.f.times, most.now())),
            ).otherwise(@m.skip(why="it has them"))
          }),
        ]
      }),
    ],
  ),
  // ---- values that are none
  no(
    "zone_in_a_rule",
    "a rule asks what the clocks show in a place that has none",
    [..bulbs([]), turned(i => [lit_after_noon(i, nowhere)])],
    ["C3 Turn#1: \{no_zone}"],
  ),
  no(
    "zone_in_a_check",
    "a check of the rows does, through a condition with a name",
    {
      let box_pen : @m.Pen[Bulb] = @m.pen(
        @m.name("Box"),
        c => {
          shop: c.refers("shop_id", shop.name),
          times: c.mutable("times", @m.int),
          glow: c.state("glow", all=[Off, On], born=[Off]),
          lit_at: c.mutable("lit_at", @m.time),
        },
        checks=b => {
          [
            @m.check(
              x => x[b.lit_at].minute_of_day(@m.lit(nowhere)).less(@m.lit(720)),
              or_refuse=@m.refusal("too_late", status=409),
            ),
          ]
        },
      )
      let box : @m.Entity[Bulb] = box_pen.entity()
      bulbs([box.part()])
    },
    ["C3 Box: \{no_zone}"],
  ),
  no(
    "zone_in_a_count",
    "a count of those that were lit in the morning there",
    counted_by(b => b.holds(lit_early)),
    ["C3 Shop.used: \{no_zone}"],
  ),
  no(
    "zone_in_a_query",
    "a query chooses its rows by it",
    looks(
      look([bulb_grant("sees_lit_at", b => [b.lit_at.see()])], where_=(b, _, _) => {
        b.holds(lit_early)
      }),
    ),
    ["C3 look: \{no_zone}"],
  ),
  no(
    "zone_in_a_policy",
    "a policy does",
    looks(
      look([
        @m.grant(
          "early_only",
          of=bulb,
          to=@m.anyone,
          allows=(b, _) => b.holds(lit_early),
          shows=b => [b.times.see()],
        ),
      ]),
    ),
    ["C3 early_only: \{no_zone}"],
  ),
  yes(
    "zone_that_is_there",
    "the same rule, of a place that has clocks",
    [..bulbs([]), turned(i => [lit_after_noon(i, @m.zone("Asia/Tokyo"))])],
  ),
  no(
    "json_of_no_number",
    "JSON in the code with a number in it that is none",
    drawn({ "width": Json::number(0.0 / 0.0) }),
    [
      "C3 m: Plan born#1: {\"width\":\"NaN\"} is written there and cannot be kept: what is wanted is JSON without NaN and infinity",
    ],
  ),
  no(
    "json_of_half_a_letter",
    "with half of a letter in it",
    drawn({ "name": Json::string(half_a_letter) }),
    [
      "C3 m: Plan born#1: {\"name\":\"\u{FFFD}\"} is written there and cannot be kept: what is wanted is JSON without half of a surrogate pair",
    ],
  ),
  no(
    "json_too_deep",
    "deeper than it can be read again",
    drawn(deep_json(2000)),
    [
      "C3 m: Plan born#1: \{"[".repeat(60)}.. is written there and cannot be kept: what is wanted is JSON of at most 256 levels",
    ],
  ),
  yes("json_null", "JSON that says there is nothing", drawn(Json::null())),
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
  let box_pen : @m.Pen[Box] = @m.pen(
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
  let box : @m.Entity[Box] = box_pen.entity()
  bulbs([most.part(), box.part()])
}

///|
priv struct Roof {
  last : @m.Field[Roof, Int64?, @m.Derived]
}

///|
let roof_pen : @m.Pen[Roof] = @m.pen(@m.name("Roof"), c => {
  last: c.derived("last", @m.opt(@m.int)),
})

///|
let roof : @m.Entity[Roof] = roof_pen.entity()

///|
priv struct Tile {
  roof : @m.Field[Tile, @m.Id[Roof], @m.Link]
  times : @m.Field[Tile, Int64, @m.Mutable]
}

///|
let tile_pen : @m.Pen[Tile] = @m.pen(@m.name("Tile"), c => {
  roof: c.refers("roof_id", roof.name),
  times: c.mutable("times", @m.int),
})

///|
let tile : @m.Entity[Tile] = tile_pen.entity()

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
  )
  bulbs([letter.part(), redo.part()], wires=w => {
    w.when_asked(redo, (i, _) => {
      [
        @m.at(letter, e => @m.by_id(e[i.letter]), (l, _) => {
          @m.when(cond(l), letter_pen.apply(l.rewrite(i.version))).otherwise(
            @m.skip(why="somebody has it"),
          )
        }),
      ]
    })
  })
}

///|
let nowhere : @m.Zone = @m.zone("Nowhere/At_All")

///|
let no_zone = "there is no time zone \"Nowhere/At_All\": write its IANA name, as Asia/Tokyo, with capitals where it has them"

///|
let lit_early : @m.Condition[Bulb] = @m.condition("lit_early", of=bulb, b => {
  b[bulb.f.lit_at].minute_of_day(@m.lit(nowhere)).less(@m.lit(720))
})

///|
fn lit_after_noon(i : Turned, zone : @m.Zone) -> @m.Step[Turned] {
  @m.at(bulb, e => @m.by_id(e[i.bulb]), (b, _) => {
    @m.when(
      b[bulb.f.lit_at].minute_of_day(@m.lit(zone)).more(@m.lit(720)),
      bulb_pen.apply(b.set(bulb.f.times, @m.lit(1))),
    ).otherwise(@m.skip(why="it was lit in the morning"))
  })
}

///|
priv struct Plan {
  shape : @m.Field[Plan, Json, @m.Mutable]
}

///|
/// A rule that writes this into a column.
fn drawn(shape : Json) -> Array[@m.Module] {
  let sheet_pen : @m.Pen[Plan] = @m.pen(@m.name("Plan"), c => {
    shape: c.mutable("shape", @m.not_personal(@m.json, why="a drawing")),
  })
  let sheet : @m.Entity[Plan] = sheet_pen.entity()
  bulbs([sheet.part()], wires=w => {
    w.on(sheet.born(), [
      @m.at(sheet, _ => @m.own_row(), (p, _) => {
        @m.always(sheet_pen.apply(p.set(sheet.f.shape, @m.lit(shape))))
      }),
    ])
  })
}

///|
fn deep_json(levels : Int32) -> Json {
  let mut out = Json::null()
  for _ in 0..<levels {
    out = [out]
  }
  out
}

///|
let not_afar = "asks whether a row that a reference leads to was made in this dispatch (newborn), and that is only known of the row the rule is about: ask it in a rule about that row"

///|
let new_shop : @m.Condition[Shop] = @m.condition("new_shop", of=shop, s => {
  s.newborn()
})

///|
/// One word for each shop.
priv struct Tag {
  shop : @m.Field[Tag, @m.Id[Shop], @m.Link]
  times : @m.Field[Tag, Int64, @m.Mutable]
}

///|
let tag_pen : @m.Pen[Tag] = @m.pen(
  @m.name("Tag"),
  c => {
    shop: c.refers("shop_id", shop.name),
    times: c.mutable("times", @m.int),
  },
  keys=t => [@m.key([t.shop.col()], or_refuse=@m.refusal("tagged", status=409))],
)

///|
let tag : @m.Entity[Tag] = tag_pen.entity()

///|
let new_tag : @m.Condition[Tag] = @m.condition("new_tag", of=tag, t => {
  t.newborn()
})

///|
/// About the tag of a shop, that there is or that is made.
fn tagged(
  cond : (@m.Host[Tag, Passed]) -> @m.Expr[Tag, Passed, Bool],
) -> Array[@m.Module] {
  [
    ..letters(i => {
      [
        @m.at(
          tag,
          e => {
            tag_pen.or_born([tag.f.shop.matches(e[i.by])], [
              tag.f.times.from(@m.lit(0L)),
            ])
          },
          (t, _) => {
            @m.when(cond(t), @m.skip()).otherwise(
              tag_pen.apply(t.set(tag.f.times, t[tag.f.times] + @m.lit(1L))),
            )
          },
        ),
      ]
    }),
    @m.module_("tags", [tag.part()]),
  ]
}

///|
let half_a_letter : String = String::make(1, (0xD83D).unsafe_to_char())
