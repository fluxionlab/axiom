///|
/// Columns and ids as they stand in the tables below. `Slot` is the row at hand, `Seat` one looked
/// for beside it, `User` who is calling.
let slot : Path = { from: "Slot", hops: [], column: "owner", ty: Id("User"), }

///|
let maybe : Path = { ..slot, column: "maybe", ty: Opt(Id("User")), }

///|
let seat_of : Path = { from: "Seat", hops: [], column: "of", ty: Id("User"), }

///|
let seat_on : Path = { ..seat_of, column: "on", ty: Id("Slot"), }

///|
let seat_n : Path = { ..seat_of, column: "n", ty: Int, }

///|
let boss : Hop = { via: "boss", to: "User", maybe: false, now: false, }

///|
fn equal(a : Ast, b : Ast) -> Ast {
  Apply(Equal, [a, b])
}

///|
/// There is a seat for which this holds.
fn seats(number : Int32, where_ : Ast) -> BesidePlan {
  {
    asked: There,
    entity: "Seat",
    used: None,
    number,
    under: None,
    at: None,
    where_,
  }
}

///|
fn has(n : Int32, cond : Ast) -> Ast {
  Beside(seats(n, cond))
}

///|
test "whether a row has to be tied to who is calling" {
  let his = equal(Cell(Line, slot), MineId)
  let open : Ast = equal(
    Cell(Line, { ..slot, column: "n", ty: Int, }),
    Lit(Int(1L)),
  )
  let deny = (a : Ast) => Ast::Apply(Not, [a])
  let both = (a : Ast, b : Ast) => Ast::Apply(And, [a, b])
  let any = (a : Ast, b : Ast) => Ast::Apply(Or, [a, b])
  let known = (if_none : Bool, x : Ast) => {
    Ast::Apply(Known(if_none), [Cell(Line, maybe), x])
  }
  let value = Ast::Apply(There, [Cell(Line, maybe)])
  let on_it = equal(Cell(Beside(1), seat_on), IdOf(Line))
  let of_him = equal(Cell(Beside(1), seat_of), MineId)
  for
    i, c in [
      (his, true),
      (equal(MineId, Cell(Line, slot)), true),
      (equal(IdOf(Line), MineId), true),
      (equal(Cell(Line, slot), Mine({ ..slot, from: "User", })), true),
      // the same name is not the same person
      (equal(Cell(Line, slot), Mine({ ..slot, from: "User", ty: Int, })), false),
      (equal(Cell(Event, slot), MineId), false),
      (open, false),
      (Lit(Bool(true)), false),
      (deny(his), false),
      (deny(deny(his)), true),
      // both sides hold, or one that cannot be told
      (both(his, open), true),
      (both(open, his), true),
      (both(open, open), false),
      (any(his, open), false),
      (any(open, his), false),
      (any(his, his), true),
      // not (a or b): neither; not (a and b): one of them, and not which
      (deny(any(deny(his), open)), true),
      (deny(any(open, deny(his))), true),
      (deny(both(deny(his), deny(his))), true),
      (deny(both(deny(his), open)), false),
      (deny(both(open, deny(his))), false),
      // a value that may be missing: where it is, `if_none` is the answer
      (known(false, equal(value, MineId)), true),
      (known(true, equal(value, MineId)), false),
      (deny(known(true, deny(equal(value, MineId)))), true),
      (deny(known(false, deny(equal(value, MineId)))), false),
      (
        Apply(UnlessErased(false), [
          Cell(Line, slot),
          equal(Apply(Opened, [Cell(Line, slot)]), MineId),
        ]),
        true,
      ),
      // each of the two ways has to do it, by the condition or by itself
      (Apply(If, [open, his, his]), true),
      (Apply(If, [open, his, open]), false),
      (Apply(If, [open, open, his]), false),
      (Apply(If, [his, open, his]), true),
      (Apply(If, [deny(his), his, open]), true),
      // by a row beside it: that one is tied to this one, and to him
      (has(1, both(on_it, of_him)), true),
      (has(1, on_it), false),
      (has(1, of_him), false),
      (
        has(
          1,
          both(
            open,
            both(
              of_him,
              equal(Cell(Beside(1), seat_on), Cell(Beside(1), seat_on)),
            ),
          ),
        ),
        false,
      ),
      (deny(has(1, both(on_it, of_him))), false),
      (
        has(
          1,
          both(
            of_him,
            equal(
              Cell(Beside(1), seat_of),
              Apply(OrKeep, [IdOf(Line), IdOf(Beside(1))]),
            ),
          ),
        ),
        false,
      ),
      // by one beside that
      (
        has(
          2,
          both(
            equal(Cell(Beside(2), seat_on), IdOf(Line)),
            has(
              1,
              both(
                of_him,
                equal(Cell(Beside(1), seat_of), Cell(Beside(2), seat_of)),
              ),
            ),
          ),
        ),
        true,
      ),
      // no more than whether somebody counts
      (IsLive(person_plan, Cell(Line, slot)), false),
    ] {
    assert_eq((i, c.0.ties(true, Line)), (i, c.1))
  }
}

