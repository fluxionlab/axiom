// What a cell declares: the kind it is about, and nothing beside it that would go by the same columns.

///|
let box_name : @m.Name[Box] = @m.name("Box")

///|
let shelf_name : @m.Name[Shelf] = @m.name("Shelf")

///|
let counting : Array[Phase] = [Open, Held]

///|
let counts_as : String = "Ann"

///|
/// What comes in where it is to be kept out has a number this great.
let too_great : Int64 = 50L

///|
fn Cell::comes_with(self : Cell) -> Int64 {
  if self.bad && self.kind != Key {
    too_great
  } else if self.way is EachTwice {
    // There is added to it four times, and it is to stay small.
    5L
  } else {
    7L
  }
}

///|
fn Cell::columns(self : Cell, c : @m.Columns[Box]) -> Box {
  let its_keeper = c.refers("keeper_id", keeper.name)
  let its_shelf = c.refers_opt("shelf_id", shelf_name)
  // Two that go may meet in what goes along with both. Where nothing does, that is said.
  let along : @m.OnRemove = if self.way is (Removed | NewForRemoved) {
    Refuse
  } else {
    RemoveToo
  }
  let time = (name : String, wanted : Bool) => {
    if wanted {
      Some(c.mutable(name, @m.time))
    } else {
      None
    }
  }
  {
    yard: c.refers("yard_id", yard.name),
    shelf: its_shelf,
    tray: c.refers("tray_id", tray.name),
    keeper: its_keeper,
    under: c.refers_opt("under_id", box_name, on_remove=along),
    beside: c.refers_opt("beside_id", box_name, on_remove=along),
    tag: c.col("tag", @m.int),
    role: c.col("role", @m.int),
    k: c.mutable("k", @m.int),
    n: c.mutable("n", @m.int),
    state: c.state("state", all=[Open, Held, Shut], born=[Open, Shut]),
    word: if self.tells is Word {
      Some(
        c.held_by(
          c.mutable("word", @m.personal(@m.text(least=1, most=20))),
          its_keeper,
        ),
      )
    } else {
      None
    },
    due: time("due", self.kind is Timer),
    begins: time("begins", self.kind is Apart),
    ends: time("ends", self.kind is Apart),
    seen: if self.kind is Lookup {
      Some(c.derived("seen", @m.int))
    } else {
      None
    },
    nr: if self.kind is Sequence {
      Some(c.sequence("nr", within=[its_shelf.col()]))
    } else {
      None
    },
    sides: if self.kind is OneOf {
      let one = c.points_to_one()
      Some(
        (
          one,
          one.refers("on_yard", yard.name),
          one.refers("on_tray", tray.name),
        ),
      )
    } else {
      None
    },
  }
}

///|
/// The columns alone, for what a row is asked before all of its limits are said.
fn Cell::bare(self : Cell) -> @m.Entity[Box] {
  @m.pen(box_name, c => self.columns(c)).entity()
}

///|
fn Cell::itself(self : Cell) -> @m.Who[Box] {
  let bare = self.bare()
  @m.callers("box", of=bare, live=me => {
    [(me[bare.f.state].among(counting), kept_out)]
  })
}

///|
fn word_of(f : Box) -> @m.Field[Box, @m.Personal[String], @m.Mutable] {
  guard f.word is Some(word) else { abort("no word is declared") }
  word
}

///|
/// Whether a box counts, where the columns of the row alone may be read.
fn[V] Cell::counts(
  self : Cell,
  f : Box,
  x : @m.Raw[Box, V],
) -> @m.Expr[Box, V, Bool] {
  match self.tells {
    State => x[f.state].among(counting)
    Itself => self.itself().is_live(x.id())
    Above => {
      let bare = self.bare()
      x.holds(
        @m.condition("on_a_level", of=bare, x => {
          x[bare.f.tray.then(tray.f.level)].at_least(@m.lit(1L))
        }),
      )
    }
    Who => keepers.is_live(x[f.keeper])
    Word => x[word_of(f)].or_erased(@m.lit("-")).equals(@m.lit(counts_as))
  }
}

///|
/// The same, where the rows above may be read as well.
fn[V] Cell::still(
  self : Cell,
  f : Box,
  x : @m.Host[Box, V],
) -> @m.Expr[Box, V, Bool] {
  match self.tells {
    State => x[f.state].among(counting)
    Itself => self.itself().is_live(x.id())
    Above => x[f.tray.then(tray.f.level)].at_least(@m.lit(1L))
    Who => keepers.is_live(x[f.keeper])
    Word => x[word_of(f)].or_erased(@m.lit("-")).equals(@m.lit(counts_as))
  }
}

///|
/// Of one that counts the number has to be small. Of a word it is the other way round: only whoever has it may have a
/// great number, so that it is what is gone that breaks it.
fn Cell::limit(
  self : Cell,
  f : Box,
  x : @m.Host[Box, @m.Plain],
  number : @m.Expr[Box, @m.Plain, Int64],
) -> @m.Expr[Box, @m.Plain, Bool] {
  let small = number.at_most(@m.lit(9L))
  if self.tells is Word {
    small | self.still(f, x)
  } else {
    small | self.still(f, x).negate()
  }
}

///|
fn Cell::boxes(self : Cell) -> @m.Pen[Box] {
  @m.pen(
    box_name,
    c => self.columns(c),
    keys=c => {
      if self.kind is Finds {
        let out = [@m.key([c.shelf.col(), c.k.col()], or_refuse=kept_out)]
        if self.way is (EachMakes | EachAsks | EachTwice | EachAnew) {
          out.push(@m.key([c.tag.col()], or_refuse=kept_out))
        }
        out
      } else if self.way is (EachMakes | EachAsks | EachTwice | EachAnew) {
        let out = [@m.key([c.tag.col()], or_refuse=kept_out)]
        if self.kind is Key {
          out.push(
            @m.key(
              [c.shelf.col(), c.k.col()],
              while_=c.state.in_(counting),
              or_refuse=kept_out,
            ),
          )
        }
        out
      } else if self.kind is Key {
        [
          @m.key(
            [c.shelf.col(), c.k.col()],
            while_=c.state.in_(counting),
            or_refuse=kept_out,
          ),
        ]
      } else {
        []
      }
    },
    gates=c => {
      if self.kind is Gate {
        counting.map(s => {
          @m.gate(
            c.state,
            s,
            x => {
              if !(self.tells is State) {
                self.limit(c, x, x[c.n])
              } else {
                x[c.n].at_most(@m.lit(9L))
              }
            },
            or_refuse=kept_out,
          )
        })
      } else {
        []
      }
    },
    checks=c => {
      match (self.kind, c.seen) {
        (Check, _) =>
          [@m.check(x => self.limit(c, x, x[c.n]), or_refuse=kept_out)]
        (Lookup, Some(seen)) =>
          [@m.check(x => self.limit(c, x, x[seen]), or_refuse=kept_out)]
        _ => []
      }
    },
    apart=c => {
      if (c.begins, c.ends) is (Some(from), Some(until)) {
        [
          @m.no_overlap(
            [c.shelf.col()],
            from~,
            until~,
            while_=c.state.in_(counting),
            or_refuse=kept_out,
          ),
        ]
      } else {
        []
      }
    },
  )
}

