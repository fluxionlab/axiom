// Every way in which a number can be taken out of a cell, go along in others, and be put back; with every way in which
// somebody else can have changed the cell; and next to each of them one that differs in a single thing, and puts nothing
// back or finds nobody who could have changed it. All of them are combined. What the check asks for is told by the
// parts alone: a number is put back where it is taken there, where it is set, and where somebody else writes.

///|
struct Jar {
  shelf : @m.Field[Jar, @m.Id[Shelf], @m.Link]
  water : @m.Field[Jar, Int64, @m.Mutable]
  oil : @m.Field[Jar, Int64, @m.Mutable]
  sand : @m.Field[Jar, Int64, @m.Mutable]
  /// Nobody goes by it.
  salt : @m.Field[Jar, Int64, @m.Mutable]
}

///|
struct Shelf {
  seen : @m.Field[Shelf, Int64, @m.Mutable]
  all : @m.Field[Shelf, Int64, @m.Derived]
  most : @m.Field[Shelf, Int64?, @m.Derived]
}

///|
struct Pour {
  jar : @m.Field[Pour, @m.Id[Jar], @m.Link]
  much : @m.Field[Pour, Int64, @m.Fixed]
}

///|
struct Drop {
  jar : @m.Field[Drop, @m.Id[Jar], @m.Link]
  much : @m.Field[Drop, Int64, @m.Fixed]
}

///|
struct Crumb {
  jar : @m.Field[Crumb, @m.Id[Jar], @m.Link]
}

///|
struct Pours {
  jar : @m.Field[Pours, @m.Id[Jar], @m.Told]
  jars : @m.Protects[Pours, Jar]
  pours : @m.Appends[Pours, Pour]
}

///|
let shelf_pen : @m.Pen[Shelf] = @m.pen(@m.name("Shelf"), c => {
  seen: c.mutable("seen", @m.int),
  all: c.derived("all", @m.int),
  most: c.derived("most", @m.opt(@m.int)),
})

///|
let shelf : @m.Entity[Shelf] = shelf_pen.entity()

///|
let jar_pen : @m.Pen[Jar] = @m.pen(@m.name("Jar"), c => {
  shelf: c.refers("shelf_id", shelf.name),
  water: c.mutable("water", @m.int),
  oil: c.mutable("oil", @m.int),
  sand: c.mutable("sand", @m.int),
  salt: c.mutable("salt", @m.int),
})

///|
let jar : @m.Entity[Jar] = jar_pen.entity()

///|
let pour_pen : @m.Pen[Pour] = @m.pen(@m.name("Pour"), c => {
  jar: c.refers("jar_id", jar.name),
  much: c.col("much", @m.int),
})

///|
let pour : @m.Entity[Pour] = pour_pen.entity()

///|
let drop_pen : @m.Pen[Drop] = @m.pen(@m.name("Drop"), c => {
  jar: c.refers("jar_id", jar.name),
  much: c.col("much", @m.int),
})

///|
let drop : @m.Entity[Drop] = drop_pen.entity()

///|
let crumb_pen : @m.Pen[Crumb] = @m.pen(@m.name("Crumb"), c => {
  jar: c.refers("jar_id", jar.name),
})

///|
let crumb : @m.Entity[Crumb] = crumb_pen.entity()

///|
/// All of one type, each led to by the one before it: one that is new is an error here until it has its place.
fn[A] each_of(first : A, after : (A) -> A?) -> Array[A] {
  let out = [first]
  while after(out[out.length() - 1]) is Some(next) {
    out.push(next)
  }
  out
}

///|
/// How the water is read.
#derive(Eq, Debug)
priv enum Takes {
  Its_own
  By_the_cause
  Summed_up
  The_most
  One_of_two
  /// By a rule that empties the jar meanwhile, as it is then.
  As_it_is_after
  The_decision
  // These are nothing of the water.
  The_sand
  A_number
}

///|
let all_takes : Array[Takes] = each_of(Takes::Its_own, x => {
  match x {
    Its_own => Some(By_the_cause)
    By_the_cause => Some(Summed_up)
    Summed_up => Some(The_most)
    The_most => Some(One_of_two)
    One_of_two => Some(As_it_is_after)
    As_it_is_after => Some(The_decision)
    The_decision => Some(The_sand)
    The_sand => Some(A_number)
    A_number => None
  }
})