///|
let person_plan : WhoPlan = {
  kind: Account,
  name: "person",
  of: Some({ name: "User", columns: [], projects: None, }),
  live: [],
  never_stops: None,
  layer: None,
  only: [],
  waiver: None,
}

///|
test "in which set there is none" {
  let batch = (cond : Ast) => seats(1, cond).batch()
  let on_it = equal(Cell(Beside(1), seat_on), IdOf(Line))
  let of_him = equal(Cell(Beside(1), seat_of), MineId)
  let by_n = equal(Cell(Beside(1), seat_n), Lit(Int(1L)))
  for
    i, c in [
      (on_it, Some(("on", "Slot"))),
      (Apply(And, [by_n, of_him]), Some(("of", "User"))),
      (by_n, None),
      (Apply(Or, [on_it, of_him]), None),
      (Apply(Not, [on_it]), None),
      // one step further is another row
      (equal(Cell(Beside(1), { ..seat_of, hops: [boss], }), MineId), None),
      (
        equal(
          Cell(Beside(1), seat_of),
          Cell(Beside(1), { ..seat_of, column: "by", }),
        ),
        None,
      ),
      (equal(Cell(Line, slot), MineId), None),
    ] {
    assert_eq((i, batch(c.0)), (i, c.1))
  }
}

///|
test "how a row beside it is found" {
  let by = (cond : Ast) => seats(1, cond).same_columns()
  let row = (path : Path) => Ast::Cell(Beside(1), path)
  assert_eq(
    by(
      Apply(And, [
        equal(row(seat_on), IdOf(Line)),
        Apply(And, [
          equal(Lit(Int(3L)), row(seat_n)),
          // another column of its own says nothing of which row it is
          equal(row(seat_of), row({ ..seat_of, column: "by", })),
        ]),
      ]),
    ),
    ["on", "n"],
  )
  assert_eq(by(equal(IdOf(Beside(1)), Cell(Line, slot))), ["id"])
  assert_eq(
    by(
      Apply(Known(false), [
        row(maybe),
        equal(Apply(There, [row(maybe)]), MineId),
      ]),
    ),
    ["maybe"],
  )
  assert_eq(by(Apply(Known(true), [row(maybe), equal(row(maybe), MineId)])), [])
  assert_eq(by(Apply(Or, [equal(row(seat_of), MineId), Lit(Bool(true))])), [])
  assert_eq(by(equal(row({ ..seat_of, hops: [boss], }), MineId)), [])
}

