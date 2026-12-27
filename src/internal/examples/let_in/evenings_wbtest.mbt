// Evenings in rooms, given by members. Which of them somebody sees, and what of each, hangs on how he has come.

///|
priv enum Standing {
  In
  Out
}

///|
impl @m.Choice for Standing with fn text(self) {
  match self {
    In => "in"
    Out => "out"
  }
}

///|
impl @m.State for Standing with fn next(self) {
  match self {
    In => [Out]
    Out => [In]
  }
}

///|
priv enum Order_ {
  ByNr
  ByTitle
}

///|
impl @m.Choice for Order_ with fn text(self) {
  match self {
    ByNr => "nr"
    ByTitle => "title"
  }
}

///|
fn plain(most : Int32) -> @m.Type[String] {
  @m.not_personal(@m.text(least=0, most~))
}

///|
priv struct Member {
  nick : @m.Field[Member, String, @m.Mutable]
  standing : @m.Field[Member, Standing, @m.Staged]
}

///|
let member_pen : @m.Pen[Member] = @m.pen(@m.name("Member"), c => {
  nick: c.mutable("nick", plain(20)),
  standing: c.state("standing", all=[In, Out], born=[In]),
})

///|
let person : @m.Entity[Member] = member_pen.entity()

///|
priv struct Room {
  title : @m.Field[Room, String, @m.Mutable]
  open : @m.Field[Room, Bool, @m.Mutable]
}

///|
let room_pen : @m.Pen[Room] = @m.pen(@m.name("Room"), c => {
  title: c.mutable("title", plain(20)),
  open: c.mutable("open", @m.bool),
})

///|
let room : @m.Entity[Room] = room_pen.entity()

///|
/// A person who looks after a room.
priv struct Keeper {
  room : @m.Field[Keeper, @m.Id[Room], @m.Link]
  person : @m.Field[Keeper, @m.Id[Member], @m.Link]
}

///|
let keeper_pen : @m.Pen[Keeper] = @m.pen(@m.name("Keeper"), c => {
  room: c.refers("room_id", room.name),
  person: c.refers("member_id", person.name),
})

///|
let keeper : @m.Entity[Keeper] = keeper_pen.entity()

///|
priv struct Evening {
  room : @m.Field[Evening, @m.Id[Room], @m.Link]
  giver : @m.Field[Evening, @m.Id[Member], @m.Link]
  title : @m.Field[Evening, String, @m.Mutable]
  nr : @m.Field[Evening, Int64, @m.Mutable]
  fee : @m.Field[Evening, Int64, @m.Mutable]
  code : @m.Field[Evening, String, @m.Fixed]
}

///|
let evening_pen : @m.Pen[Evening] = @m.pen(@m.name("Evening"), c => {
  room: c.refers("room_id", room.name),
  giver: c.refers("giver_id", person.name),
  title: c.mutable("title", plain(20)),
  nr: c.mutable("nr", @m.int),
  fee: c.mutable("fee", @m.int),
  code: c.col("code", plain(20)),
})

///|
let evening : @m.Entity[Evening] = evening_pen.entity()

///|
/// Somebody who wants to hear nothing of somebody else, nor be heard of by them.
priv struct Shuts {
  who : @m.Field[Shuts, @m.Id[Member], @m.Link]
  whom : @m.Field[Shuts, @m.Id[Member], @m.Link]
}

///|
let shuts_pen : @m.Pen[Shuts] = @m.pen(@m.name("Shuts"), c => {
  who: c.refers("who_id", person.name),
  whom: c.refers("whom_id", person.name),
})

///|
let shuts : @m.Entity[Shuts] = shuts_pen.entity()

///|
let left : @m.Refusal = @m.refusal("left")

///|
let second_missing : @m.Refusal = @m.refusal("second_missing")

///|
let second : @m.Claim[Bool] = @m.claim("second", @m.bool)

///|
let invited : @m.Claim[String] = @m.claim("invited", plain(20))

///|
let as_member : @m.Who[Member] = @m.callers("member", of=person, live=me => {
  [(me[person.f.standing].among([In]), left)]
})