///|
/// Through which cells it goes.
#derive(Eq, Debug)
priv enum Goes {
  In_a_new_row
  In_its_row
  In_another_row
  In_a_new_row_and_its_own
}

///|
let all_goes : Array[Goes] = each_of(Goes::In_a_new_row, x => {
  match x {
    In_a_new_row => Some(In_its_row)
    In_its_row => Some(In_another_row)
    In_another_row => Some(In_a_new_row_and_its_own)
    In_a_new_row_and_its_own => None
  }
})

///|
/// How it is put into the water.
#derive(Eq, Debug)
priv enum PutsIt {
  As_it_is
  Less_one
  Or_what_there_is
  Under_a_condition
  Into_all_of_the_shelf
  Of_the_row_it_finds
  // Nothing is lost by these, or it is said that it is meant.
  It_is_said
  Added
  Taken_away
  Set_to_a_number
  Put_elsewhere
}

///|
let all_puts : Array[PutsIt] = each_of(PutsIt::As_it_is, x => {
  match x {
    As_it_is => Some(Less_one)
    Less_one => Some(Or_what_there_is)
    Or_what_there_is => Some(Under_a_condition)
    Under_a_condition => Some(Into_all_of_the_shelf)
    Into_all_of_the_shelf => Some(Of_the_row_it_finds)
    Of_the_row_it_finds => Some(It_is_said)
    It_is_said => Some(Added)
    Added => Some(Taken_away)
    Taken_away => Some(Set_to_a_number)
    Set_to_a_number => Some(Put_elsewhere)
    Put_elsewhere => None
  }
})

///|
/// Who else changes the water.
#derive(Eq, Debug)
priv enum Else {
  Beside_the_one_that_takes
  Beside_the_one_that_puts
  Before_both
  With_a_number
  For_another_cause
  // Nobody does in time.
  Nobody
  In_another_column
  In_a_new_jar
  Later
}

///|
let all_else : Array[Else] = each_of(Else::Beside_the_one_that_takes, x => {
  match x {
    Beside_the_one_that_takes => Some(Beside_the_one_that_puts)
    Beside_the_one_that_puts => Some(Before_both)
    Before_both => Some(With_a_number)
    With_a_number => Some(For_another_cause)
    For_another_cause => Some(Nobody)
    Nobody => Some(In_another_column)
    In_another_column => Some(In_a_new_jar)
    In_a_new_jar => Some(Later)
    Later => None
  }
})

///|
/// Adds one.
fn[V, K : @m.InEvent] one_more(
  of : @m.Field[V, @m.Id[Jar], K],
  column : @m.Field[Jar, Int64, @m.Mutable],
) -> @m.Step[V] {
  @m.at(jar, e => @m.by_id(e[of]), (p, _) => {
    @m.always(jar_pen.apply(p.set(column, p[column] + @m.lit(1L))))
  })
}