///|
fn Cell::shelves(self : Cell) -> @m.Pen[Shelf] {
  @m.pen(shelf_name, c => {
    yard: c.refers("yard_id", yard.name),
    nr: c.col("nr", @m.int),
    tray: c.refers("tray_id", tray.name),
    spare: c.refers("spare_id", tray.name),
    keeper: c.refers("keeper_id", keeper.name),
    many: if self.kind is (Count | Sum) {
      Some(c.derived("many", @m.int))
    } else {
      None
    },
    one: if self.kind is (Latest | Earliest) {
      Some(c.derived("one", @m.opt(@m.int)))
    } else {
      None
    },
  })
}

///|
fn Cell::keepers(self : Cell) -> @m.Entity[Keeper] {
  self.keeper_pen().entity()
}

///|
fn Cell::keeper_pen(self : Cell) -> @m.Pen[Keeper] {
  if self.tells is Word {
    known_keeper_pen
  } else {
    keeper_pen
  }
}

///|
let mark_pen : @m.Pen[Mark] = @m.pen(@m.name("Mark"), c => {
  shelf: c.refers("shelf_id", shelf_name),
  k: c.col("k", @m.int),
})

///|
let mark : @m.Entity[Mark] = mark_pen.entity()

///|
let pair_pen : @m.Pen[Pair] = @m.pen(
  @m.name("Pair"),
  c => {
    shelf: c.refers("shelf_id", shelf_name),
    a: c.col("a", @m.int),
    b: c.col("b", @m.int),
    alike_: c.derived("alike", @m.int),
    turned: c.derived("turned", @m.int),
  },
  keys=c => [@m.key([c.shelf.col(), c.a.col(), c.b.col()], or_refuse=kept_out)],
)

///|
let pair : @m.Entity[Pair] = pair_pen.entity()

///|
fn Cell::places(self : Cell) -> @m.Entity[Place] {
  let box = self.boxes().entity()
  @m.projection(
    @m.name("Place"),
    of=box,
    many="boxes",
    (g, boxes) => {
      shelf: g.maybe_by_ref("shelf_id", box.f.shelf),
      k: g.by("k", box.f.k),
      boxes,
      worth: g.derived("worth", @m.int),
      marks: g.derived("marks", @m.int),
      as_much: g.derived("as_much", @m.int),
    },
    where_=x => self.counts(box.f, x),
  )
}

///|
fn labels() -> @m.Pen[Label] {
  @m.pen(@m.name("Label"), c => {
    box: c.refers("box_id", box_name, on_remove=RemoveToo),
    of: c.col("of", @m.int),
  })
}

///|
/// What is given to a new box beside the columns every box has.
fn[H, V] Cell::more_of_a_new(
  self : Cell,
  f : Box,
  slot : Int64,
  on_yard : @m.Expr[H, V, @m.Id[Yard]],
  // The first of those it is born beside, where there may be many on the shelf.
  first? : (@m.Field[Box, @m.Time, @m.Mutable]) -> @m.Expr[H, V, @m.Time],
) -> Array[@m.Cell[H, V, Box]] {
  let out = []
  if f.word is Some(word) {
    out.push(word.from(@m.lit(counts_as).as_personal()))
  }
  if f.due is Some(due) {
    out.push(due.to(@m.at_ms(due_at)))
  }
  if (f.begins, f.ends) is (Some(from), Some(until)) {
    let slot = if self.bad { 1L } else { slot }
    if first is Some(first) {
      out.push(from.from(first(from).plus(@m.lit(@m.seconds(slot - 1L)))))
      out.push(until.from(first(from).plus(@m.lit(@m.seconds(slot)))))
    } else {
      out.push(from.to(@m.at_ms(began_at + slot * 1000L)))
      out.push(until.to(@m.at_ms(began_at + slot * 1000L + 1000L)))
    }
  }
  if f.sides is Some((one, a, _)) {
    out.append(one.from(a, on_yard))
  }
  out
}

///|
let began_at : Int64 = 1_750_000_000_000L

///|
let due_at : Int64 = began_at + 3_600_000L

///|
/// Before any box is due.
let bell_at : Int64 = began_at + 1000L

///|
struct Acts {
  yard : @m.Field[Acts, @m.Id[Yard], @m.Told]
  /// The first shelf, where a rule is about that one alone.
  first : @m.Field[Acts, @m.Id[Shelf], @m.Found]?
  boxes : @m.Field[Acts, Array[@m.Id[Box]], @m.Told]
  trays : @m.Field[Acts, Array[@m.Id[Tray]], @m.Told]
  keepers : @m.Field[Acts, Array[@m.Id[Keeper]], @m.Told]
  set : @m.ProtectsSet[Acts, Box, Yard]?
  each : @m.Protects[Acts, Box]?
  notes : @m.Appends[Acts, Note]?
  new_shelves : @m.Appends[Acts, Shelf]?
  new_boxes : @m.Appends[Acts, Box]?
}