///|
let as_sure : @m.Who[Member] = as_member.only(
  "sure",
  me => me.claim(second).known(x => x, if_none=false),
  or_refuse=second_missing,
)

///|
let as_keeper : @m.Who[Keeper] = @m.acting(
  "keeper",
  of=keeper,
  through=keeper.f.person,
  as_=as_member,
  live=_ => [],
)

///|
let the_press : @m.Who[@m.Outside] = @m.outside("press")

///|
let room_open : @m.Grant[Room] = @m.grant(
  "room_open",
  of=room,
  to=@m.anyone,
  allows=(r, _) => r[room.f.open].equals(@m.lit(true)),
  shows=r => [r.title.see()],
)

///|
let room_kept : @m.Grant[Room] = @m.grant(
  "room_kept",
  of=room,
  to=as_keeper,
  allows=(r, me) => r.id().equals(me[keeper.f.room]),
  shows=r => [r.title.see()],
)

///|
/// Whoever sees the room sees what is given in it.
let by_room : @m.Grant[Evening] = @m.grant(
  "by_room",
  of=evening,
  to=@m.anyone,
  allows=(x, _) => x.visible_at(evening.f.room, [room_open, room_kept]),
  shows=x => {
    [
      x.title.see(),
      x.nr.see(),
      x.giver.see(),
      x.room.see(),
      x.room.then(room.f.title).see(),
    ]
  },
)

///|
let by_giver : @m.Grant[Evening] = @m.grant(
  "by_giver",
  of=evening,
  to=as_member,
  allows=(x, me) => x[evening.f.giver].equals(me.id()),
  shows=x => {
    [
      x.title.see(),
      x.nr.see(),
      x.giver.see(),
      x.room.see(),
      x.room.then(room.f.title).see(),
      x.fee.see(),
    ]
  },
)

///|
/// Whoever wants to hear nothing of the caller.
let shut_out : @m.Grant[Shuts] = @m.grant(
  "shut_out",
  of=shuts,
  to=as_member,
  allows=(s, me) => s[shuts.f.whom].equals(me.id()),
  shows=_ => [],
).only_to_exclude()

///|
priv struct Asked {
  room : @m.Field[Asked, @m.Id[Room]?, @m.Given]
  above : @m.Field[Asked, Int64?, @m.Given]
  by : @m.Field[Asked, Order_, @m.Given]
  id : @m.Field[Asked, @m.Id[Evening], @m.Shown]
  title : @m.Field[Asked, String, @m.Shown]
  fee : @m.Field[Asked, @m.Visible[Int64], @m.Shown]
  where_ : @m.Field[Asked, String, @m.Shown]
}

///|
let evenings : @m.Query[Asked] = @m.query(
  "evenings",
  of=evening,
  under=[by_room, by_giver],
  at_most=3,
  q => {
    room: q.arg_id_opt("room", room.name, visible_by=[room_open]),
    above: q.arg("above", @m.opt(@m.int)),
    by: q.arg("by", @m.one_of([ByNr, ByTitle])),
    id: q.id(),
    title: q.shows("title", evening.f.title),
    fee: q.shows_if_visible("fee", evening.f.fee),
    where_: q.shows("where", evening.f.room.then(room.f.title)),
  },
  where_=(x, q, f) => {
    x
    .has_visible([shut_out], s => s[shuts.f.who].equals(x[evening.f.giver]))
    .negate() &
    q.if_given(f.room, r => x[evening.f.room].equals(r)) &
    q.if_given(f.above, n => x[evening.f.nr].more(n))
  },
  order=(x, q, f) => {
    q.choose(f.by, all=[ByNr, ByTitle], by => {
      match by {
        ByNr => [x[evening.f.nr].desc()]
        ByTitle => [x[evening.f.title].asc()]
      }
    })
  },
)

///|
priv struct Dear {
  least : @m.Field[Dear, Int64, @m.Given]
  title : @m.Field[Dear, String, @m.Shown]
}

