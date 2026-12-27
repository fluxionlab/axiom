///|
struct Shelf {
  up : @m.Field[Shelf, @m.Id[Shelf]?, @m.Link]
  title : @m.Field[Shelf, String, @m.Mutable]
  n : @m.Field[Shelf, Int64, @m.Mutable]
}

///|
struct Box {
  up : @m.Field[Box, @m.Id[Shelf], @m.Link]
  title : @m.Field[Box, String, @m.Mutable]
  n : @m.Field[Box, Int64, @m.Mutable]
  /// Of the items that have it above them: how many are of the kind "paid", are not on, have no
  /// remark that says "x", and what the ones above five come to.
  paid : @m.Field[Box, Int64, @m.Derived]
  off : @m.Field[Box, Int64, @m.Derived]
  not_x : @m.Field[Box, Int64, @m.Derived]
  large : @m.Field[Box, Int64, @m.Derived]
  greatest : @m.Field[Box, Int64?, @m.Derived]
  /// Set by a rule of the item that is put in it.
  touched : @m.Field[Box, Bool, @m.Kept]
}

///|
enum Stage {
  Open
  Shut
  Seen
}

///|
impl @m.Choice for Stage with fn text(self) {
  match self {
    Open => "open"
    Shut => "shut"
    Seen => "seen"
  }
}

///|
impl @m.State for Stage with fn next(self) {
  match self {
    Open => [Shut, Seen]
    Shut | Seen => []
  }
}

///|
struct Item {
  up : @m.Field[Item, @m.Id[Box], @m.Link]
  over : @m.Field[Item, @m.Id[Box], @m.Link]
  doc : @m.Field[Item, Json, @m.Fixed]
  doc_text : @m.Field[Item, String, @m.Fixed]
  kind : @m.Field[Item, String, @m.Fixed]
  n : @m.Field[Item, Int64, @m.Mutable]
  price : @m.Field[Item, @m.Decimal, @m.Fixed]
  on : @m.Field[Item, Bool, @m.Fixed]
  note : @m.Field[Item, String?, @m.Fixed]
  due : @m.Field[Item, @m.Time, @m.Fixed]
  no : @m.Field[Item, Int64, @m.Stamped]
  stage : @m.Field[Item, Stage, @m.Staged]
}

///|
/// Something was done because a condition held.
struct Hit {
  what : @m.Field[Hit, String, @m.Fixed]
}

///|
struct Put {
  up : @m.Field[Put, @m.Id[Box], @m.Told]
  over : @m.Field[Put, @m.Id[Box], @m.Told]
  mode : @m.Field[Put, String, @m.Told]
  given : @m.Field[Put, String?, @m.Told]
  text : @m.Field[Put, String, @m.Told]
  doc : @m.Field[Put, Json, @m.Told]
  n : @m.Field[Put, Int64, @m.Told]
  price : @m.Field[Put, @m.Decimal, @m.Told]
  on : @m.Field[Put, Bool, @m.Told]
}

///|
struct Shut_ {
  item : @m.Field[Shut_, @m.Id[Item], @m.Told]
}

///|
struct Sweep {
  up : @m.Field[Sweep, @m.Id[Box], @m.Told]
}

///|
struct Found {
  item : @m.Field[Found, @m.Id[Item], @m.Shown]
}

///|
/// What a condition may ask of an item, for whoever asks it.
priv struct Asked[H, V] {
  n : @m.Expr[H, V, Int64]
  kind : @m.Expr[H, V, String]
  doc_text : @m.Expr[H, V, String]
  price : @m.Expr[H, V, @m.Decimal]
  on : @m.Expr[H, V, Bool]
  note : @m.Expr[H, V, String?]
}

///|
/// The same along its references.
priv struct Above[H, V] {
  up_title : @m.Expr[H, V, String]
  up_n : @m.Expr[H, V, Int64]
  over_title : @m.Expr[H, V, String]
  over_n : @m.Expr[H, V, Int64]
  up_up_title : @m.Expr[H, V, String]
  up_up_n : @m.Expr[H, V, Int64]
  up_up_up_n : @m.Expr[H, V, Int64?]
  over_up_up_n : @m.Expr[H, V, Int64?]
}

