// What a policy, a query and a wait are planned as, over the kiosk of the other tests.

///|
let clerk : Who[Kiosk] = callers("clerk", of=kiosk, live=me => {
  [(me[kiosk.f.open], refusal("closed", status=403))]
})

///|
let own : Grant[Kiosk] = grant(
  "own",
  of=kiosk,
  to=clerk,
  allows=(k, me) => k[kiosk.f.owner].equals(me.id()),
  shows=k => {
    [
      k.tag.see(),
      k.owner.then(kiosk.f.open).see().even_if_hidden(why="it is on the door"),
    ]
  },
)

///|
fn tag_at(hops : Array[@plan.Hop]) -> @plan.Path {
  { from: "Kiosk", hops, column: "tag", ty: kiosk.f.tag.ty.plan, }
}

///|
test "a policy says who, which rows, which columns" {
  assert_eq(own.plan.name, "own")
  assert_eq(own.plan.entity, "Kiosk")
  assert_eq(own.plan.who, clerk.plan)
  assert_eq(
    own.plan.where_,
    Apply(Equal, [Cell(Line, kiosk.f.owner.path()), MineId]),
  )
  assert_eq(own.plan.shows, [
    { path: tag_at([]), even_if_hidden: None, },
    {
      path: open_at([hop("owner")]),
      even_if_hidden: Some("it is on the door"),
    },
  ])
  assert_eq(own.plan.only_by, [])
  assert_true(!own.plan.only_to_exclude)
  assert_true(own.only_to_exclude().plan.only_to_exclude)
  // Of whom it is and what it shows, nothing is lost by that.
  assert_eq({ ..own.only_to_exclude().plan, only_to_exclude: false, }, own.plan)
}

///|
test "a row inside of another has a number of its own" {
  let k : Line[Kiosk, Reader] = { unit: (), }
  let nested = k.has(kiosk, a => {
    a[kiosk.f.open] &
    k.has(kiosk, b => b[kiosk.f.owner].equals(a.id())) &
    k.has(kiosk, b => b.id().equals(k.id()))
  })
  let inner = (where_ : @plan.Ast) => {
    @plan.Ast::Beside({
      asked: There,
      entity: "Kiosk",
      used: Some(kiosk.plan),
      number: 0,
      under: None,
      at: None,
      where_,
    })
  }
  // The two beside each other are never at hand together, so they may have the same.
  nested.planned(
    Beside({
      asked: There,
      entity: "Kiosk",
      used: Some(kiosk.plan),
      number: 1,
      under: None,
      at: None,
      where_: Apply(And, [
        Apply(And, [
          Cell(Beside(1), open_at([])),
          inner(
            Apply(Equal, [
              Cell(Beside(0), kiosk.f.owner.path()),
              IdOf(Beside(1)),
            ]),
          ),
        ]),
        inner(Apply(Equal, [IdOf(Beside(0)), IdOf(Line)])),
      ]),
    }),
  )
}

///|
test "rows he sees by the policies that are named" {
  let k : Line[Kiosk, Reader] = { unit: (), }
  k
  .count_visible([own], a => a[kiosk.f.open])
  .planned(
    Beside({
      asked: HowMany,
      entity: "Kiosk",
      used: None,
      number: 0,
      under: Some([own.plan]),
      at: None,
      where_: Cell(Beside(0), open_at([])),
    }),
  )
  k
  .visible_at(kiosk.f.parent, [own])
  .planned(
    Beside({
      asked: There,
      entity: "Kiosk",
      used: None,
      number: 0,
      under: Some([own.plan]),
      at: Some(kiosk.f.parent.path()),
      where_: Apply(Equal, [IdOf(Beside(0)), Cell(Line, kiosk.f.parent.path())]),
    }),
  )
}

///|
#warnings("-unused_field")
priv struct Wanted {
  boss : Field[Wanted, Id[Kiosk]?, Given]
  some : Field[Wanted, Array[Id[Kiosk]], Given]
  by : Field[Wanted, Light, Given]
  id : Field[Wanted, Id[Kiosk], Shown]
  open : Field[Wanted, Bool, Shown]
  tag : Field[Wanted, Visible[String?], Shown]
}