///|
/// By what each costs, and one of which he is not told counts as 50.
let dear : @m.Query[Dear] = @m.query(
  "dear",
  of=evening,
  under=[by_room, by_giver],
  at_most=10,
  q => {
    least: q.arg("least", @m.int),
    title: q.shows("title", evening.f.title),
  },
  where_=(x, q, f) => {
    x.visible_or(evening.f.fee, hidden=@m.lit(50L)).at_least(q[f.least])
  },
  order=(x, _, _) => {
    @m.sorted([x.visible_or(evening.f.fee, hidden=@m.lit(50L)).asc()])
  },
)

///|
priv struct Coded {
  code : @m.Field[Coded, String, @m.Given]
  title : @m.Field[Coded, String, @m.Shown]
}

///|
let by_code : @m.Query[Coded] = @m.query(
  "by_code",
  of=evening,
  under=[
    @m.grant(
      "has_the_code",
      of=evening,
      to=@m.anyone,
      allows=(_, _) => @m.lit(true),
      shows=x => [x.title.see(), x.code.see()],
      only_by=x => [x.code.see()],
    ),
  ],
  at_most=10,
  q => {
    code: q.arg("code", plain(20)),
    title: q.shows("title", evening.f.title),
  },
  where_=(x, q, f) => x[evening.f.code].equals(q[f.code]),
)

///|
priv struct Titles {
  title : @m.Field[Titles, String, @m.Shown]
}

///|
/// Everything there is, for this kind of caller alone.
fn[U] all_for(
  name : String,
  who : @m.Who[U],
  allows : (@m.Line[Evening, @m.Reader], @m.Me[@m.Reader, U]) -> @m.Expr[
    Evening,
    @m.Reader,
    Bool,
  ],
) -> @m.Query[Titles] {
  @m.query(
    name,
    of=evening,
    under=[
      @m.grant("\{name}_may", of=evening, to=who, allows~, shows=x => {
        [x.title.see()]
      }),
    ],
    at_most=10,
    q => { title: q.shows("title", evening.f.title), },
    order=(x, _, _) => @m.sorted([x[evening.f.title].asc()]),
  )
}

///|
let for_the_press : @m.Query[Titles] = all_for("for_the_press", the_press, (
  _,
  _,
) => @m.lit(true))

///|
let for_the_sure : @m.Query[Titles] = all_for("for_the_sure", as_sure, (_, _) => {
  @m.lit(true)
})

///|
let for_the_invited : @m.Query[Titles] = all_for("for_the_invited", @m.anyone, (
  x,
  me,
) => me.claim(invited).known(c => x[evening.f.code].equals(c), if_none=false))

///|
let how_many : @m.Query[Unit] = @m.query(
  "how_many",
  of=evening,
  under=[
    @m.grant(
      "only_counted",
      of=evening,
      to=@m.anyone,
      allows=(_, _) => @m.lit(true),
      shows=_ => [],
    ),
  ],
  at_most=1,
  _ => (),
)

///|
priv struct Again {
  these : @m.Field[Again, Array[@m.Id[Evening]], @m.Given]
  room : @m.Field[Again, @m.Id[Room], @m.Given]
  id : @m.Field[Again, @m.Id[Evening], @m.Shown]
}

///|
/// Fetched once more. A room or an evening that he does not see is told from one with nothing in it.
fn once_more(name : String, checked~ : Bool) -> @m.Query[Again] {
  @m.query(
    name,
    of=evening,
    under=[by_room, by_giver],
    at_most=10,
    q => {
      these: if checked {
        q.arg_ids("these", evening.name, visible_by=[by_room])
      } else {
        q.arg_ids("these", evening.name)
      },
      room: if checked {
        q.arg_id("room", room.name, visible_by=[room_open])
      } else {
        q.arg_id("room", room.name)
      },
      id: q.id(),
    },
    where_=(x, q, f) => {
      x.id().in_list(q[f.these]) & x[evening.f.room].equals(q[f.room])
    },
    order=(x, _, _) => @m.sorted([x[evening.f.title].asc()]),
  )
}

///|
let once_more_checked : @m.Query[Again] = once_more(
  "once_more_checked",
  checked=true,
)