///|
/// Conditions on the item that `the_item` puts there, and whether each has to hold.
fn[H, V] of_itself(
  x : Asked[H, V],
) -> Array[(String, @m.Expr[H, V, Bool], Bool)] {
  let int = (n : Int64) => (@m.lit(n) : @m.Expr[H, V, Int64])
  let text = (s : String) => (@m.lit(s) : @m.Expr[H, V, String])
  let money = (n : Int64, scale : Int32) => {
    (@m.amount(@m.units(n, scale~)) : @m.Expr[H, V, @m.Decimal])
  }
  [
    ("n is 7", x.n.equals(int(7)), true),
    ("n is 2, as that of its box is", x.n.equals(int(2)), false),
    ("n is above 5", x.n.more(int(5)), true),
    ("n is above 7", x.n.more(int(7)), false),
    ("the kind is paid", x.kind.equals(text("paid")), true),
    ("the kind is what its JSON says", x.kind.equals(text("json")), false),
    ("the text is zzz", x.doc_text.equals(text("zzz")), true),
    ("the text is what its JSON says", x.doc_text.equals(text("s1")), false),
    ("the price is 10", x.price.equals(money(10, 0)), true),
    ("the price is 10.0000", x.price.equals(money(100000, 4)), true),
    ("the price is 10.001", x.price.equals(money(10001, 3)), false),
    ("the price is above 5", x.price.more(money(5, 0)), true),
    ("the price is above 9.999", x.price.more(money(9999, 3)), true),
    ("it is on", x.on, true),
    ("it is on, said at length", x.on.equals(@m.lit(true)), true),
    ("it is off", x.on.negate(), false),
    ("there is no note", x.note.is_none(), true),
    (
      "the note is x",
      x.note.known(s => s.equals(text("x")), if_none=false),
      false,
    ),
    (
      "the note is not x, none is none",
      x.note.known(s => s.equals(text("x")).negate(), if_none=false),
      false,
    ),
    (
      "it is not so that the note is x",
      x.note.known(s => s.equals(text("x")), if_none=false).negate(),
      true,
    ),
    (
      "the note is x, or there is none",
      x.note.known(s => s.equals(text("x")), if_none=true),
      true,
    ),
    ("the note, or -, is -", x.note.or(text("-")).equals(text("-")), true),
  ]
}

///|
fn[H, V] of_what_is_above(
  x : Above[H, V],
) -> Array[(String, @m.Expr[H, V, Bool], Bool)] {
  let int = (n : Int64) => (@m.lit(n) : @m.Expr[H, V, Int64])
  let text = (s : String) => (@m.lit(s) : @m.Expr[H, V, String])
  let is_ = (x : @m.Expr[H, V, Int64?], n : Int64) => {
    x.known(got => got.equals(int(n)), if_none=false)
  }
  [
    ("its box is right", x.up_title.equals(text("right")), true),
    ("its box is left", x.up_title.equals(text("left")), false),
    ("the other box is left", x.over_title.equals(text("left")), true),
    ("the other box is right", x.over_title.equals(text("right")), false),
    ("n of its box is 2", x.up_n.equals(int(2)), true),
    ("n of its box is 7, as its own is", x.up_n.equals(int(7)), false),
    ("n of the other box is 9", x.over_n.equals(int(9)), true),
    ("the shelf of its box is low", x.up_up_title.equals(text("low")), true),
    (
      "the shelf is right, as the box is",
      x.up_up_title.equals(text("right")),
      false,
    ),
    ("n two above is 3", x.up_up_n.equals(int(3)), true),
    ("n two above is 2, as that of the box is", x.up_up_n.equals(int(2)), false),
    ("n two above is 7, as its own is", x.up_up_n.equals(int(7)), false),
    ("n three above is 4", is_(x.up_up_up_n, 4), true),
    ("n three above is 3, as two above", is_(x.up_up_up_n, 3), false),
    ("n three above is 7, as its own is", is_(x.up_up_up_n, 7), false),
    ("three above the other there is none", x.over_up_up_n.is_none(), true),
    ("three above there is none", x.up_up_up_n.is_none(), false),
  ]
}