///|
fn wanted(name : String) -> Query[Wanted] {
  query(
    name,
    of=kiosk,
    under=[own],
    at_most=20,
    q => {
      boss: q.arg_id_opt("boss", kiosk_name),
      some: q.arg_ids("some", kiosk_name, visible_by=[own]),
      by: q.arg("by", one_of([Light::Green])),
      id: q.id(),
      open: q.shows("open", kiosk.f.owner.then(kiosk.f.open)),
      tag: q.shows_if_visible("tag", kiosk.f.tag),
    },
    where_=(k, a, f) => {
      a.if_given(f.boss, b => k[kiosk.f.owner].equals(b)) &
      k.id().in_list(a[f.some])
    },
    order=(k, a, f) => {
      a.choose(f.by, all=[Green], _ => {
        [
          k.visible_or(kiosk.f.open, hidden=lit(false)).desc(),
          k[kiosk.f.owner].asc(),
        ]
      })
    },
  )
}

///|
test "a query says what it is given, what it hands over, and in which order" {
  let q = wanted("kiosks")
  let id : @plan.TypePlan = Id("Kiosk")
  @debug.assert_eq(q.plan.args.map(a => (a.name, a.visible_by)), [
    ("boss", None),
    ("some", Some([own.plan])),
    ("by", None),
  ])
  assert_eq(q.plan.args[0].ty.bare(), id)
  assert_true(q.plan.args[0].ty.nullable())
  @debug.assert_eq(q.plan.shows, [
    { name: "id", what: Id, },
    { name: "open", what: Column(open_at([hop("owner")]), if_visible=false), },
    { name: "tag", what: Column(tag_at([]), if_visible=true), },
  ])
  let owner = @plan.Ast::Cell(Line, kiosk.f.owner.path())
  assert_eq(
    q.plan.where_,
    Apply(And, [
      IfGiven("boss", Apply(Equal, [owner, Arg("boss", q.plan.args[0].ty)])),
      Apply(In, [IdOf(Line), Arg("some", q.plan.args[1].ty)]),
    ]),
  )
  @debug.assert_eq(
    q.plan.order,
    Chosen("by", [
      (
        "green",
        [
          {
            by: Apply(OrHidden, [Cell(Line, open_at([])), Lit(Bool(false))]),
            desc: true,
          },
          { by: owner, desc: false, },
        ],
      ),
    ]),
  )
  assert_eq(q.plan.at_most, 20)
  assert_true(!q.plan.on_record && q.on_record().plan.on_record)
}

///|
test "a row that came back is only read with what its query shows" {
  let q = wanted("kiosks")
  let cap = @kernel.Cap::mint()
  let row = (tag : @plan.Value) => {
    q.got({ "id": Text("k1"), "open": Bool(true), "tag": tag }, cap)
  }
  assert_true(row(Many([Text("a")]))[q.f.open])
  @debug.assert_eq(row(Many([Text("a")]))[q.f.tag], Visible(Some("a")))
  // That there is none is not that he may not see it.
  @debug.assert_eq(row(Many([Null]))[q.f.tag], Visible(None))
  @debug.assert_eq(row(Many([]))[q.f.tag], Hidden)
  let other = wanted("other")
  let said = try row(Many([]))[other.f.open].to_string() catch {
    BadValue(why) => why
  } noraise {
    v => v
  }
  inspect(said, content="open of kiosks, not of other")
}

///|
test "a wait asks what its query shows" {
  let q = wanted("kiosks")
  let w = wait("opened", on=q, until=k => k[q.f.open])
  assert_eq(w.plan.name, "opened")
  @debug.assert_eq(w.plan.query, q.plan)
  assert_eq(
    w.plan.until,
    Cell(Line, { from: "kiosks", hops: [], column: "open", ty: Bool, }),
  )
}