///|
let once_more_unchecked : @m.Query[Again] = once_more(
  "once_more_unchecked",
  checked=false,
)

///|
priv struct OneRoom {
  room : @m.Field[OneRoom, @m.Id[Room]?, @m.Given]
  id : @m.Field[OneRoom, @m.Id[Evening], @m.Shown]
}

///|
/// The same as `evenings` asks of a room, and nobody looks whether he sees it.
let of_a_room_unchecked : @m.Query[OneRoom] = @m.query(
  "of_a_room_unchecked",
  of=evening,
  under=[by_room, by_giver],
  at_most=10,
  q => { room: q.arg_id_opt("room", room.name), id: q.id(), },
  where_=(x, q, f) => q.if_given(f.room, r => x[evening.f.room].equals(r)),
)

///|
priv struct Rooms {
  least : @m.Field[Rooms, Int64, @m.Given]
  title : @m.Field[Rooms, String, @m.Shown]
}

///|
/// The rooms in which he sees so many evenings, those with the most first.
let rooms : @m.Query[Rooms] = @m.query(
  "rooms",
  of=room,
  under=[room_open, room_kept],
  at_most=10,
  q => { least: q.arg("least", @m.int), title: q.shows("title", room.f.title), },
  where_=(r, q, f) => {
    r
    .count_visible([by_room, by_giver], x => x[evening.f.room].equals(r.id()))
    .at_least(q[f.least])
  },
  order=(r, _, _) => {
    @m.sorted([
      r
      .count_visible([by_room, by_giver], x => x[evening.f.room].equals(r.id()))
      .desc(),
    ])
  },
)