///|
/// The ones that have to hold, each with where it was asked.
fn[H, V] wanted(
  place : String,
  all : Array[(String, @m.Expr[H, V, Bool], Bool)],
) -> Array[String] {
  all.filter(c => c.2).map(c => "\{place}: \{c.0}")
}

///|
/// One rule for each condition, and what is written down where all goes as it should.
fn[H, V] rules(
  entity : @m.Entity[H],
  hit_pen : @m.Pen[Hit],
  place : String,
  find : (@m.Event[H, V]) -> @m.Target[H, V],
  all : (@m.Host[H, V], @m.Event[H, V]) -> Array[
    (String, @m.Expr[H, V, Bool], Bool),
  ],
) -> (Array[@m.Step[V]], Array[String]) {
  let steps = []
  let mut want = []
  let mut count = 1
  let mut at = 0
  while at < count {
    let here = at
    steps.push(
      @m.at(entity, find, (o, e) => {
        let all = all(o, e)
        count = all.length()
        want = wanted(place, all)
        it_held(all[here].1, hit_pen, "\{place}: \{all[here].0}")
      }),
    )
    at += 1
  }
  (steps, want)
}

///|
fn[H, V] it_held(
  cond : @m.Expr[H, V, Bool],
  hit_pen : @m.Pen[Hit],
  what : String,
) -> @m.Cases[H, V] {
  @m.when(
    cond,
    hit_pen.births(_ => [hit_pen.entity().f.what.from(@m.lit(what))]),
  ).otherwise(@m.skip())
}

///|
/// The application, and what its conditions have to say.
priv struct Made {
  module_ : @m.Module
  shelf : @m.Entity[Shelf]
  box : @m.Entity[Box]
  item : @m.Entity[Item]
  hit : @m.Entity[Hit]
  put : @m.Interaction[Put, Unit, @m.Anyone]
  shut : @m.Interaction[Shut_, Unit, @m.Anyone]
  sweep : @m.Interaction[Sweep, Unit, @m.Anyone]
  /// What is to be found in `Hit` after the item was put there, after the sweep, and after its time
  /// has come.
  when_put : Array[String]
  when_swept : Array[String]
  when_due : Array[String]
  /// One query for each condition, once in the query and once in the policy, and whether it finds
  /// the item.
  reads : Array[(String, @m.Query[Found], Bool)]
}

///|
fn word(most : Int32) -> @m.Type[String] {
  @m.not_personal(@m.text(least=0, most~), why="a word of the example")
}

///|
let missing : @m.Refusal = @m.refusal("missing", status=404)

///|
let bad : @m.Refusal = @m.refusal("bad", status=422)

///|
let not_so : @m.Refusal = @m.refusal("not_so", status=409)