///|
/// What is asked for. `quiet`: the decision reads nothing, for what is done before and after.
fn Cell::acts(self : Cell) -> @m.Interaction[Acts, Unit, @m.System] {
  let pen = self.boxes()
  let box = pen.entity()
  let shelves = self.shelves()
  let shelf = shelves.entity()
  let births = self.way is BornWith
  let alone = "all of it is one example"
  @m.interaction(
    "Acts",
    who=@m.system,
    outcome=@m.done(),
    i => {
      yard: i.arg_id("yard_id", yard.name, @m.anyones()),
      first: if self.kind is Finds || (self.kind is Stands && !births) {
        Some(
          i.arg_row("first", shelf_name, missing=not_found, on_its_own=alone),
        )
      } else {
        None
      },
      boxes: i.arg_ids("box_ids", box.name, @m.anyones().on_its_own(why=alone)),
      trays: i.arg_ids(
        "tray_ids",
        tray.name,
        @m.anyones().on_its_own(why=alone),
      ),
      keepers: i.arg_ids(
        "keeper_ids",
        keeper.name,
        @m.anyones().on_its_own(why=alone),
      ),
      set: if self.kind is All {
        Some(
          i.protects_set(
            box,
            within=b => b.yard,
            where_=(x, _) => self.counts(box.f, x),
            b => [b.tag.col()],
          ),
        )
      } else {
        None
      },
      each: if self.kind is One {
        Some(i.protects(box, b => [b.tag.col(), b.n.col()]))
      } else {
        None
      },
      notes: if self.kind is (All | One) {
        Some(i.appends(note))
      } else {
        None
      },
      new_shelves: if births {
        Some(i.appends(shelf))
      } else {
        None
      },
      new_boxes: if births {
        Some(i.appends(box))
      } else {
        None
      },
    },
    decide=(ctx, args, i) => {
      let out = []
      let says = (of : Int64, says : Int64) => {
        guard i.notes is Some(notes) else { return }
        out.push(
          note_pen.row(notes, [
            note.f.yard.to(args[i.yard]),
            note.f.of.to(of),
            note.f.says.to(says),
          ]),
        )
      }
      if i.set is Some(set) {
        for b in ctx.all(set, args[i.yard]) {
          says(b[box.f.tag], 1L)
        }
      }
      if i.each is Some(each) {
        for b in ctx.many(each, args[i.boxes]) {
          guard b is Some(b) else { continue }
          says(b[box.f.tag], as_seen + b[box.f.n])
        }
      }
      if (i.new_shelves, i.new_boxes) is (Some(on), Some(new)) {
        let trays = args[i.trays]
        let whose = args[i.keepers]
        // With more trays than keepers there are so many boxes on each shelf.
        let deep = if whose.is_empty() {
          0
        } else {
          trays.length() / whose.length()
        }
        for at in 0..<whose.length() {
          let nr = 100L + at.to_int64()
          let s = shelves.numbered(ctx, on, [
            shelf.f.yard.to(args[i.yard]),
            shelf.f.nr.to(nr),
            shelf.f.tray.to(trays[at * deep]),
            shelf.f.spare.to(trays[at * deep]),
            shelf.f.keeper.to(whose[at]),
          ])
          out.push(s.row())
          for copy in 0..<deep {
            let once_more = copy.to_int64()
            let begins = began_at + (once_more * next_slots + 1L) * 1000L
            let cells = [
              box.f.yard.to(args[i.yard]),
              box.f.shelf.to(Some(s.id())),
              box.f.tray.to(trays[at * deep + copy]),
              box.f.keeper.to(whose[at]),
              box.f.under.to(None),
              box.f.beside.to(None),
              box.f.tag.to(once_more * next_boxes + nr * 10L + 1L),
              box.f.role.to(1L),
              box.f.k.to(once_more * next_k + 1L),
              box.f.n.to(once_more * self.next_n() + 5L),
              box.f.state.born(Open),
            ]
            if box.f.word is Some(word) {
              cells.push(word.to(@m.Personal::of(counts_as)))
            }
            if box.f.due is Some(due) {
              cells.push(due.to(@m.at_ms(due_at)))
            }
            if (box.f.begins, box.f.ends) is (Some(from), Some(until)) {
              cells.push(from.to(@m.at_ms(begins)))
              cells.push(until.to(@m.at_ms(begins + 1000L)))
            }
            if box.f.sides is Some((one, a, _)) {
              cells.append(one.to(a, args[i.yard]))
            }
            out.push(pen.row(new, cells))
          }
        }
      }
      out
    },
  )
}

///|
struct OfYard {
  yard : @m.Field[OfYard, @m.Id[Yard], @m.Told]
}

///|
fn of_yard(name : String) -> @m.Interaction[OfYard, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    yard: i.arg_id("yard_id", yard.name, @m.anyones()),
  })
}

///|
let leaves : @m.Interaction[OfYard, Unit, @m.System] = of_yard("Leaves")

///|
let closes : @m.Interaction[OfYard, Unit, @m.System] = of_yard("Closes")

///|
/// Its place among several rules that are to be done one after the other, as the owner of the boxes says it.
fn[H, V] placed(
  place : Int32?,
  pen : @m.Pen[Box],
  cases : @m.Cases[H, V],
) -> @m.Cases[H, V] {
  match place {
    Some(place) => pen.in_turn(place~, cases)
    None => cases
  }
}

///|
/// The same as the owner of the trays says it.
fn[H, V] placed_by_tray(
  place : Int32?,
  cases : @m.Cases[H, V],
) -> @m.Cases[H, V] {
  match place {
    Some(place) => tray_pen.in_turn(place~, cases)
    None => cases
  }
}

///|
/// And as the owner of the keepers does.
fn[H, V] placed_by_keeper(
  place : Int32?,
  pen : @m.Pen[Keeper],
  cases : @m.Cases[H, V],
) -> @m.Cases[H, V] {
  match place {
    Some(place) => pen.in_turn(place~, cases)
    None => cases
  }
}

///|
/// What the notes say, by who has written them.
let swept : Int64 = 2L

///|
let entered : Int64 = 3L

///|
let was_born : Int64 = 4L

///|
let rang : Int64 = 5L

///|
let was_closed : Int64 = 6L

///|
/// And the number of the box beside it.
let as_seen : Int64 = 100L

///|
/// The tag of the box the last rule makes.
let made_at_last : Int64 = 9999L

///|
let was_found : Int64 = 7L

///|
let had_its_turn : Int64 = 9L

///|
fn[V] notes_it(f : Box, x : @m.Host[Box, V], says : Int64) -> @m.Effect[Box, V] {
  note_pen.born(_ => {
    [
      note.f.yard.from(x[f.yard]),
      note.f.of.from(x[f.tag]),
      note.f.says.from(@m.lit(says)),
    ]
  })
}

///|
/// The note alone.
fn[V] notes(f : Box, x : @m.Host[Box, V], says : Int64) -> @m.Then[Box, V] {
  note_pen.births(_ => {
    [
      note.f.yard.from(x[f.yard]),
      note.f.of.from(x[f.tag]),
      note.f.says.from(@m.lit(says)),
    ]
  })
}