///|
let house : @m.Module = @m.module_("house", [
  person.part(),
  room.part(),
  keeper.part(),
  evening.part(),
  shuts.part(),
  evenings.part(),
  dear.part(),
  by_code.part(),
  for_the_press.part(),
  for_the_sure.part(),
  for_the_invited.part(),
  how_many.part(),
  once_more_checked.part(),
  once_more_unchecked.part(),
  of_a_room_unchecked.part(),
  rooms.part(),
])

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
/// On both databases, each time new. PostgreSQL only where the address of one is given.
async fn on_each(
  name : String,
  modules : Array[@m.Module],
  f : async (@trial.Trial) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(modules, store~, starts_at=start, numbered=true)
    f(t)
    t.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
fn told_of(error : Error) -> String {
  match error {
    @app.Rejected(found) => found.map(f => "\{f}").join("\n")
    @app.Broken(why) => "broken: \{why}"
    @m.Refused(code~, about=Some(a)) => "\{code}: \{a.field} \{a.rule}"
    @m.Refused(code~, ..) => code
    @m.BadValue(why) => "bad: \{why}"
    error => "\{error}"
  }
}

///|
/// What it came to, or what it was refused with.
async fn[T] came_to(f : async () -> T) -> String {
  ignore(f()) catch {
    error => return told_of(error)
  }
  "done"
}

///|
/// Ann gives an evening in the hall, which is open, and one in the attic, which is not; Ben two in the hall; Cat
/// looks after the attic; Dan has left.
priv struct People {
  t : @trial.Trial
  ann : @m.Id[Member]
  ben : @m.Id[Member]
  cat : @m.Id[Member]
  dan : @m.Id[Member]
  hall : @m.Id[Room]
  attic : @m.Id[Room]
  keeps : @m.Id[Keeper]
  all : Map[String, @m.Id[Evening]]
}

///|
async fn People::come(t : @trial.Trial) -> People {
  let someone = async fn(nick : String, standing : Standing) {
    t.seed(person, [
      @trial.holds(person.f.nick, nick),
      @trial.holds(person.f.standing, standing),
    ])
  }
  let (ann, ben, cat, dan) = (
    someone("ann", In),
    someone("ben", In),
    someone("cat", In),
    someone("dan", Out),
  )
  let a_room = async fn(title : String, open : Bool) {
    t.seed(room, [
      @trial.holds(room.f.title, title),
      @trial.holds(room.f.open, open),
    ])
  }
  let (hall, attic) = (a_room("hall", true), a_room("attic", false))
  let keeps = t.seed(keeper, [
    @trial.holds(keeper.f.room, attic),
    @trial.holds(keeper.f.person, cat),
  ])
  let all = Map([])
  for
    one in [
      ("a", ann, hall, 1L, 10L),
      ("b", ben, hall, 3L, 20L),
      ("c", ann, attic, 2L, 90L),
      ("d", ben, hall, 4L, 30L),
    ] {
    let (title, giver, in_, nr, fee) = one
    all[title] = t.seed(evening, [
      @trial.holds(evening.f.room, in_),
      @trial.holds(evening.f.giver, giver),
      @trial.holds(evening.f.title, title),
      @trial.holds(evening.f.nr, nr),
      @trial.holds(evening.f.fee, fee),
      @trial.holds(evening.f.code, "code \{title}"),
    ])
  }
  { t, ann, ben, cat, dan, hall, attic, keeps, all, }
}

///|
fn People::by(self : People, id : @m.Id[Member]) -> @m.By[Member] raise {
  self.t.door().signed_in(as_member, id, until=start.plus(@m.days(1)))
}

///|
/// Their titles, in the order they come in, all pages of them.
async fn[U] People::titles(
  self : People,
  by : @m.By[U],
  order : Order_,
  room? : @m.Id[Room],
  above? : Int64,
) -> String {
  let out = []
  let mut after : @app.Cursor? = None
  while true {
    let page = self.t
      .app()
      .ask(
        evenings,
        by~,
        [
          evenings.f.room.to(room),
          evenings.f.above.to(above),
          evenings.f.by.to(order),
        ],
        after?,
      )
    for row in page.rows {
      let fee = match row[evenings.f.fee] {
        Visible(n) => "\{n}"
        Hidden => "?"
      }
      out.push("\{row[evenings.f.title]} in \{row[evenings.f.where_]} \{fee}")
    }
    guard page.next is Some(next) else { break }
    after = Some(next)
  }
  out.join(", ")
}

///|
async fn[U] People::all_titles(
  self : People,
  query : @m.Query[Titles],
  by : @m.By[U],
) -> String {
  self.t.app().ask(query, by~, []).rows.map(r => r[query.f.title]).join("")
}

///|
async test "each sees the rows and the columns that the policies for him show, in the order he has chosen" {
  on_each("let_in_shows", [house], async fn(t) {
    let p = People::come(t)
    let (ann, ben) = (p.by(p.ann), p.by(p.ben))
    // Nobody signed in: what is in a room that is open, and what it costs is hidden.
    assert_eq(
      p.titles(@m.not_signed_in, ByNr),
      "d in hall ?, b in hall ?, a in hall ?",
    )
    // His own besides, wherever they are, and what those cost. There is more than a page.
    assert_eq(
      p.titles(ann, ByNr),
      "d in hall ?, b in hall ?, c in attic 90, a in hall 10",
    )
    assert_eq(
      p.titles(ann, ByTitle),
      "a in hall 10, b in hall ?, c in attic 90, d in hall ?",
    )
    // Whoever looks after a room sees it though it is shut, and what goes by the room.
    let cat = p.by(p.cat).acting(as_keeper, p.keeps)
    assert_eq(
      p.titles(cat, ByTitle),
      "a in hall ?, b in hall ?, c in attic ?, d in hall ?",
    )
    assert_eq(
      p.titles(p.by(p.cat), ByTitle),
      "a in hall ?, b in hall ?, d in hall ?",
    )
    // A condition that is not given is not asked, and one that is, is.
    assert_eq(p.titles(ann, ByTitle, above=2L), "b in hall ?, d in hall ?")
    assert_eq(p.titles(ann, ByTitle, room=p.hall, above=3L), "d in hall ?")
    // Ben will hear nothing of Ann: she does not see his, and he sees hers.
    ignore(
      t.seed(shuts, [
        @trial.holds(shuts.f.who, p.ben),
        @trial.holds(shuts.f.whom, p.ann),
      ]),
    )
    assert_eq(p.titles(ann, ByTitle), "a in hall 10, c in attic 90")
    assert_eq(p.titles(ben, ByTitle), "a in hall ?, b in hall 20, d in hall 30")
  })
}

///|
async test "what he may not see counts as what was said for it, and tells nothing" {
  on_each("let_in_or", [house], async fn(t) {
    let p = People::come(t)
    let costs = async fn(by : @m.By[Member], least : Int64) {
      t.app().ask(dear, by~, [dear.f.least.to(least)]).rows
      .map(r => r[dear.f.title])
      .join("")
    }
    // To Ann a is 10 and c is 90, and b and d are 50 like whatever she is not told: those two come as they were made.
    assert_eq(costs(p.by(p.ann), 0L), "abdc")
    assert_eq(costs(p.by(p.ann), 50L), "bdc")
    assert_eq(costs(p.by(p.ann), 51L), "c")
    assert_eq(costs(p.by(p.ben), 0L), "bda")
    assert_eq(costs(p.by(p.ben), 51L), "")
  })
}

///|
async test "whoever has the code is shown the row, and whoever may only count counts" {
  on_each("let_in_code", [house], async fn(t) {
    let p = People::come(t)
    let coded = async fn(code : String) {
      t.app().ask(by_code, by=@m.not_signed_in, [by_code.f.code.to(code)]).rows
      .map(r => r[by_code.f.title])
      .join("")
    }
    assert_eq(coded("code c"), "c")
    assert_eq(coded("code"), "")
    assert_eq(t.app().count(how_many, by=p.by(p.ann), []), 4)
    assert_eq(
      t
      .app()
      .count(evenings, by=@m.not_signed_in, [
        evenings.f.room.to(None),
        evenings.f.above.to(Some(1L)),
        evenings.f.by.to(ByNr),
      ]),
      2,
    )
  })
}

///|
async test "a row that he names and does not see is not found where that is said, and nothing comes where it is not" {
  on_each("let_in_named", [house], async fn(t) {
    let p = People::come(t)
    let ann = p.by(p.ann)
    let (a, c) = (p.all["a"], p.all["c"])
    let fetch = async fn(
      q : @m.Query[Again],
      these : Array[@m.Id[Evening]],
      room,
    ) {
      came_to(() => {
        let got = t
        .app()
        .ask(q, by=ann, [q.f.these.to(these), q.f.room.to(room)]).rows.map(r => {
          r[q.f.id]
        })
        assert_true(got == these.filter(id => (id == c) == (room == p.attic)))
      })
    }
    for q in [once_more_checked, once_more_unchecked] {
      assert_eq(fetch(q, [a], p.hall), "done")
      assert_eq(fetch(q, [], p.hall), "done")
    }
    // The attic is shut to her, and c, which is hers, is not among those that go by the room.
    assert_eq(fetch(once_more_unchecked, [c], p.attic), "done")
    assert_eq(fetch(once_more_unchecked, [a, c], p.hall), "done")
    assert_eq(fetch(once_more_checked, [], p.attic), "not_found")
    assert_eq(fetch(once_more_checked, [a, c], p.hall), "not_found")
    // The same of one that may be left out.
    assert_eq(came_to(() => p.titles(ann, ByNr, room=p.attic)), "not_found")
    let unchecked = of_a_room_unchecked
    let of_attic = t
    .app()
    .ask(unchecked, by=ann, [unchecked.f.room.to(Some(p.attic))]).rows.map(r => {
      r[unchecked.f.id]
    })
    assert_true(of_attic == [c])
    assert_eq(
      t.app().ask(unchecked, by=ann, [unchecked.f.room.to(None)]).rows.length(),
      4,
    )
  })
}

///|
async test "the rows of another table are counted that he sees there, and no others" {
  on_each("let_in_counted", [house], async fn(t) {
    let p = People::come(t)
    let seen = async fn(by, least : Int64) {
      t.app().ask(rooms, by~, [rooms.f.least.to(least)]).rows
      .map(r => r[rooms.f.title])
      .join(" ")
    }
    let cat = p.by(p.cat).acting(as_keeper, p.keeps)
    assert_eq(seen(cat, 1L), "hall attic")
    assert_eq(seen(cat, 2L), "hall")
    assert_eq(seen(cat, 4L), "")
    assert_eq(
      seen(p.by(p.cat).widen().acting(as_keeper, p.keeps), 1L),
      "hall attic",
    )
  })
}

///|
async test "each comes by the door that is for him, and brings what was found out of him" {
  on_each("let_in_doors", [house], async fn(t) {
    let p = People::come(t)
    let door = t.door()
    let until = start.plus(@m.minutes(5))
    // Another system, by its name.
    assert_eq(p.all_titles(for_the_press, door.outside(the_press)), "abcd")
    assert_eq(
      came_to(() => {
        p.all_titles(for_the_press, door.outside(@m.outside("radio")))
      }),
      "not_allowed",
    )
    assert_eq(
      came_to(() => p.all_titles(for_the_press, p.by(p.ann))),
      "not_allowed",
    )
    assert_eq(
      came_to(() => p.all_titles(for_the_press, door.system("press"))),
      "not_allowed",
    )
    // A claim is what the one who lets him in says of him.
    let signs = (id, claims : Array[@m.Claimed]) => {
      door.signed_in(as_member, id, until~, claims~)
    }
    assert_eq(
      p.all_titles(for_the_sure, signs(p.ann, [second.claimed(true)])),
      "abcd",
    )
    for claims in [[], [second.claimed(false)]] {
      assert_eq(
        came_to(() => p.all_titles(for_the_sure, signs(p.ann, claims))),
        "second_missing",
      )
    }
    // One who has left does not count, nor one whose time is over, nor nobody.
    assert_eq(
      came_to(() => {
        p.all_titles(for_the_sure, signs(p.dan, [second.claimed(true)]))
      }),
      "left",
    )
    assert_eq(
      came_to(() => p.all_titles(for_the_sure, @m.not_signed_in)),
      "sign_in_required",
    )
    // Not signed in, with a link that somebody gave him.
    let guest = door.visitor(until~, claims=[invited.claimed("code b")])
    assert_eq(p.all_titles(for_the_invited, guest), "b")
    assert_eq(p.all_titles(for_the_invited, @m.not_signed_in), "")
    assert_eq(
      came_to(() => p.all_titles(for_the_press, guest)),
      "sign_in_required",
    )
    // The same caller where anybody may come: he is still himself, and what is his is.
    assert_eq(
      p.titles(p.by(p.ann).widen(), ByTitle),
      p.titles(p.by(p.ann), ByTitle),
    )
    // Somebody else's row of a keeper is none of his.
    assert_eq(
      came_to(() => p.titles(p.by(p.ann).acting(as_keeper, p.keeps), ByNr)),
      "sign_in_required",
    )
    t.pass(@m.minutes(6))
    assert_eq(
      came_to(() => {
        p.all_titles(for_the_sure, signs(p.ann, [second.claimed(true)]))
      }),
      "sign_in_expired",
    )
    assert_eq(
      came_to(() => p.all_titles(for_the_invited, guest)),
      "sign_in_expired",
    )
  })
}

///|
async test "whoever came by the door of another application is let in nowhere" {
  on_each("let_in_other", [house], async fn(t) {
    let p = People::come(t)
    let other = @trial.Trial::open(
      [house],
      store=@app.sqlite(":memory:"),
      starts_at=start,
    )
    let theirs = other
      .door()
      .signed_in(as_member, p.ann, until=start.plus(@m.days(1)))
    let said = "broken: this caller came in by the door of another application"
    assert_eq(came_to(() => p.titles(theirs, ByNr)), said)
    assert_eq(came_to(() => p.titles(theirs.widen(), ByNr)), said)
    assert_eq(
      came_to(() => p.titles(theirs.acting(as_keeper, p.keeps), ByNr)),
      said,
    )
    assert_eq(
      came_to(() => p.all_titles(for_the_press, other.door().outside(the_press))),
      said,
    )
    assert_eq(came_to(() => p.titles(p.by(p.ann), ByNr)), "done")
    other.close()
  })
}