///|
fn made(names : Names) -> Made {
  let shelf_name : @m.Name[Shelf] = @m.name(names.shelf)
  let shelf_pen : @m.Pen[Shelf] = @m.pen(shelf_name, c => {
    up: c.refers_opt(names.up, shelf_name),
    title: c.mutable("title", word(20)),
    n: c.mutable("n", @m.int),
  })
  let shelf : @m.Entity[Shelf] = shelf_pen.entity()
  let box_pen : @m.Pen[Box] = @m.pen(@m.name(names.box), c => {
    up: c.refers(names.up, shelf.name),
    title: c.mutable("title", word(20)),
    n: c.mutable("n", @m.int),
    paid: c.derived("paid", @m.int),
    off: c.derived("off", @m.int),
    not_x: c.derived("not_x", @m.int),
    large: c.derived("large", @m.int),
    greatest: c.derived("greatest", @m.opt(@m.int)),
    touched: c.kept("touched", @m.bool, starts=false),
  })
  let box : @m.Entity[Box] = box_pen.entity()
  let item_pen : @m.Pen[Item] = @m.pen(
    @m.name(names.item),
    c => {
      let up = c.refers(names.up, box.name)
      {
        up,
        over: c.refers(names.over, box.name),
        doc: c.col(names.doc, @m.not_personal(@m.json, why="an example")),
        doc_text: c.col(names.doc_text, word(20)),
        kind: c.col(names.kind, word(20)),
        n: c.mutable("n", @m.int),
        price: c.col("price", @m.decimal(18, 2)),
        on: c.col("is_on", @m.bool),
        note: c.col("note", @m.opt(word(20))),
        due: c.col("due", @m.time),
        no: c.sequence("no", within=[up.col()]),
        stage: c.state("stage", all=[Open, Shut, Seen], born=[Open]),
      }
    },
    checks=i => {
      [
        @m.check(
          x => x[i.kind].equals(@m.lit("paid")) | x[i.n].more(@m.lit(100)),
          or_refuse=bad,
        ),
      ]
    },
    gates=i => {
      [
        @m.gate(
          i.stage,
          Shut,
          x => {
            x[i.up.then(box.f.n)].equals(@m.lit(2)) &
            x[i.up.then(box.f.up).then(shelf.f.n)].equals(@m.lit(3))
          },
          or_refuse=not_so,
        ),
      ]
    },
  )
  let item : @m.Entity[Item] = item_pen.entity()
  let hit_pen : @m.Pen[Hit] = @m.pen(@m.name(names.hit), c => {
    what: c.col("what", word(200)),
  })
  let hit : @m.Entity[Hit] = hit_pen.entity()
  let i = item.f
  let b = box.f
  let by_payload : Ref[Array[String]] = { val: [], }
  let put : @m.Interaction[Put, Unit, @m.Anyone] = @m.interaction(
    "Put",
    who=@m.anyone,
    outcome=@m.done(),
    a => {
      up: a.arg_id("a_box", box.name, @m.anyones()),
      over: a.arg_id(
        "other_box",
        box.name,
        @m.anyones().on_its_own(why="any two boxes"),
      ),
      mode: a.arg(names.mode, @m.text(least=0, most=20)),
      given: a.arg(names.given, @m.opt(@m.text(least=0, most=20))),
      text: a.arg("text", @m.text(least=0, most=20)),
      doc: a.arg("json", @m.json),
      n: a.arg("n", @m.int),
      price: a.arg("price", @m.decimal(18, 2)),
      on: a.arg("is_on", @m.bool),
    },
  )
  let put_rules = {
    let p = put.f

    let (steps, want) = rules(
      box,
      hit_pen,
      "payload",
      e => @m.by_id(e[p.up], missing=@m.refuse(missing)),
      (_, e) => {
        of_itself({
          n: e[p.n],
          kind: e[p.mode],
          doc_text: e[p.text],
          price: e[p.price],
          on: e[p.on],
          note: e[p.given],
        })
      },
    )
    by_payload.val = want
    steps.push(
      @m.at(box, e => @m.by_id(e[p.up], missing=@m.refuse(missing)), (_, e) => {
        @m.always(
          item_pen.births(_ => {
            [
              i.up.from(e[p.up]),
              i.over.from(e[p.over]),
              i.doc.from(e[p.doc]),
              i.doc_text.from(e[p.text]),
              i.kind.from(e[p.mode]),
              i.n.from(e[p.n]),
              i.price.from(e[p.price]),
              i.on.from(e[p.on]),
              i.note.from(e[p.given]),
              i.due.from(e.now()),
              i.stage.born(Open),
            ]
          }),
        )
      }),
    )
    steps
  }
  let shut : @m.Interaction[Shut_, Unit, @m.Anyone] = @m.interaction(
    "Shut",
    who=@m.anyone,
    outcome=@m.done(),
    a => { item: a.arg_id("one", item.name, @m.anyones()), },
  )
  let shut_rules = {
    let p = shut.f

    [
      @m.at(item, e => @m.by_id(e[p.item], missing=@m.refuse(missing)), (o, _) => {
        @m.always(
          item_pen.apply(o.moves(i.stage, from=[Open], to=Shut, or_refuse=bad)),
        )
      }),
    ]
  }
  // Each row by what is written in the condition of the set.
  let by_set : Ref[Array[String]] = { val: [], }
  let sweep : @m.Interaction[Sweep, Unit, @m.Anyone] = @m.interaction(
    "Sweep",
    who=@m.anyone,
    outcome=@m.done(),
    a => { up: a.arg_id("a_box", box.name, @m.anyones()), },
  )
  let sweep_rules = {
    let p = sweep.f

    let steps = []
    let mut count = 1
    let mut at = 0
    while at < count {
      let here = at
      let mut what = ""
      steps.push(
        @m.each(
          item,
          within=i.up,
          of=e => e[p.up],
          missing~,
          where_=(r, _) => {
            let all = of_itself({
              n: r[i.n],
              kind: r[i.kind],
              doc_text: r[i.doc_text],
              price: r[i.price],
              on: r[i.on],
              note: r[i.note],
            })
            count = all.length()
            by_set.val = wanted("set", all)
            what = "set: \{all[here].0}"
            all[here].1
          },
          through=@m.any_order(why="each is written down by itself"),
          (_, _) => it_held(@m.lit(true), hit_pen, what),
        ),
      )
      at += 1
    }
    steps
  }
  let (is_due, when_due) = rules(item, hit_pen, "due", _ => @m.own_row(), (o, _) => {
    [
      ..of_itself(host_itself(i, o)),
      ..of_what_is_above(host_above(i, b, shelf.f, o)),
    ]
  })
  let due = @m.timer("Due", of=item, at=i => i.due, while_=o => {
    o[i.stage].among([Open]) & o[i.up.then(b.n)].equals(@m.lit(2))
  })
  let (born, when_born) = rules(item, hit_pen, "born", _ => @m.own_row(), (o, _) => {
    [
      ..of_itself(host_itself(i, o)),
      ..of_what_is_above(host_above(i, b, shelf.f, o)),
    ]
  })
  let (told, when_told) = rules(item, hit_pen, "event", _ => @m.own_row(), (
    _,
    e,
  ) => {
    of_itself({
      n: e[i.n],
      kind: e[i.kind],
      doc_text: e[i.doc_text],
      price: e[i.price],
      on: e[i.on],
      note: e[i.note],
    })
  })
  // To the row its reference points at, and to no other.
  let touches : @m.Step[Item] = @m.at(box, e => @m.by_id(e[i.up]), (o, _) => {
    @m.always(box_pen.apply(o.set(b.touched, @m.lit(true))))
  })
  let module_ = @m.module_(
    "shelves",
    [
      shelf.part(),
      box.part(),
      item.part(),
      hit.part(),
      put.part(),
      shut.part(),
      sweep.part(),
      due.part(),
    ],
    wires=w => {
      w.when_asked(put, (_, _) => put_rules)
      w.when_asked(shut, (_, _) => shut_rules)
      w.when_asked(sweep, (_, _) => sweep_rules)
      w.on(item.born(), [..born, ..told, touches])
      w.on(due.due(), is_due)
      w.compute(
        b.paid,
        @m.count(item, by=i.up, where_=r => r[i.kind].equals(@m.lit("paid"))),
      )
      w.compute(b.off, @m.count(item, by=i.up, where_=r => r[i.on].negate()))
      w.compute(
        b.not_x,
        @m.count(item, by=i.up, where_=r => {
          r[i.note].known(s => s.equals(@m.lit("x")), if_none=false).negate()
        }),
      )
      w.compute(
        b.large,
        @m.sum(item, by=i.up, value=i.n, where_=r => {
          r[i.price].more(@m.amount(@m.units(5, scale=0)))
        }),
      )
      w.compute(
        b.greatest,
        @m.latest(item, by=i.up, value=r => r[i.n], order=r => r[i.n]),
      )
    },
  )
  let reads = []
  let mut count = 1
  let mut at = 0
  while at < count {
    let here = at
    let all = fn(c : @m.Line[Item, Found]) {
      let all = line_all(i, b, shelf.f, c)
      count = all.length()
      all
    }
    let mut what = ""
    let mut want = false
    let open = @m.grant(
      "open",
      of=item,
      to=@m.anyone,
      allows=(_, _) => @m.lit(true),
      shows=_ => [],
    )
    let only = @m.grant(
      "only\{here}",
      of=item,
      to=@m.anyone,
      allows=(c, _) => line_all(i, b, shelf.f, c)[here].1,
      shows=_ => [],
    )
    let asked = @m.query(
      "asked\{here}",
      of=item,
      under=[open],
      at_most=9,
      q => Found::{ item: q.id(), },
      where_=(c, _, _) => {
        let one = all(c)[here]
        what = one.0
        want = one.2
        one.1
      },
      order=(_, _, _) => @m.sorted([]),
    )
    let seen = @m.query(
      "seen\{here}",
      of=item,
      under=[only],
      at_most=9,
      q => Found::{ item: q.id(), },
      where_=(_, _, _) => @m.lit(true),
      order=(_, _, _) => @m.sorted([]),
    )
    reads.push(("query: \{what}", asked, want))
    reads.push(("policy: \{what}", seen, want))
    at += 1
  }
  {
    module_,
    shelf,
    box,
    item,
    hit,
    put,
    shut,
    sweep,
    when_put: [..by_payload.val, ..when_born, ..when_told],
    when_swept: by_set.val,
    when_due,
    reads,
  }
}