///|
/// All boxes of the yard for which this holds, those aside that are born beside them.
fn[V] through_boxes(
  box : @m.Entity[Box],
  of_yard : (@m.Event[Box, V]) -> @m.Expr[Box, V, @m.Id[Yard]],
  where_ : (@m.Raw[Box, V]) -> @m.Expr[Box, V, Bool],
  does : (@m.Host[Box, V]) -> @m.Then[Box, V],
  through? : @m.Through[Box],
  turn~ : (@m.Cases[Box, V]) -> @m.Cases[Box, V] = cases => cases,
) -> @m.Step[V] {
  @m.each(
    box,
    within=box.f.yard,
    of=of_yard,
    missing=not_found,
    where_=(x, _) => where_(x),
    rows=OnlyOld,
    through?,
    (x, _) => turn(@m.always(does(x))),
  )
}

///|
/// One more box for each shelf, on it or on none.
fn[V] Cell::births(
  self : Cell,
  pen : @m.Pen[Box],
  shelf : @m.Entity[Shelf],
  of_yard : (@m.Event[Shelf, V]) -> @m.Expr[Shelf, V, @m.Id[Yard]],
  number : Int64,
  on_it : Bool,
  k : Int64,
  place? : Int32,
) -> @m.Step[V] {
  let f = pen.entity().f
  @m.each(
    shelf,
    within=shelf.f.yard,
    of=of_yard,
    missing=not_found,
    where_=(_, _) => @m.lit(true),
    // Only numbers go by which of them is the first.
    through?=if self.kind is Sequence {
      Some(pen.rows_in_turn(by=[shelf.f.nr.rising()]))
    } else {
      None
    },
    (s, _) => {
      placed(
        place,
        pen,
        @m.always(
          pen.births(h => {
            [
              f.yard.from(h[shelf.f.yard]),
              f.shelf.from(if on_it { @m.some(s.id()) } else { @m.none() }),
              f.tray.from(h[shelf.f.spare]),
              f.keeper.from(h[shelf.f.keeper]),
              f.under.to(None),
              f.beside.to(None),
              f.tag.from(h[shelf.f.nr].times(@m.lit(10L)) + @m.lit(number)),
              f.role.to(number),
              f.k.to(k),
              f.n.to(self.comes_with()),
              f.state.born(Open),
              ..self.more_of_a_new(f, number, h[shelf.f.yard]),
            ]
          }),
        ),
      )
    },
  )
}

///|
/// The number a new box has on its shelf, or that of another where that is what is wrong with it.
fn Cell::new_k(self : Cell) -> Int64 {
  if self.bad && self.kind is Key {
    // It is the second box that makes it anew, and not the first.
    if self.way is EachAnew {
      1L
    } else {
      2L
    }
  } else {
    5L
  }
}

///|
/// What comes about in the yard where nobody has asked for it. `of_box` and `of_shelf` lead to the yard.
fn[V] Cell::brought(
  self : Cell,
  pen : @m.Pen[Box],
  shelf : @m.Entity[Shelf],
  of_box : (@m.Event[Box, V]) -> @m.Expr[Box, V, @m.Id[Yard]],
  of_shelf : (@m.Event[Shelf, V]) -> @m.Expr[Shelf, V, @m.Id[Yard]],
) -> Array[@m.Step[V]] {
  let box = pen.entity()
  let f = box.f
  let role = (x : @m.Raw[Box, V], n : Int64) => x[f.role].equals(@m.lit(n))
  let goes = (from : Phase, to : Phase) => {
    (x : @m.Host[Box, V]) => {
      pen.apply(x.moves(f.state, from=[from], to~, or_refuse=not_from_there))
    }
  }
  [
    // Both write the state, and so it is said which of them is first.
    through_boxes(box, of_box, x => role(x, 3L), goes(Shut, Open), turn=c => {
      pen.in_turn(place=0, c)
    }),
    through_boxes(box, of_box, x => role(x, 1L), goes(Open, Shut), turn=c => {
      pen.in_turn(place=1, c)
    }),
    self.births(pen, shelf, of_shelf, 5L, true, self.new_k()),
  ]
}

///|
/// Which of the boxes that go is first. Where each has a label that goes along, their owner says the same.
fn Cell::goes_by(
  self : Cell,
  pen : @m.Pen[Box],
  by : Array[@m.RowOrder[Box]],
) -> @m.Through[Box] {
  let by_box = pen.rows_in_turn(by~)
  if self.kind is OnRemove {
    labels().also_in_turn(by_box)
  } else {
    by_box
  }
}