///|
/// None where it cannot be written like that.
fn way(takes : Takes, goes : Goes, puts : PutsIt, else_ : Else) -> @m.Module? {
  let f = jar.f
  let here = pour.f.jar
  // What the rule about the jar puts into the cells that are its own to fill.
  let taken = (p : @m.Host[Jar, Pour], e : @m.Event[Jar, Pour]) => {
    match takes {
      Its_own | As_it_is_after => p[f.water]
      By_the_cause => e[here.then(f.water)]
      Summed_up => p[f.shelf.then(shelf.f.all)]
      The_most => p[f.shelf.then(shelf.f.most)].or(@m.lit(0L))
      One_of_two =>
        @m.choose(p[f.sand].less(@m.lit(5L)), p[f.water], @m.lit(0L))
      The_decision => e[pour.f.much]
      The_sand => p[f.sand]
      A_number => @m.lit(7L)
    }
  }
  let in_drop = goes is (In_a_new_row | In_a_new_row_and_its_own)
  if takes is As_it_is_after && !in_drop {
    return None
  }
  let first = [
    @m.at(jar, e => @m.by_id(e[here]), (p, e) => {
      let makes = drop_pen.born(after => {
        [
          drop.f.jar.from(p.id()),
          drop.f.much.from(
            if !in_drop {
              @m.lit(0L)
            } else if takes is As_it_is_after {
              after[f.water]
            } else {
              taken(p, e)
            },
          ),
        ]
      })
      @m.always(
        jar_pen.apply(
          makes,
          more=if goes is In_its_row { [p.set(f.oil, taken(p, e))] } else { [] },
        ),
      )
    }),
  ]
  if goes is In_another_row {
    first.push(
      @m.at(shelf, e => @m.by_id(e[here.then(f.shelf)]), (s, e) => {
        let of = match takes {
          Its_own | By_the_cause | As_it_is_after => e[here.then(f.water)]
          Summed_up => s[shelf.f.all]
          The_most => s[shelf.f.most].or(@m.lit(0L))
          One_of_two =>
            @m.choose(
              e[here.then(f.sand)].less(@m.lit(5L)),
              e[here.then(f.water)],
              @m.lit(0L),
            )
          The_decision => e[pour.f.much]
          The_sand => e[here.then(f.sand)]
          A_number => @m.lit(7L)
        }
        @m.always(shelf_pen.apply(s.set(shelf.f.seen, of)))
      }),
    )
  }
  let puts_it = (p : @m.Host[Jar, Drop], e : @m.Event[Jar, Drop]) => {
    let v = match goes {
      In_a_new_row => e[drop.f.much]
      In_its_row | In_a_new_row_and_its_own => p[f.oil]
      In_another_row => p[f.shelf.then(shelf.f.seen)]
    }
    let all = match puts {
      As_it_is
      | Into_all_of_the_shelf
      | Of_the_row_it_finds
      | Under_a_condition => p.set(f.water, v)
      Less_one => p.set(f.water, v - @m.lit(1L))
      Or_what_there_is =>
        p.set(f.water, @m.choose(p[f.water].less(v), p[f.water], v))
      It_is_said => p.set(f.water, v, over=@m.over_what_came_between())
      Added => p.set(f.water, p[f.water] + v)
      Taken_away => p.set(f.water, p[f.water] - v)
      Set_to_a_number => p.set(f.water, @m.lit(0L))
      Put_elsewhere => p.set(f.salt, v)
    }
    let makes = crumb_pen.born(_ => [crumb.f.jar.from(p.id())])
    let does = jar_pen.apply(
      all,
      more=if else_ is Later { [makes] } else { [] },
    )
    if puts is Under_a_condition {
      @m.when(p[f.sand].less(@m.lit(5L)), does).otherwise(@m.skip(why="no"))
    } else {
      @m.always(does)
    }
  }
  let of_drop = drop.f.jar
  let then = [
    match puts {
      Into_all_of_the_shelf =>
        @m.each(
          jar,
          within=f.shelf,
          of=e => e[of_drop.then(f.shelf)],
          if_none=None,
          where_=(_, _) => @m.lit(true),
          through=@m.any_order(why="each on its own"),
          puts_it,
        )
      Of_the_row_it_finds =>
        @m.at(
          jar,
          e => @m.by_id(e[of_drop], missing=@m.skip(why="gone")),
          puts_it,
        )
      _ => @m.at(jar, e => @m.by_id(e[of_drop]), puts_it)
    },
  ]
  if goes is In_a_new_row_and_its_own {
    then.push(
      @m.at(jar, e => @m.by_id(e[of_drop]), (p, e) => {
        @m.always(jar_pen.apply(p.set(f.oil, e[drop.f.much])))
      }),
    )
  }
  let pours : @m.Interaction[Pours, Unit, @m.System] = @m.interaction(
    "Pours",
    who=@m.system,
    outcome=@m.done(),
    i => {
      jar: i.arg_id("jar", jar.name, @m.anyones()),
      jars: i.protects(jar, p => {
        if takes is The_decision {
          [p.water.as_read(why="what was there")]
        } else {
          []
        }
      }),
      pours: if else_ is For_another_cause {
        i.appends(pour)
      } else {
        i.appends_one(pour)
      },
    },
    decide=(ctx, args, i) => {
      let much = if takes is The_decision &&
        ctx.one(i.jars, args[i.jar]) is Some(row) {
        row[f.water]
      } else {
        0L
      }
      [
        pour_pen.row(i.pours, [pour.f.jar.to(args[i.jar]), pour.f.much.to(much)]),
      ]
    },
  )
  Some(
    @m.module_(
      "w",
      [
        shelf.part(),
        jar.part(),
        pour.part(),
        drop.part(),
        crumb.part(),
        pours.part(),
      ],
      wires=w => {
        w.compute(shelf.f.all, @m.sum(jar, by=f.shelf, value=x => x[f.water]))
        w.compute(
          shelf.f.most,
          @m.latest(
            jar,
            by=f.shelf,
            value=x => x[f.water],
            order=x => x[f.sand],
            where_=_ => @m.lit(true),
          ),
        )
        if else_ is Before_both {
          w.when_asked(pours, (i, _) => [one_more(i.jar, f.water)])
        }
        match else_ {
          Beside_the_one_that_takes => first.push(one_more(here, f.water))
          Beside_the_one_that_puts => then.push(one_more(of_drop, f.water))
          In_another_column => then.push(one_more(of_drop, f.salt))
          In_a_new_jar =>
            first.push(
              @m.at(jar, e => @m.by_id(e[here]), (p, _) => {
                @m.always(
                  jar_pen.births(_ => {
                    [
                      f.shelf.from(p[f.shelf]),
                      f.water.from(@m.lit(1L)),
                      f.oil.from(@m.lit(1L)),
                      f.sand.from(@m.lit(1L)),
                      f.salt.from(@m.lit(1L)),
                    ]
                  }),
                )
              }),
            )
          With_a_number =>
            first.push(
              @m.at(jar, e => @m.by_id(e[here]), (p, _) => {
                @m.always(jar_pen.apply(p.set(f.water, @m.lit(0L))))
              }),
            )
          Later => w.on(crumb.born(), [one_more(crumb.f.jar, f.water)])
          Before_both | For_another_cause | Nobody => ()
        }
        w.on(pour.born(), first)
        w.on(drop.born(), then)
      },
    ),
  )
}