///|
fn[V] host_itself(i : Item, o : @m.Host[Item, V]) -> Asked[Item, V] {
  {
    n: o[i.n],
    kind: o[i.kind],
    doc_text: o[i.doc_text],
    price: o[i.price],
    on: o[i.on],
    note: o[i.note],
  }
}

///|
fn[V] host_above(
  i : Item,
  b : Box,
  s : Shelf,
  o : @m.Host[Item, V],
) -> Above[Item, V] {
  let up = i.up.then(b.up)
  {
    up_title: o[i.up.then(b.title)],
    up_n: o[i.up.then(b.n)],
    over_title: o[i.over.then(b.title)],
    over_n: o[i.over.then(b.n)],
    up_up_title: o[up.then(s.title)],
    up_up_n: o[up.then(s.n)],
    up_up_up_n: o[up.then(s.up).maybe_then(s.n)],
    over_up_up_n: o[i.over.then(b.up).then(s.up).maybe_then(s.n)],
  }
}

///|
fn[V] line_all(
  i : Item,
  b : Box,
  s : Shelf,
  c : @m.Line[Item, V],
) -> Array[(String, @m.Expr[Item, V, Bool], Bool)] {
  let up = i.up.then(b.up)
  [
    ..of_itself({
      n: c[i.n],
      kind: c[i.kind],
      doc_text: c[i.doc_text],
      price: c[i.price],
      on: c[i.on],
      note: c[i.note],
    }),
    ..of_what_is_above({
      up_title: c[i.up.then(b.title)],
      up_n: c[i.up.then(b.n)],
      over_title: c[i.over.then(b.title)],
      over_n: c[i.over.then(b.n)],
      up_up_title: c[up.then(s.title)],
      up_up_n: c[up.then(s.n)],
      up_up_up_n: c[up.then(s.up).maybe_then(s.n)],
      over_up_up_n: c[i.over.then(b.up).then(s.up).maybe_then(s.n)],
    }),
  ]
}