///|
/// The rules of the move.
fn Cell::steps(
  self : Cell,
  pen : @m.Pen[Box],
  shelf : @m.Entity[Shelf],
  i : Acts,
) -> Array[@m.Step[Acts]] {
  let box = pen.entity()
  let f = box.f
  // The last rule is about what these have done, and so all of them have a place before it.
  let before : Int32? = if self.kind is (Sweep | Finds | Stands) {
    Some(0)
  } else {
    None
  }
  let by_place = (place : Int32?) => {
    (c : @m.Cases[Box, Acts]) => placed(place, pen, c)
  }
  let through = (
    where_ : (@m.Raw[Box, Acts]) -> @m.Expr[Box, Acts, Bool],
    does : (@m.Host[Box, Acts]) -> @m.Then[Box, Acts],
  ) => through_boxes(box, e => e[i.yard], where_, does, turn=by_place(before))
  let through_at = (
    place : Int32,
    where_ : (@m.Raw[Box, Acts]) -> @m.Expr[Box, Acts, Bool],
    does : (@m.Host[Box, Acts]) -> @m.Then[Box, Acts],
  ) => {
    through_boxes(box, e => e[i.yard], where_, does, turn=by_place(Some(place)))
  }
  let role = (x : @m.Raw[Box, Acts], n : Int64) => x[f.role].equals(@m.lit(n))
  let is_open = (x : @m.Raw[Box, Acts]) => x[f.state].among([Open])
  let goes = (x : @m.Host[Box, Acts], from : Phase, to : Phase) => {
    x.moves(f.state, from=[from], to~, or_refuse=not_from_there)
  }
  let goes_first = (which : (@m.Raw[Box, Acts]) -> @m.Expr[Box, Acts, Bool]) => {
    through_boxes(
      box,
      e => e[i.yard],
      which,
      x => pen.apply(x.remove()),
      // What goes may take another of them along, and then it has to be said which of them goes first.
      through=self.goes_by(
        pen,
        // Which of them is first makes no difference here, and it is still said: their ids tell.
        if self.kind is OnRemove && self.way is (Removed | NewForRemoved) {
          []
        } else {
          [f.tag.rising()]
        },
      ),
      turn=by_place(before),
    )
  }
  let births = (number : Int64, on_it : Bool, k : Int64) => {
    self.births(pen, shelf, e => e[i.yard], number, on_it, k, place?=before)
  }
  let levels = (
    place : Int32?,
    to : (@m.Host[Tray, Acts]) -> @m.Expr[Tray, Acts, Int64],
  ) => {
    @m.each(
      tray,
      within=tray.f.yard,
      of=e => e[i.yard],
      missing=not_found,
      where_=(_, _) => @m.lit(true),
      (t, _) => {
        placed_by_tray(
          place,
          @m.always(tray_pen.apply(t.set(tray.f.level, to(t)))),
        )
      },
    )
  }
  let faults = (to : Int64) => {
    @m.each(
      self.keepers(),
      within=keeper.f.yard,
      of=e => e[i.yard],
      missing=not_found,
      where_=(_, _) => @m.lit(true),
      (p, _) => {
        placed_by_keeper(
          before,
          self.keeper_pen(),
          @m.always(self.keeper_pen().apply(p.set(keeper.f.faults, @m.lit(to)))),
        )
      },
    )
  }
  let says = (
    which : (@m.Raw[Box, Acts]) -> @m.Expr[Box, Acts, Bool],
    to : String,
  ) => {
    through(which, x => pen.apply(x.set(word_of(f), @m.lit(to).as_personal())))
  }
  let numbered = (x : @m.Host[Box, Acts]) => {
    x.set(f.n, @m.lit(self.comes_with()))
  }
  let first_two = (x : @m.Raw[Box, Acts]) => role(x, 1L) | role(x, 2L)
  let up = if self.bad && self.kind is Lookup { too_great } else { 1L }
  match (self.tells, self.way) {
    (Above, Stays) => [levels(before, _ => @m.lit(2L))]
    (Above, Starts) => [levels(before, _ => @m.lit(up))]
    (Above, _) => [levels(before, _ => @m.lit(0L))]
    (Who, Stays) => [faults(1L)]
    (Who, Starts) => [faults(0L)]
    (Who, _) => [faults(5L)]
    (Word, Starts) => [says(first_two, counts_as)]
    (Word, Stops) => [says(first_two, "Bea")]
    (_, Stays) => [through(is_open, x => pen.apply(goes(x, Open, Held)))]
    (_, Starts) =>
      [through(x => role(x, 3L), x => pen.apply(goes(x, Shut, Open)))]
    (_, Stops) => {
      let end = if self.kind is (Earliest | Finds) { 1L } else { 2L }
      [through(x => role(x, end), x => pen.apply(goes(x, Open, Shut)))]
    }
    (_, NoKey) =>
      [
        through(is_open, x => pen.apply(goes(x, Open, Held))),
        births(7L, false, 1L),
      ]
    (_, SameKey) =>
      [
        through(if self.bad { x => role(x, 1L) } else { first_two }, x => {
          pen.apply(x.set(f.k, x[f.k] + @m.lit(1L)))
        }),
      ]
    (_, NewForOld) =>
      [
        through(is_open, x => pen.apply(goes(x, Open, Shut))),
        births(5L, true, 1L),
      ]
    (_, NewForRemoved) =>
      if self.kind is OnRemove {
        [goes_first(is_open), births(5L, true, 1L)]
      } else {
        [through(is_open, x => pen.apply(x.remove())), births(5L, true, 1L)]
      }
    (_, Removed) =>
      if self.kind is OnRemove {
        [goes_first(is_open)]
      } else {
        [through(is_open, x => pen.apply(x.remove()))]
      }
    (_, BornWith) => []
    (_, BothStay) =>
      [
        through(first_two, x => {
          pen.apply(numbered(x), more=[goes(x, Open, Held)])
        }),
      ]
    (_, BothStart) =>
      [
        through(x => role(x, 3L), x => {
          pen.apply(numbered(x), more=[goes(x, Shut, Open)])
        }),
      ]
    (_, OneThenOther) =>
      [
        through_at(0, x => role(x, 3L), x => pen.apply(numbered(x))),
        through_at(1, x => role(x, 3L), x => pen.apply(goes(x, Shut, Open))),
      ]
    (_, SecondArm) => {
      let one = (place : Int32) => {
        @m.each(
          box,
          within=f.yard,
          of=e => e[i.yard],
          missing=not_found,
          where_=(x, _) => role(x, 3L),
          (x, _) => {
            placed(
              Some(place),
              pen,
              @m.when(
                x[f.n].equals(@m.lit(self.comes_with())),
                pen.apply(goes(x, Shut, Open)),
              ).otherwise(pen.apply(numbered(x))),
            )
          },
        )
      }
      [one(0), one(1)]
    }
    (_, ErasedBefore) | (_, ErasedAfter) =>
      [says(x => role(x, 3L), counts_as), births(5L, true, 5L)]
    (_, ErasedWithin) =>
      [
        @m.each(
          self.keepers(),
          within=keeper.f.yard,
          of=e => e[i.yard],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (p, _) => @m.always(known_keeper_pen.apply(going(p))),
        ),
        says(x => role(x, 3L), counts_as),
        births(5L, true, 5L),
      ]
    (_, Nested) =>
      [
        @m.each(
          box,
          within=f.yard,
          of=e => e[i.yard],
          missing=not_found,
          where_=(x, _) => is_open(x),
          through=self.goes_by(pen, [f.k.rising()]),
          (x, _) => {
            placed(
              before,
              pen,
              @m.always(
                pen.apply(x.remove(), more=[notes_it(f, x, had_its_turn)]),
              ),
            )
          },
        ),
      ]
    (_, WhenDue) => []
    (_, WhenAnswered) =>
      [
        @m.at(yard, e => @m.by_id(e[i.yard], missing=@m.refuse(not_found)), (
          y,
          _,
        ) => {
          @m.always(
            yard_pen.apply(
              y.moves(
                yard.f.call,
                from=[Quiet],
                to=Asked,
                or_refuse=not_from_there,
              ),
            ),
          )
        }),
      ]
    (_, EachCauses) =>
      [through(x => role(x, 1L), x => pen.apply(goes(x, Open, Held)))]
    (_, EachMakes | EachAsks | EachTwice | EachAnew) =>
      [through(first_two, x => pen.apply(goes(x, Open, Held)))]
    (_, TakesAll) => [goes_first(x => x[f.tag].equals(@m.lit(11L)))]
    (_, TwoWays) => [goes_first(x => role(x, 1L))]
    (_, ChangedThenRead) | (_, ReadThenChanged) => {
      let read_first = self.way is ReadThenChanged
      let by = if self.bad { too_great } else { 1L }
      let (first, then) = if read_first { (1, 0) } else { (0, 1) }
      [
        levels(Some(first), t => t[tray.f.level] + @m.lit(by)),
        through_boxes(
          box,
          e => e[i.yard],
          first_two,
          x => pen.apply(x.set(f.n, x[f.tray.then(tray.f.level)])),
          turn=c => placed_by_tray(Some(then), placed(Some(then), pen, c)),
        ),
      ]
    }
  }
}