///|
test "wherever a number is put back it has to be said, and nowhere else" {
  let wrong = []
  let mut asked = 0
  let mut tried = 0
  for takes in all_takes {
    for goes in all_goes {
      for puts in all_puts {
        for else_ in all_else {
          guard way(takes, goes, puts, else_) is Some(module_) else { continue }
          tried += 1
          let back = !(takes is (The_sand | A_number)) &&
            !(puts
            is (It_is_said
            | Added
            | Taken_away
            | Set_to_a_number
            | Put_elsewhere)) &&
            !(else_ is (Nobody | In_another_column | In_a_new_jar | Later))
          let expected = if back {
            asked += 1
            ["w: Drop born#1, which sets Jar.water"]
          } else {
            []
          }
          let got = []
          for one in @app.check_all([module_]) {
            match one.check {
              "C75.puts_back_what_it_read" => got.push(one.at)
              // Who is first is not said of any of them.
              "C73.who_is_first" => ()
              _ => got.push("\{one}")
            }
          }
          if got != expected {
            wrong.push(
              "\{@debug.to_string((takes, goes, puts, else_))}: \{got.join("; ")}",
            )
          }
        }
      }
    }
  }
  assert_true(
    wrong is [],
    msg="\{wrong.length()} of \{tried}\n\{wrong[:wrong.length().min(12)].to_owned().join("\n")}",
  )
  // Seven ways to take it, one of which goes with two of the four ways it goes; six to put it; five others.
  assert_eq((tried, asked), (34 * 11 * 9, 26 * 6 * 5))
}

///|
/// What the check says of numbers that are put back.
fn said_of(module_ : @m.Module) -> Array[String] {
  let out = []
  for one in @app.check_all([module_]) {
    match one.check {
      "C75.puts_back_what_it_read" => out.push("\{one.at}: \{one.what}")
      "C73.who_is_first" => ()
      _ => out.push("\{one}")
    }
  }
  out
}