///|
test "what an expression asks, of which row, and whether a row has to be there" {
  let said = (x : Ast) => {
    let out = []
    x.look(line="Slot", me="User", a => {
      out.push(
        match a {
          Column(row, read) =>
            "\{read.of()}.\{read.path.map_or("id", p => p.column)}\{if row is None { " his" } else { "" }}"
          Row(h, side) => "\{h.entity} \{side}"
          Live(who, _) => "\{who.name}?"
          Set(set) => "all \{set.entity}"
        },
      )
    })
    out.join(", ")
  }
  let one = has(1, Cell(Beside(1), seat_n))
  let open : Ast = Cell(Line, slot)
  for
    c in [
      (one, "Seat 1, Seat.n"),
      (Apply(Not, [one]), "Seat -1, Seat.n"),
      (Apply(And, [one, Apply(Not, [one])]), "Seat 1, Seat.n, Seat -1, Seat.n"),
      (Apply(Or, [open, one]), "Slot.owner, Seat 1, Seat.n"),
      (Apply(Known(false), [open, one]), "Slot.owner, Seat 1, Seat.n"),
      (Apply(UnlessErased(true), [open, one]), "Slot.owner, Seat 1, Seat.n"),
      (
        Apply(If, [open, one, one]),
        "Slot.owner, Seat 1, Seat.n, Seat 1, Seat.n",
      ),
      (Apply(If, [one, open, open]), "Seat 0, Seat.n, Slot.owner, Slot.owner"),
      (equal(one, Lit(Bool(true))), "Seat 0, Seat.n"),
      (Apply(Not, [equal(one, Lit(Bool(true)))]), "Seat 0, Seat.n"),
      (MineId, "User.id his"),
      (Mine({ ..slot, from: "User", hops: [boss], }), "User.owner his"),
      (IsLive(person_plan, open), "person?, Slot.owner"),
      (IfGiven("n", one), "Seat 1, Seat.n"),
      // How many there are is asked even where there is to be none.
      (
        equal(Beside({ ..seats(1, open), asked: HowMany, }), Lit(Int(0L))),
        "Seat 0, Slot.owner",
      ),
      (
        Apply(Less, [
          HowMany({
            entity: "Seat",
            within: "on",
            of: open,
            where_: Cell(Line, seat_n),
          }),
          Lit(Int(3L)),
        ]),
        "Slot.owner, all Seat, Seat.n",
      ),
      (
        Held({
          name: "c",
          of: "User",
          on: Line,
          at: [boss],
          body: Held({
            name: "d",
            of: "Firm",
            on: Host,
            at: [{ ..boss, to: "Firm", }],
            body: Cell(Host, { ..slot, from: "Firm", column: "open", }),
          }),
        }),
        "Firm.open",
      ),
    ] {
    assert_eq(said(c.0), c.1)
  }
}