///|
/// The numbers a pair has that is made only now.
let new_pair : (Int64, Int64) = (5L, 7L)

///|
/// One more mark, or pair, for each shelf.
fn Cell::one_beside(
  self : Cell,
  shelf : @m.Entity[Shelf],
  i : Acts,
) -> @m.Step[Acts] {
  @m.each(
    shelf,
    within=shelf.f.yard,
    of=e => e[i.yard],
    missing=not_found,
    where_=(_, _) => @m.lit(true),
    // Those that are born beside it have none.
    rows=OnlyOld,
    (s, _) => {
      @m.always(
        if self.kind is Stands {
          mark_pen.births(_ => [mark.f.shelf.from(s.id()), mark.f.k.to(5L)])
        } else {
          let (a, b) = new_pair
          let one = (a, b) => {
            [pair.f.shelf.from(s.id()), pair.f.a.to(a), pair.f.b.to(b)]
          }
          self
          .shelves()
          .apply(pair_pen.born(_ => one(a, b)), more=[
            pair_pen.born(_ => one(b, a)),
          ])
        },
      )
    },
  )
}

///|
fn[V] going(p : @m.Host[Keeper, V]) -> @m.Effect[Keeper, V] {
  p.moves(keeper.f.stand, from=[Here], to=Gone, or_refuse=not_from_there)
}

///|
struct Counted {
  yard : @m.Field[Counted, @m.Id[Yard], @m.Given]
  tag : @m.Field[Counted, Int64, @m.Shown]
}

///|
fn Cell::lists(self : Cell) -> @m.Query[Counted] {
  let box = self.boxes().entity()
  let f = box.f
  @m.query(
    "counted_in",
    of=box,
    under=[
      @m.grant(
        "box_for_the_system",
        of=box,
        to=@m.system,
        allows=(_, _) => @m.lit(true),
        shows=b => {
          let out = [
            b.tag.see(),
            b.yard.see(),
            b.state.see(),
            b.keeper.see(),
            b.tray.see(),
          ]
          if b.word is Some(word) {
            out.push(word.see())
          }
          match self.tells {
            Above => out.push(b.tray.then(tray.f.level).see())
            Who => out.push(b.keeper.then(keeper.f.faults).see())
            _ => ()
          }
          out
        },
      ),
    ],
    at_most=200,
    q => { yard: q.arg_id("yard", yard.name), tag: q.shows("tag", f.tag), },
    where_=(x, q, a) => {
      x[f.yard].equals(q[a.yard]) &
      (match self.tells {
        State => x[f.state].among(counting)
        Itself => self.itself().is_live(x.id())
        Above => x[f.tray.then(tray.f.level)].at_least(@m.lit(1L))
        Who => keepers.is_live(x[f.keeper])
        Word => x[word_of(f)].or_erased(@m.lit("-")).equals(@m.lit(counts_as))
      })
    },
    order=(x, _, _) => @m.sorted([x[f.tag].asc()]),
  )
}

///|
struct Said {
  word : @m.Field[Said, Int64, @m.Fixed]
}

///|
fn Cell::sends(self : Cell) -> @m.Process[Box, Said] {
  let pen = self.boxes()
  let f = pen.entity().f
  pen.process(
    "Sends",
    state=b => b.state,
    starts=counting,
    sends=x => [x[f.tag].sent("tag")],
    retry=@m.retry(times=3, within=@m.minutes(10)),
    receipt=c => { word: c.col("word", @m.int), },
    completed=(_, x, _) => {
      @m.always(
        pen.apply(
          x.moves(f.state, from=counting, to=Shut, or_refuse=not_from_there),
        ),
      )
    },
    failed=(x, _) => {
      @m.always(
        pen.apply(
          x.moves(f.state, from=counting, to=Shut, or_refuse=not_from_there),
        ),
      )
    },
    unknown=Shut,
    look_up=@m.never_look_up(why="an example"),
    turned=@m.turned_only_recorded(why="an example"),
    late=@m.late_only_recorded(why="an example"),
  )
}

///|
struct Line {
  tray : @m.Field[Line, @m.Id[Tray], @m.Told]
  many : @m.Field[Line, Int64, @m.Told]
}

///|
/// One line of an answer. No rule can go through them: each is looked at by itself, and kept with the answer.
let line : @m.Record[Line] = @m.record(
  @m.anyone,
  i => {
    tray: i.arg_id("tray_id", tray.name, @m.anyones()),
    many: i.arg("many", @m.int),
  },
  checks=l => {
    [@m.check(x => x[l.many].at_least(@m.lit(1L)), or_refuse=kept_out)]
  },
)

///|
struct Listed {
  word : @m.Field[Listed, Int64, @m.Fixed]
  lines : @m.Field[Listed, Array[@m.Args[Line]], @m.Fixed]
}

///|
/// What the yard asks for elsewhere, and what comes about with the answer. The answer has more lines where there is more
/// of everything.
fn Cell::calls(self : Cell) -> @m.Process[Yard, Listed] {
  yard_pen.process(
    "Calls",
    state=y => y.call,
    starts=[Asked],
    sends=y => [y[yard.f.closed].sent("closed")],
    retry=@m.retry(times=3, within=@m.minutes(10)),
    receipt=c => {
      word: c.col("word", @m.int),
      lines: c.col("lines", @m.list(line.ty)),
    },
    completed=(_, y, _) => {
      @m.always(
        yard_pen.apply(
          y.moves(yard.f.call, from=[Asked], to=Over, or_refuse=not_from_there),
        ),
      )
    },
    failed=(y, _) => {
      @m.always(
        yard_pen.apply(
          y.moves(yard.f.call, from=[Asked], to=Over, or_refuse=not_from_there),
        ),
      )
    },
    unknown=Over,
    look_up=@m.never_look_up(why="an example"),
    turned=@m.turned_only_recorded(why="an example"),
    late=@m.late_only_recorded(why="an example"),
  )
}