///|
test "it is told which way it came, who may have changed it and how it is to be written" {
  let one = (takes, goes, puts, else_) => {
    way(takes, goes, puts, else_).map_or([], said_of)
  }
  assert_eq(one(Its_own, In_a_new_row, As_it_is, Beside_the_one_that_takes), [
    "w: Drop born#1, which sets Jar.water: when Pours is asked, Jar.water is set to what was read of Jar.water earlier in the same dispatch: w: Pour born#1 has put it into Drop.much. What w: Pour born#2 may have made of it in the meantime would be lost, whoever is said to be first. \{to_write("Jar.water")}",
  ])
  assert_eq(one(The_most, In_another_row, As_it_is, For_another_cause), [
    "w: Drop born#1, which sets Jar.water: when Pours is asked, Jar.water is set to what was read of Jar.water, as a part of Shelf.most, earlier in the same dispatch: w: Pour born#2 has put it into Shelf.seen. What the rule itself, done for another cause, may have made of it in the meantime would be lost, whoever is said to be first. \{to_write("Jar.water")}",
  ])
  assert_eq(
    one(The_decision, In_a_new_row_and_its_own, Less_one, Before_both),
    [
      "w: Drop born#1, which sets Jar.water: when Pours is asked, Jar.water is set to what was read of Jar.water earlier in the same dispatch: the decision of Pours has put it into Pour.much, and from there w: Pour born#1 has put it into Drop.much, and from there w: Drop born#2 has put it into Jar.oil. What Pours#1 may have made of it in the meantime would be lost, whoever is said to be first. \{to_write("Jar.water")}",
    ],
  )
}

///|
fn to_write(column : String) -> String {
  "Write what is to be added or taken away, as x[\{column}] + .. or x[\{column}] - ..; or if it is meant to be lost, say so where it is set: set(.., over=over_what_came_between(why=..))"
}

///|
priv enum Lit_ {
  Off
  On
}

///|
impl @m.Choice for Lit_ with fn text(self) {
  match self {
    Off => "off"
    On => "on"
  }
}

///|
impl @m.State for Lit_ with fn next(self) {
  match self {
    Off => [On]
    On => [Off]
  }
}

///|
struct Lamp {
  oil : @m.Field[Lamp, Int64, @m.Mutable]
  st : @m.Field[Lamp, Lit_, @m.Staged]
}

///|
let lamp_pen : @m.Pen[Lamp] = @m.pen(@m.name("Lamp"), c => {
  oil: c.mutable("oil", @m.int),
  st: c.state("st", all=[Off, On], born=[Off]),
})

///|
struct Lights {
  lamp : @m.Field[Lights, @m.Id[Lamp], @m.Told]
}

///|
/// What stood there when it was caused is put back; and what has caused it may have changed that.
test "what was there before is put back over what has caused it" {
  let lamp = lamp_pen.entity()
  let lights : @m.Interaction[Lights, Unit, @m.System] = @m.interaction(
    "Lights",
    who=@m.system,
    outcome=@m.done(),
    i => { lamp: i.arg_id("lamp", lamp.name, @m.anyones()), },
  )
  let made = (takes : Bool, puts : Bool) => {
    @m.module_("l", [lamp.part(), lights.part()], wires=w => {
      w.when_asked(lights, (i, _) => {
        [
          @m.at(lamp, e => @m.by_id(e[i.lamp]), (x, _) => {
            let on = x.moves(lamp.f.st, from=[Off], to=On, or_refuse=no)
            let less = x.set(lamp.f.oil, x[lamp.f.oil] - @m.lit(1L))
            @m.always(lamp_pen.apply(on, more=if takes { [less] } else { [] }))
          }),
        ]
      })
      w.on(lamp.f.st.enters(On), [
        @m.at(lamp, _ => @m.own_row(), (x, e) => {
          let as_it_was = if puts { e.was(lamp.f.oil) } else { e[lamp.f.oil] }
          @m.always(lamp_pen.apply(x.set(lamp.f.oil, as_it_was)))
        }),
      ])
    })
  }
  assert_eq(said_of(made(true, true)), [
    "l: Lamp.st enters on#1, which sets Lamp.oil: when Lights is asked, Lamp.oil is set to what was read of Lamp.oil earlier in the same dispatch: it is what stood there before this was caused. What Lights#1 may have made of it in the meantime would be lost, whoever is said to be first. \{to_write("Lamp.oil")}",
  ])
  assert_eq(said_of(made(false, true)), [])
  assert_eq(said_of(made(true, false)), [])
}

///|
let no : @m.Refusal = @m.refusal("no")