///|
test "how strongly each row is held" {
  let column = (name : String, how : How) => ColumnPlan::{
    name,
    ty: Id("User"),
    how,
    owners: [],
    group: None,
  }
  let entities = [
    EntityPlan::{
      name: "Slot",
      columns: [column("owner", Link)],
      projects: None,
    },
    {
      name: "Seat",
      columns: [column("of", Link), column("on", Link), column("n", Mutable)],
      projects: None,
    },
    { name: "User", columns: [column("boss", Mutable)], projects: None, },
  ]
  let locks = (way : Ast) => {
    let whose : WhosePlan = {
      to: "Slot",
      by: His([("mine", way)]),
      also: [],
      on_its_own: None,
    }
    let item : ItemPlan = {
      name: "s",
      ty: Id("Slot"),
      whose: Some(whose),
      repeats: false,
      missing: None,
      seen: false,
      only_noted: false,
      holder: None,
      owners: [],
    }
    let named : NamedPlan = {
      at: "s",
      names: ["s"],
      item,
      whose,
      who: person_plan,
      beside: [item],
      many: false,
    }
    named.locks(name => entities.iter().find_first(e => e.name == name), _ => [])
  }
  let slot_is_there = NamedLock::Rows("Slot", KeyShare)
  assert_eq(locks(Lit(Bool(true))), [slot_is_there])
  // A reference that may change is held as it is, the row it leads to as what is asked of it.
  assert_eq(locks(Cell(Line, { ..slot, hops: [{ ..boss, now: true, }], })), [
    Rows("Slot", Share),
    Rows("User", Share),
  ])
  assert_eq(
    locks(
      Mine({ ..slot, from: "User", hops: [{ ..boss, now: true, }], ty: Int, }),
    ),
    [slot_is_there, Rows("User", Share)],
  )
  // In a set where there has to be none, only the columns of the rows of that set are looked at.
  let none = Ast::Apply(Not, [
    has(
      1,
      Apply(And, [
        equal(Cell(Beside(1), seat_on), IdOf(Line)),
        equal(
          Cell(Beside(1), seat_n),
          Cell(Line, { ..slot, column: "n", ty: Int, }),
        ),
      ]),
    ),
  ])
  assert_eq(locks(none), [
    NoneOf({
      of: "Seat",
      within: "on",
      anchor: "Slot",
      looks_at: [
        { column: "n", derived: false, },
        { column: "on", derived: false, },
      ],
    }),
    Rows("Slot", Share),
  ])
  // What a row further in is asked is not a column of that set.
  assert_eq(
    locks(
      Apply(Not, [
        has(
          2,
          Apply(And, [
            equal(Cell(Beside(2), seat_on), IdOf(Line)),
            has(1, Cell(Beside(1), seat_n)),
          ]),
        ),
      ]),
    ),
    [
      NoneOf({
        of: "Seat",
        within: "on",
        anchor: "Slot",
        looks_at: [{ column: "on", derived: false, }],
      }),
      Rows("Slot", Share),
    ],
  )
  // Whoever is asked about, those he is asked by, and the rows on the way are held as they are.
  let through = {
    ..person_plan,
    name: "aide",
    of: Some({ name: "Aide", columns: [], projects: None, }),
    layer: Some({
      through: {
        from: "Aide",
        hops: [{ ..boss, to: "Team", }],
        column: "lead",
        ty: Id("User"),
      },
      as_: {
        ..person_plan,
        live: [
          {
            cond: IsLive(
              {
                ..person_plan,
                name: "firm",
                of: Some({ name: "Firm", columns: [], projects: None, }),
              },
              Mine(slot),
            ),
            or_refuse: { code: "gone", },
          },
        ],
      },
    }),
  }
  assert_eq(
    locks(
      IsLive(through, Cell(Line, { ..slot, hops: [{ ..boss, to: "Desk", }], })),
    ),
    [
      slot_is_there,
      Rows("Aide", Share),
      Rows("Team", Share),
      Rows("User", Share),
      Rows("Firm", Share),
      Rows("Desk", Share),
    ],
  )
}

///|
test "the numbers of the rows beside it follow the order they are written in" {
  let open : Ast = Cell(Line, slot)
  let held = (row : Row) => {
    Ast::Held({
      name: "c",
      of: "Seat",
      on: row,
      at: [],
      body: Cell(Host, seat_n),
    })
  }
  let written = has(
    3,
    Apply(And, [
      has(1, equal(Cell(Beside(1), seat_of), Cell(Beside(3), seat_of))),
      held(Beside(3)),
      has(2, IsLive(person_plan, Cell(Beside(2), seat_of))),
      open,
    ]),
  )
  assert_eq(written.highest(), 3)
  assert_eq(Ast::Apply(Not, [written]).highest(), 3)
  assert_eq(has(1, has(2, open)).highest(), 2)
  assert_eq(open.highest(), -1)
  assert_eq(
    written.numbered(),
    has(
      1,
      Apply(And, [
        has(2, equal(Cell(Beside(2), seat_of), Cell(Beside(1), seat_of))),
        held(Beside(1)),
        has(3, IsLive(person_plan, Cell(Beside(3), seat_of))),
        open,
      ]),
    ),
  )
}