///|
fn Cell::module_(
  self : Cell,
) -> (@m.Module, @m.Interaction[Acts, Unit, @m.System]) {
  let pen = self.boxes()
  let box = pen.entity()
  let f = box.f
  let shelf = self.shelves().entity()
  let acts = self.acts()
  let parts = [
    yard.part(),
    self.keepers().part(),
    tray.part(),
    shelf.part(),
    box.part(),
    note.part(),
    acts.part(),
    leaves.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ]
  let own = (says : Int64) => {
    @m.at(box, _ => @m.own_row(), (x, _) => @m.always(notes(f, x, says)))
  }
  let rings = f.due.map(due => {
    @m.timer("Rings", of=box, at=_ => due, while_=x => self.still(f, x))
  })
  let bell = @m.timer("Bell", of=yard, at=y => y.bell, while_=y => {
    y[yard.f.call].among([Quiet])
  })
  match self.kind {
    Timer => if rings is Some(rings) { parts.push(rings.part()) }
    Process => parts.push(self.sends().part())
    Query => parts.push(self.lists().part())
    OnRemove => parts.push(labels().entity().part())
    Stands => {
      parts.push(self.places().part())
      parts.push(mark.part())
    }
    Turned => parts.push(pair.part())
    Closed => parts.push(closes.part())
    _ => ()
  }
  match self.way {
    WhenDue => parts.push(bell.part())
    WhenAnswered => parts.push(self.calls().part())
    _ => ()
  }
  let module_ = @m.module_("dimensions", parts, wires=w => {
    let by = f.shelf.present()
    let where_ = (x : @m.Raw[Box, @m.Plain]) => self.counts(f, x)
    if shelf.f.many is Some(many) {
      if self.kind is Sum {
        w.compute(many, @m.sum(box, by~, value=x => x[f.n], where_~))
      } else {
        w.compute(many, @m.count(box, by~, where_~))
      }
    }
    if shelf.f.one is Some(one) {
      let value = (x : @m.Raw[Box, @m.Plain]) => x[f.n]
      let order = (x : @m.Raw[Box, @m.Plain]) => x[f.k]
      if self.kind is Latest {
        w.compute(one, @m.latest(box, by~, value~, order~, where_~))
      } else {
        w.compute(one, @m.earliest(box, by~, value~, order~, where_~))
      }
    }
    if self.kind is Stands {
      let place = self.places().f
      let by_number = @m.alike(f.shelf.maybe_is_in(place.shelf), more=[
        f.k.is_in(place.k),
      ])
      w.compute(
        place.worth,
        @m.sum(box, by=by_number, value=x => x[f.n], where_~),
      )
      w.compute(
        place.marks,
        @m.count(
          mark,
          by=@m.alike(mark.f.shelf.is_in(place.shelf), more=[
            mark.f.k.is_in(place.k),
          ]),
        ),
      )
      w.compute(
        place.as_much,
        @m.count(
          box,
          by=@m.alike(f.shelf.maybe_is_in(place.shelf), more=[
            f.n.is_in(place.k),
          ]),
        ),
      )
    }
    if self.kind is Turned {
      let shelf = f.shelf.maybe_is_in(pair.f.shelf)
      w.compute(
        pair.f.alike_,
        @m.count(
          box,
          by=@m.alike(shelf, more=[f.k.is_in(pair.f.a), f.n.is_in(pair.f.b)]),
          where_~,
        ),
      )
      w.compute(
        pair.f.turned,
        @m.count(
          box,
          by=@m.alike(shelf, more=[f.k.is_in(pair.f.b), f.n.is_in(pair.f.a)]),
          where_~,
        ),
      )
    }
    if f.seen is Some(seen) {
      w.compute(seen, @m.lookup(f.tray.then(tray.f.level)))
    }
    w.when_asked(leaves, (i, _) => {
      [
        @m.each(
          self.keepers(),
          within=keeper.f.yard,
          of=e => e[i.yard],
          missing=not_found,
          where_=(_, _) => @m.lit(true),
          (p, _) => @m.always(self.keeper_pen().apply(going(p))),
        ),
      ]
    })
    w.when_asked(acts, (i, _) => {
      let steps = self.steps(pen, shelf, i)
      if self.kind is (Stands | Turned) {
        // Beside all that, one more comes that is counted by it, or that counts.
        steps.push(self.one_beside(shelf, i))
      }
      if self.kind is Stands && i.first is None {
        return steps
      }
      if self.kind is (Sweep | Finds | Stands) {
        let out = steps
        if i.first is Some(first) && self.kind is Stands {
          // Whoever goes by the number finds it just where it is there by then.
          let place = self.places()
          out.push(
            @m.at(
              place,
              e => {
                @m.by_key(
                  [
                    place.f.shelf.matches(e[first]),
                    place.f.k.matches(@m.lit(1L)),
                  ],
                  missing=@m.skip(),
                )
              },
              (x, _) => {
                let cases = @m.always(
                  note_pen.births(_ => {
                    [
                      note.f.yard.from(x[place.f.shelf.then(shelf.f.yard)]),
                      note.f.of.from(x[place.f.k]),
                      note.f.says.from(@m.lit(was_found)),
                    ]
                  }),
                )
                pen.in_turn(place=5, cases)
              },
            ),
          )
          return out
        }
        if i.first is Some(first) {
          let last = @m.at(
            box,
            e => {
              pen.or_born(
                [f.shelf.matches(@m.some(e[first])), f.k.matches(@m.lit(1L))],
                [
                  f.yard.from(e[i.yard]),
                  f.tray.from(e[first.then(shelf.f.tray)]),
                  f.keeper.from(e[first.then(shelf.f.keeper)]),
                  f.under.to(None),
                  f.beside.to(None),
                  f.tag.to(made_at_last),
                  f.role.to(0L),
                  f.n.to(5L),
                  f.state.born(Open),
                ],
              )
            },
            (x, _) => pen.in_turn(place=5, @m.always(notes(f, x, was_found))),
          )
          out.push(last)
          return out
        }
        out.push(
          @m.each(
            box,
            within=f.yard,
            of=e => e[i.yard],
            missing=not_found,
            where_=(x, _) => self.counts(f, x),
            door=@m.still_open(why="an example"),
            (x, _) => {
              // It goes by what is written of all of these, and each of them has its owner.
              placed(
                Some(5),
                pen,
                placed_by_tray(
                  Some(5),
                  placed_by_keeper(
                    Some(5),
                    self.keeper_pen(),
                    @m.always(notes(f, x, swept)),
                  ),
                ),
              )
            },
          ),
        )
        out
      } else {
        steps
      }
    })
    if self.kind is Closed {
      w.when_asked(closes, (i, _) => {
        [
          @m.at(yard, e => @m.by_id(e[i.yard], missing=@m.refuse(not_found)), (
            y,
            _,
          ) => @m.always(yard_pen.apply(y.set(yard.f.closed, @m.lit(true))))),
          @m.each(
            box,
            within=f.yard,
            of=e => e[i.yard],
            missing=not_found,
            where_=(x, _) => self.counts(f, x),
            door=@m.closed(
              (y, _) => y[yard.f.closed].equals(@m.lit(true)),
              or_refuse=kept_out,
            ),
            (x, _) => @m.always(notes(f, x, was_closed)),
          ),
        ]
      })
    }
    if self.kind is Enters {
      w.on(f.state.enters(Open), [own(entered)])
    }
    if self.kind is Born {
      w.on(box.born(), [own(was_born)])
    }
    if self.kind is Timer && rings is Some(rings) {
      w.on(rings.due(), [
        @m.at(box, _ => @m.own_row(), (x, _) => @m.always(notes(f, x, rang))),
      ])
    }
    if self.way is WhenDue {
      w.on(
        bell.due(),
        [
          @m.at(yard, _ => @m.own_row(), (y, _) => {
            @m.always(
              yard_pen.apply(
                y.moves(
                  yard.f.call,
                  from=[Quiet],
                  to=Over,
                  or_refuse=not_from_there,
                ),
              ),
            )
          }),
          ..self.brought(pen, shelf, e => e.row(), e => e.row()),
        ],
      )
    }
    if self.way is WhenAnswered {
      w.on(
        yard.f.call.enters(Over),
        self.brought(pen, shelf, e => e.id(), e => e.id()),
      )
    }
    if self.way is EachCauses {
      w.on(f.state.enters(Held), [
        @m.each(
          box,
          within=f.under.present(),
          of=e => e.id(),
          where_=(x, _) => x[f.role].equals(@m.lit(3L)),
          rows=OnlyOld,
          (x, _) => {
            // Which of the causes is first is told by their ids.
            pen.in_turn(
              @m.always(
                pen.apply(
                  x.moves(
                    f.state,
                    from=[Shut],
                    to=Open,
                    or_refuse=not_from_there,
                  ),
                ),
              ),
            )
          },
        ),
        @m.at(box, _ => @m.own_row(), (x, _) => {
          pen.in_turn(
            @m.always(
              pen.births(h => {
                [
                  f.yard.from(h[f.yard]),
                  f.shelf.from(h[f.shelf]),
                  f.tray.from(h[f.tray]),
                  f.keeper.from(h[f.keeper]),
                  f.under.from(@m.some(x.id())),
                  f.beside.to(None),
                  f.tag.from(h[f.tag] + @m.lit(4L)),
                  f.role.to(5L),
                  f.k.from(h[f.k] + @m.lit(self.new_k() - 1L)),
                  f.n.to(self.comes_with()),
                  f.state.born(Open),
                  ..self.more_of_a_new(f, 5L, h[f.yard], first=at => h[at]),
                ]
              }),
            ),
          )
        }),
      ])
    }
    if self.way is (EachMakes | EachAsks | EachTwice | EachAnew) {
      let its = if self.way is EachAnew { 3L } else { 5L }
      let of_two = (place : Int32) => {
        @m.at(
          box,
          e => {
            pen.or_born(
              [f.tag.matches(e.at(f.tag) - e.at(f.role) + @m.lit(its))],
              [
                f.yard.from(e.at(f.yard)),
                f.shelf.from(e.at(f.shelf)),
                f.tray.from(e.at(f.tray)),
                f.keeper.from(e.at(f.keeper)),
                f.under.to(None),
                f.beside.to(None),
                f.role.to(5L),
                f.k.from(e.at(f.k) + @m.lit(self.new_k() - 1L)),
                f.n.to(self.comes_with()),
                f.state.born(Open),
                ..self.more_of_a_new(f, 5L, e.at(f.yard), first=at => e.at(at)),
              ],
            )
          },
          (x, e) => {
            let more = pen.apply(x.set(f.n, x[f.n] + @m.lit(1L)))
            // The first of the two gives the new one its number and its place.
            let by = [e.at(f.tag).first_least()]
            let cases = pen.in_turn(
              place~,
              by~,
              match self.way {
                EachAsks =>
                  @m.when_judged(
                    "still small",
                    f.n,
                    f.tag,
                    (n, _) => n < 1000L,
                    more,
                  ).otherwise(@m.skip())
                EachAnew =>
                  @m.when(
                    e.at(f.role).equals(@m.lit(1L)),
                    pen.apply(x.remove()),
                  ).otherwise(more)
                _ => @m.always(more)
              },
            )
            // Where a label goes along, its owner says the same.
            if self.kind is OnRemove {
              labels().in_turn(place~, by~, cases)
            } else {
              cases
            }
          },
        )
      }
      w.on(
        f.state.enters(Held),
        if self.way is EachTwice {
          [of_two(0), of_two(1)]
        } else {
          [of_two(0)]
        },
      )
    }
    if self.way is BornWith {
      w.on(shelf.born(), [
        @m.at(shelf, _ => @m.own_row(), (s, _) => {
          let cases = @m.always(
            pen.births(h => {
              [
                f.yard.from(h[shelf.f.yard]),
                f.shelf.from(@m.some(s.id())),
                f.tray.from(h[shelf.f.tray]),
                f.keeper.from(h[shelf.f.keeper]),
                f.under.to(None),
                f.beside.to(None),
                f.tag.from(h[shelf.f.nr].times(@m.lit(10L)) + @m.lit(6L)),
                f.role.to(6L),
                f.k.to(if self.bad { 1L } else { 2L }),
                f.n.to(self.comes_with()),
                f.state.born(Open),
                ..self.more_of_a_new(f, 6L, h[shelf.f.yard]),
              ]
            }),
          )
          if self.kind is Sequence {
            pen.in_turn(cases)
          } else {
            cases
          }
        }),
      ])
    }
  })
  (module_, acts)
}
