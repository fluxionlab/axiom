// An office where guests come and go, and what whoever runs it calls: opened in service and not for a test, wherever
// that is not said otherwise.

///|
priv enum Here {
  Here
  Gone
}

///|
impl @m.Choice for Here with fn text(self) {
  match self {
    Here => "here"
    Gone => "gone"
  }
}

///|
impl @m.State for Here with fn next(self) {
  match self {
    Here => [Gone]
    Gone => []
  }
}

///|
priv enum Seat {
  Booked
  Waiting
}

///|
impl @m.Choice for Seat with fn text(self) {
  match self {
    Booked => "booked"
    Waiting => "waiting"
  }
}

///|
impl @m.State for Seat with fn next(self) {
  match self {
    Booked => []
    Waiting => [Booked]
  }
}

///|
priv struct Guest {
  name : @m.Field[Guest, @m.Personal[String], @m.Fixed]
  letters : @m.Field[Guest, @m.Personal[Int64], @m.Fixed]
  face : @m.Field[Guest, @m.Personal[@m.Blob?], @m.Mutable]
  /// Who has brought him.
  by : @m.Field[Guest, @m.Points[Guest]?, @m.Fixed]
  /// Whoever has it may be let in for him.
  code : @m.Field[Guest, @m.Secret[String], @m.Fixed]
  here : @m.Field[Guest, Here, @m.Staged]
}

///|
let guest_name : @m.Name[Guest] = @m.name("Guest")

///|
let guest_pen : @m.Pen[Guest] = @m.pen(guest_name, c => {
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=20)))),
  letters: c.held_by_itself(c.col("letters", @m.personal(@m.int))),
  face: c.held_by_itself(c.mutable("face", @m.personal(@m.opt(@m.blob)))),
  by: c.col("by", @m.opt(@m.points_to(guest_name))),
  code: c.col("code", @m.secret(plain(40))),
  here: c.erases(c.state("here", all=[Here, Gone], born=[Here]), on=[Gone]),
})

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
let no_longer : @m.Refusal = @m.refusal("no_longer")

///|
let as_guest : @m.Who[Guest] = @m.callers("guest", of=guest, live=me => {
  [(me[guest.f.here].among([Here]), no_longer)]
})

///|
let whoever_looks : @m.Grant[Guest] = @m.grant(
  "whoever_looks",
  of=guest,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=g => [g.here.see(), g.by.see()],
)

///|
fn[U] shows_all(
  name : String,
  to : @m.Who[U],
  allows : (@m.Line[Guest, @m.Reader], @m.Me[@m.Reader, U]) -> @m.Expr[
    Guest,
    @m.Reader,
    Bool,
  ],
) -> @m.Grant[Guest] {
  @m.grant(name, of=guest, to~, allows~, shows=g => {
    [g.here.see(), g.by.see(), g.face.see(), g.letters.see()]
  })
}

///|
let he_himself : @m.Grant[Guest] = shows_all("he_himself", as_guest, (g, me) => {
  g.id().equals(me.id())
})

///|
let the_office : @m.Grant[Guest] = shows_all("the_office", @m.system, (_, _) => {
  @m.lit(true)
})

///|
priv struct Faces {
  of_ : @m.Field[Faces, @m.Id[Guest], @m.Given]
  face : @m.Field[Faces, @m.Visible[@m.Personal[@m.Blob?]], @m.Shown]
  letters : @m.Field[Faces, @m.Visible[@m.Personal[Int64]], @m.Shown]
  here : @m.Field[Faces, Here, @m.Shown]
  by : @m.Field[Faces, @m.Points[Guest]?, @m.Shown]
}

///|
let faces : @m.Query[Faces] = @m.query(
  "faces",
  of=guest,
  under=[whoever_looks, he_himself, the_office],
  at_most=1,
  q => {
    of_: q.arg_id("of", guest.name),
    face: q.shows_if_visible("face", guest.f.face),
    letters: q.shows_if_visible("letters", guest.f.letters),
    here: q.shows("here", guest.f.here),
    by: q.shows("by", guest.f.by),
  },
  where_=(g, q, f) => g.id().equals(q[f.of_]),
)

///|
let has_gone : @m.Wait[Faces] = @m.wait("has_gone", on=faces, until=g => {
  g[faces.f.here].among([Gone])
})

///|
priv struct Joins {
  name : @m.Field[Joins, @m.Personal[String], @m.Told]
  pin : @m.Field[Joins, @m.Secret[String], @m.Told]
  by : @m.Field[Joins, @m.Id[Guest]?, @m.Told]
  code : @m.Field[Joins, @m.Secret[String], @m.Told]
  guests : @m.Appends[Joins, Guest]
  wrong : @m.Refuses[Joins]
}

///|
let joins : @m.Interaction[Joins, Unit, @m.System] = @m.interaction(
  "Joins",
  who=@m.system,
  outcome=@m.done(),
  i => {
    name: i.arg("name", @m.personal(@m.text(least=1, most=20))),
    pin: i.arg("pin", @m.secret(plain(20))),
    by: i.arg_id_opt("by", guest.name, @m.anyones()),
    code: i.arg("code", @m.secret(plain(40))),
    guests: i.appends(guest),
    wrong: i.refuses(@m.refusal("wrong_pin")),
  },
  decide=(ctx, a, i) => {
    guard a[i.pin].expose() == "12" else { raise ctx.refuse(i.wrong) }
    [
      guest_pen.row(i.guests, [
        guest.f.name.to(a[i.name]),
        guest.f.letters.to(a[i.name].inside(n => n.length().to_int64())),
        guest.f.face.to(@m.Personal::of(None)),
        guest.f.by.to(a[i.by].map(id => id.pointer())),
        guest.f.code.to(a[i.code]),
        guest.f.here.born(Here),
      ]),
    ]
  },
)

///|
priv struct Pictured {
  face : @m.Field[Pictured, @m.Blob, @m.Told]
}

///|
let pictured : @m.Interaction[Pictured, Unit, Guest] = @m.interaction(
  "Pictured",
  who=as_guest,
  outcome=@m.done(),
  i => { face: i.arg("face", @m.blob), },
)

///|
priv struct Fetched {
  code : @m.Field[Fetched, @m.Secret[String], @m.Told]
  who : @m.Field[Fetched, @m.Id[Guest], @m.Told]
}

///|
/// Whoever has the code of a guest takes him along, and need not say who he is himself.
let fetched : @m.Interaction[Fetched, Unit, @m.Anyone] = @m.interaction(
  "Fetched",
  who=@m.anyone,
  outcome=@m.done(),
  i => {
    let code = i.arg("code", @m.secret(plain(40)))
    { code, who: i.arg_id("who", guest.name, @m.by_code(guest.f.code, code)), }
  },
)

///|
fn[V] goes_away(g : @m.Host[Guest, V]) -> @m.Cases[Guest, V] {
  @m.always(
    guest_pen.apply(
      g.moves(guest.f.here, from=[Here], to=Gone, or_refuse=no_longer),
    ),
  )
}

///|
priv struct Leaves {
  who : @m.Field[Leaves, @m.Id[Guest], @m.Told]
}

///|
let leaves : @m.Interaction[Leaves, Unit, @m.System] = @m.interaction(
  "Leaves",
  who=@m.system,
  outcome=@m.done(),
  i => { who: i.arg_id("who", guest.name, @m.anyones()), },
)

///|
/// Something with a number of its own, booked by whoever is first.
priv struct Place {
  no : @m.Field[Place, Int64, @m.Fixed]
  guest : @m.Field[Place, @m.Id[Guest], @m.Stamped]
  at : @m.Field[Place, @m.Time, @m.Fixed]
  seat : @m.Field[Place, Seat, @m.Staged]
}

///|
let place_pen : @m.Pen[Place] = @m.pen(
  @m.name("Place"),
  c => {
    no: c.col("no", @m.int),
    guest: c.caller("guest_id", guest.name),
    at: c.col("at", @m.time),
    seat: c.state("seat", all=[Booked, Waiting], born=[Booked, Waiting]),
  },
  keys=p => [@m.key([p.no.col()], replays=true, or_refuse=@m.refusal("taken"))],
)

///|
let place : @m.Entity[Place] = place_pen.entity()

///|
priv struct Places {
  id : @m.Field[Places, @m.Id[Place], @m.Shown]
  no : @m.Field[Places, Int64, @m.Shown]
  at : @m.Field[Places, @m.Time, @m.Shown]
}

///|
let place_own : @m.Grant[Place] = @m.grant(
  "place_own",
  of=place,
  to=as_guest,
  allows=(p, me) => p[place.f.guest].equals(me.id()),
  shows=p => [p.no.see(), p.at.see(), p.seat.see()],
)

///|
let my_places : @m.Query[Places] = @m.query(
  "my_places",
  of=place,
  under=[place_own],
  at_most=2,
  q => {
    id: q.id(),
    no: q.shows("no", place.f.no),
    at: q.shows("at", place.f.at),
  },
  order=(p, _, _) => @m.sorted([p[place.f.no].asc()]),
)

///|
priv struct Seated {
  no : @m.Field[Seated, Int64, @m.Shown]
}

///|
let place_all : @m.Grant[Place] = @m.grant(
  "place_all",
  of=place,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=p => [p.no.see()],
)

///|
/// Where there is a seat already. `hidden`: what a place counts as of which he is not told.
fn seated(name : String, hidden~ : Seat) -> @m.Query[Seated] {
  @m.query(
    name,
    of=place,
    under=[place_own, place_all],
    at_most=10,
    q => { no: q.shows("no", place.f.no), },
    where_=(p, _, _) => {
      p.visible_or(place.f.seat, hidden=@m.named(hidden)).among([Booked])
    },
    order=(p, _, _) => @m.sorted([p[place.f.no].asc()]),
  )
}

///|
let seated_surely : @m.Query[Seated] = seated("seated_surely", hidden=Waiting)

///|
let seated_maybe : @m.Query[Seated] = seated("seated_maybe", hidden=Booked)

///|
priv struct Books {
  no : @m.Field[Books, Int64, @m.Told]
  places : @m.Appends[Books, Place]
}

///|
/// The first three are booked, and who comes after waits.
let books : @m.Interaction[Books, @m.OrNumber[Seat], Guest] = @m.interaction(
  "Books",
  who=as_guest,
  outcome=place.outcome_or_number(p => p.seat),
  i => { no: i.arg("no", @m.int), places: i.appends(place), },
  decide=(ctx, a, i) => {
    [
      place_pen.row(i.places, [
        place.f.no.to(a[i.no]),
        place.f.at.to(ctx.now()),
        place.f.seat.born(if a[i.no] <= 3L { Booked } else { Waiting }),
      ]),
    ]
  },
)

///|
priv struct Box {
  open : @m.Field[Box, Bool, @m.Mutable]
  most : @m.Field[Box, Int64, @m.Mutable]
}

///|
let box_pen : @m.Pen[Box] = @m.pen(@m.name("Box"), c => {
  open: c.mutable("open", @m.bool),
  most: c.mutable("most", @m.int),
})

///|
let box : @m.Entity[Box] = box_pen.entity()

///|
priv struct Letter {
  box : @m.Field[Letter, @m.Id[Box], @m.Link]
  nr : @m.Field[Letter, Int64, @m.Fixed]
  word : @m.Field[Letter, String, @m.Fixed]
}

///|
let letter_pen : @m.Pen[Letter] = @m.pen(@m.name("Letter"), c => {
  box: c.refers("box_id", box.name),
  nr: c.col("nr", @m.int),
  word: c.col("word", plain(20)),
})

///|
let letter : @m.Entity[Letter] = letter_pen.entity()

///|
let shut : @m.Refusal = @m.refusal("shut")

///|
priv struct Puts {
  boxes : @m.Appends[Puts, Box]
}

///|
let puts : @m.Interaction[Puts, Unit, @m.System] = @m.interaction(
  "Puts",
  who=@m.system,
  outcome=@m.done(),
  i => { boxes: i.appends(box), },
  decide=(_, _, i) => {
    [box_pen.row(i.boxes, [box.f.open.to(false), box.f.most.to(0L)])]
  },
)

///|
priv struct Opens {
  box : @m.Field[Opens, @m.Id[Box], @m.Told]
}

///|
let opens : @m.Interaction[Opens, Unit, @m.System] = @m.interaction(
  "Opens",
  who=@m.system,
  outcome=@m.done(),
  i => { box: i.arg_id("box", box.name, @m.anyones()), },
)

///|
priv struct Brings {
  box : @m.Field[Brings, @m.Id[Box], @m.Told]
  nr : @m.Field[Brings, Int64, @m.Told]
  word : @m.Field[Brings, String, @m.Told]
  sent_at : @m.Field[Brings, @m.Time, @m.Told]
}

///|
/// `alone`: when it was sent belongs to the message, and is another one when the letter is told of again.
fn brings(
  name : String,
  alone~ : Bool,
) -> @m.Interaction[Brings, Unit, @m.Outside] {
  let once : @m.OnceFor[Brings] = if alone {
    @m.reported(i => [i.nr.col()], sent_as=i => [i.sent_at.col()])
  } else {
    @m.reported(i => [i.nr.col()])
  }
  @m.interaction(
    name,
    who=the_press,
    outcome=@m.done(),
    i => {
      box: i.arg_id("box", box.name, @m.anyones()),
      nr: i.arg("nr", @m.int),
      word: i.arg("word", plain(20)),
      sent_at: i.arg("sent_at", @m.time, only_noted=true),
    },
    once~,
    needs=(i, _) => {
      [
        @m.need(
          box,
          e => @m.by_id(e[i.box]),
          (b, _) => b[box.f.open],
          or_refuse=shut,
        ),
      ]
    },
  )
}

///|
let brings_sent_as : @m.Interaction[Brings, Unit, @m.Outside] = brings(
  "BringsSentAs",
  alone=true,
)

///|
let brings_as_is : @m.Interaction[Brings, Unit, @m.Outside] = brings(
  "BringsAsIs",
  alone=false,
)

///|
fn brings_rules(
  i : Brings,
  _ : @m.Me[Brings, @m.Outside],
) -> Array[@m.Step[Brings]] {
  [
    @m.at(box, e => @m.by_id(e[i.box]), (b, e) => {
      @m.always(
        letter_pen.births(_ => {
          [
            letter.f.box.from(b.id()),
            letter.f.nr.from(e[i.nr]),
            letter.f.word.from(e[i.word]),
          ]
        }),
      )
    }),
  ]
}

///|
priv struct Letters {
  nr : @m.Field[Letters, Int64, @m.Shown]
  word : @m.Field[Letters, String, @m.Shown]
}

///|
let letters : @m.Query[Letters] = @m.query(
  "letters",
  of=letter,
  under=[
    @m.grant(
      "letters_all",
      of=letter,
      to=@m.system,
      allows=(_, _) => @m.lit(true),
      shows=l => [l.nr.see(), l.word.see()],
    ),
  ],
  at_most=10,
  q => { nr: q.shows("nr", letter.f.nr), word: q.shows("word", letter.f.word), },
  order=(l, _, _) => @m.sorted([l[letter.f.nr].asc()]),
)

///|
let most : @m.Setting[Int64] = @m.setting("most", @m.int)

///|
let told_key : @m.DigestKey = @m.digest_key("told")

///|
/// `step`: what opening a box adds to the setting. Two of these have the same tables and are not the same application.
fn office(step : Int64) -> Array[@m.Module] {
  [
    @m.module_(
      "office",
      [
        guest.part(),
        faces.part(),
        has_gone.part(),
        joins.part(),
        pictured.part(),
        leaves.part(),
        fetched.part(),
        place.part(),
        my_places.part(),
        seated_surely.part(),
        seated_maybe.part(),
        books.part(),
        box.part(),
        letter.part(),
        puts.part(),
        opens.part(),
        brings_sent_as.part(),
        brings_as_is.part(),
        letters.part(),
        most.part(),
        @m.unfinished_goes_to(@m.system).part(),
      ],
      wires=w => {
        w.when_asked(pictured, (i, me) => {
          [
            @m.at(guest, _ => @m.by_id(me.id()), (g, e) => {
              @m.always(
                guest_pen.apply(
                  g.set(guest.f.face, @m.some(e[i.face]).as_personal()),
                ),
              )
            }),
          ]
        })
        w.when_asked(leaves, (i, _) => {
          [@m.at(guest, e => @m.by_id(e[i.who]), (g, _) => goes_away(g))]
        })
        w.when_asked(fetched, (i, _) => {
          [@m.at(guest, e => @m.by_id(e[i.who]), (g, _) => goes_away(g))]
        })
        w.when_asked(opens, (i, _) => {
          [
            @m.at(box, e => @m.by_id(e[i.box]), (b, _) => {
              @m.always(
                box_pen.apply(b.set(box.f.open, @m.lit(true)), more=[
                  b.set(box.f.most, most.now() + @m.lit(step)),
                ]),
              )
            }),
          ]
        })
        w.when_asked(brings_sent_as, brings_rules)
        w.when_asked(brings_as_is, brings_rules)
      },
    ),
  ]
}

///|
priv struct Shelf {
  there : Map[String, Bytes]
}

///|
impl @app.BlobStore for Shelf with fn put(self, key, body) {
  self.there[key] = body
}

///|
impl @app.BlobStore for Shelf with fn get(self, key) {
  self.there.get(key)
}

///|
impl @app.BlobStore for Shelf with fn delete(self, key) {
  self.there.remove(key)
}

///|
fn a_shelf() -> &@app.BlobStore {
  let shelf : Shelf = { there: Map([]), }
  shelf
}

///|
/// An office in service. Its clock stands still.
priv struct Office {
  app : @app.App
  door : @m.Door
}

///|
async fn office_at(
  store : @app.Store,
  step~ : Int64 = 1L,
  post_commit~ : Array[@app.PostCommit] = [],
  take_back? : Bool,
) -> Office {
  let (app, door) = @app.App::open(
    office(step),
    store~,
    settings=[most.set_to(7L)],
    blobs=a_shelf(),
    clock=() => start,
    post_commit~,
    take_back?,
  )
  { app, door, }
}

///|
fn Office::clerk(self : Office) -> @m.By[@m.System] {
  self.door.system("the clerk")
}

///|
fn Office::by(self : Office, id : @m.Id[Guest]) -> @m.By[Guest] raise {
  self.door.signed_in(as_guest, id, until=start.plus(@m.days(1)))
}

///|
async fn Office::joined(
  self : Office,
  name : String,
  by? : @m.Id[Guest],
) -> @m.Id[Guest] {
  self.app
  .dispatch(joins, by=self.clerk(), [
    joins.f.name.to(@m.Personal::of(name)),
    joins.f.pin.to(@m.Secret::of("12")),
    joins.f.by.to(by),
    joins.f.code.to(@m.Secret::of("code of \{name}")),
  ])
  .born(guest)[0]
}

///|
async fn stores(name : String, f : async (@app.Store) -> Unit) -> Unit {
  f(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { f(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
async test "the content of a large object is handed over, or it is said why there is none" {
  stores("let_in_content", async fn(store) {
    let o = office_at(store)
    let (app, clerk) = (o.app, o.clerk())
    let ann = o.joined("Ann")
    let ben = o.joined("Ben", by=ann)
    let face = async fn(by, id) {
      app.content(faces, by~, [faces.f.of_.to(id)], faces.f.face)
    }
    assert_true(face(o.by(ann).widen(), ann) is NoContent)
    let file = app.put(by=o.by(ann), b"ann", media_type="image/png")
    // Handed in by another, it is none of his to give.
    assert_eq(
      came_to(() => {
        app.dispatch(pictured, by=o.by(ben), [pictured.f.face.to(file)])
      }),
      "bad_value: face handed_in",
    )
    ignore(app.dispatch(pictured, by=o.by(ann), [pictured.f.face.to(file)]))
    assert_true(face(o.by(ann).widen(), ann) is Bytes(b"ann"))
    assert_true(face(@m.not_signed_in, ann) is Hidden)
    assert_true(face(o.by(ben).widen(), ann) is Hidden)
    assert_true(face(clerk.widen(), ann) is Bytes(b"ann"))
    // How long a name is was taken from inside of it, and is personal like the name.
    let row = app.ask(faces, by=clerk, [faces.f.of_.to(ann)]).rows[0]
    guard row[faces.f.letters] is Visible(n) else { fail("not visible") }
    assert_true(n is Known(3L))
    ignore(app.dispatch(leaves, by=clerk, [leaves.f.who.to(ann)]))
    assert_true(face(clerk.widen(), ann) is Erased)
    assert_true(face(clerk.widen(), @m.Id::parse("nobody")) is NoRow)
    // Ben has none, and was brought by Ann, who is gone.
    let by = async fn(id) {
      app.ask(faces, by=clerk, [faces.f.of_.to(id)]).rows[0][faces.f.by]
    }
    assert_true(
      by(ben) == Some(ann.pointer()) && ann.pointer() != ben.pointer(),
    )
    assert_true(by(ann) is None)
    assert_true(face(clerk.widen(), ben) is NoContent)
    app.close()
  })
}

///|
async test "whoever comes second is told the state only where he may see the row" {
  stores("let_in_number", async fn(store) {
    let o = office_at(store)
    let (ann, ben) = (o.joined("Ann"), o.joined("Ben"))
    let book = async fn(who, no : Int64) {
      let done = o.app.dispatch(books, by=o.by(who), [books.f.no.to(no)])
      let state = match done.result {
        Told(seat) => @m.Choice::text(seat)
        OnlyNumber => "only its number"
      }
      "\{state}, \{if done.changed { "made" } else { "there" }}"
    }
    assert_eq(book(ann, 1L), "booked, made")
    assert_eq(book(ann, 9L), "waiting, made")
    assert_eq(book(ann, 1L), "booked, there")
    assert_eq(book(ann, 9L), "waiting, there")
    assert_eq(book(ben, 1L), "only its number, there")
    assert_eq(book(ben, 2L), "booked, made")
    let nos = async fn(q : @m.Query[Seated]) {
      o.app.ask(q, by=o.by(ann), []).rows.map(r => r[q.f.no])
    }
    assert_eq(nos(seated_surely), [1L])
    assert_eq(nos(seated_maybe), [1L, 2L])
    o.app.close()
  })
}

///|
async test "whoever has the code may name the row, and he who waits for it is told" {
  stores("let_in_fetched", async fn(store) {
    let o = office_at(store)
    let (ann, ben) = (o.joined("Ann"), o.joined("Ben"))
    let fetch = async fn(who, code) {
      came_to(() => {
        o.app.dispatch(fetched, by=@m.not_signed_in, [
          fetched.f.who.to(who),
          fetched.f.code.to(@m.Secret::of(code)),
        ])
      })
    }
    let waits = async fn(who, within_ms : Int64) {
      match
        o.app.wait(
          has_gone,
          by=@m.not_signed_in,
          [faces.f.of_.to(who)],
          within_ms~,
        ) {
        Ready(row) => "ready: \{@m.Choice::text(row[faces.f.here])}"
        NotYet(row) => "not yet: \{@m.Choice::text(row[faces.f.here])}"
        NotThere => "not there"
      }
    }
    assert_eq(fetch(ann, "code of Ben"), "not_found")
    assert_eq(waits(ann, 1L), "not yet: here")
    assert_eq(waits(@m.Id::parse("nobody"), 1L), "not there")
    assert_eq(fetch(ann, "code of Ann"), "done")
    assert_eq(waits(ann, 1L), "ready: gone")
    // He is told while he waits, long before the time is up.
    @async.with_task_group(async fn(group) {
      group.spawn_bg(async fn() {
        @async.sleep(200)
        assert_eq(fetch(ben, "code of Ben"), "done")
      })
      assert_eq(waits(ben, 60_000L), "ready: gone")
    })
    o.app.close()
  })
}

///|
async test "a page can be smaller than the query says and not larger, and goes on where the one before has ended" {
  stores("let_in_pages", async fn(store) {
    let o = office_at(store)
    let app = o.app
    let ann = o.by(o.joined("Ann"))
    for no in [1L, 2L, 3L] {
      ignore(app.dispatch(books, by=ann, [books.f.no.to(no)]))
    }
    let nos = (page : @app.Page[Places]) => {
      page.rows.map(r => r[my_places.f.no])
    }
    let page = app.ask(my_places, by=ann, [])
    assert_eq(nos(page), [1L, 2L])
    let last = app.ask(my_places, by=ann, [], after=page.next.unwrap())
    assert_eq(nos(last), [3L])
    assert_true(last.next is None)
    let first = app.ask(my_places, by=ann, [], at_most=1)
    assert_eq(nos(first), [1L])
    let second = app.ask(
      my_places,
      by=ann,
      [],
      after=@app.Cursor::parse(first.next.unwrap().text),
      at_most=1,
    )
    assert_eq(nos(second), [2L])
    let more = came_to(() => app.ask(my_places, by=ann, [], at_most=3))
    assert_true(more.has_prefix("broken: "), msg=more)
    assert_eq(
      came_to(() => {
        app.ask(my_places, by=ann, [], after=@app.Cursor::parse("nowhere"))
      }),
      "stale_cursor",
    )
    assert_eq(app.count(my_places, by=ann, []), 3)
    // The moment is that of the clock the application was given.
    assert_true(
      page.rows.iter().all(r => r[my_places.f.at] == start) catch {
        _ => false
      },
    )
    app.close()
    let over = came_to(() => app.ask(my_places, by=ann, []))
    assert_true(over.has_prefix("broken: "), msg=over)
  })
}

///|
async test "what comes as JSON is what was declared, or is refused by the name of the item" {
  stores("let_in_json", async fn(store) {
    let o = office_at(store)
    let join = async fn(told : Json) {
      came_to(() => {
        let id = o.app
          .dispatch(joins, by=o.clerk(), joins.decode(told))
          .born(guest)[0]
        let row = o.app.ask(faces, by=o.clerk(), [faces.f.of_.to(id)]).rows[0]
        guard row[faces.f.letters] is Visible(n) else { fail("not visible") }
        assert_true(n is Known(5L))
      })
    }
    assert_eq(join({ "name": "Bruno", "pin": "12", "code": "c" }), "done")
    assert_eq(
      join({ "name": "Bruno", "pin": "12", "code": "c", "by": null }),
      "done",
    )
    assert_eq(join({ "name": "Bruno", "pin": "13", "code": "c" }), "wrong_pin")
    assert_eq(
      join({ "name": "Bruno", "pin": "12", "code": "c", "by": "nobody" }),
      "not_found",
    )
    assert_true(
      join({ "name": "Bruno", "code": "c" }).has_prefix("bad_value: pin"),
    )
    assert_true(
      join({ "name": 5, "pin": "12", "code": "c" }).has_prefix(
        "bad_value: name",
      ),
    )
    assert_true(
      join({ "name": "Bruno", "pin": "12", "code": "c", "age": 5 }).has_prefix(
        "bad_value: age",
      ),
    )
    o.app.close()
  })
}

///|
async fn Office::box(self : Office) -> @m.Id[Box] {
  self.app.dispatch(puts, by=self.clerk(), []).born(box)[0]
}

///|
async fn Office::brought(
  self : Office,
  how : @m.Interaction[Brings, Unit, @m.Outside],
  box : @m.Id[Box],
  nr : Int64,
  word : String,
  sent_at : Int64,
) -> String {
  try {
    let done = self.app.dispatch(how, by=self.door.outside(the_press), [
      how.f.box.to(box),
      how.f.nr.to(nr),
      how.f.word.to(word),
      how.f.sent_at.to(@m.at_ms(sent_at)),
    ])
    if done.replayed {
      "known"
    } else {
      "done"
    }
  } catch {
    error => told_of(error)
  }
}

///|
async fn Office::read(self : Office) -> String {
  self.app.ask(letters, by=self.clerk(), []).rows
  .map(r => "\{r[letters.f.nr]} \{r[letters.f.word]}")
  .join(", ")
}

///|
async test "told of again, only what belongs to the message alone may be another one" {
  stores("let_in_sent_as", async fn(store) {
    let o = office_at(store)
    let box = o.box()
    ignore(o.app.dispatch(opens, by=o.clerk(), [opens.f.box.to(box)]))
    assert_eq(o.brought(brings_sent_as, box, 1L, "hi", 10L), "done")
    assert_eq(o.brought(brings_sent_as, box, 1L, "hi", 11L), "known")
    assert_eq(o.brought(brings_as_is, box, 2L, "ho", 10L), "done")
    assert_eq(o.brought(brings_as_is, box, 2L, "ho", 10L), "known")
    assert_eq(o.app.unfinished(by=o.clerk()).length(), 0)
    // Any other item has to be the same, and the moment too where nobody has said so.
    let said = [
      o.brought(brings_sent_as, box, 1L, "he", 11L),
      o.brought(brings_as_is, box, 2L, "ho", 11L),
    ]
    assert_true(
      said.iter().all(s => s != "known" && s != "done"),
      msg=said.join(", "),
    )
    let left = o.app.unfinished(by=o.clerk()).map(one => one.at)
    left.sort()
    assert_eq(left, ["BringsAsIs", "BringsSentAs"])
    assert_eq(o.read(), "1 hi, 2 ho")
    o.app.close()
  })
}

///|
async test "what came to nothing is tried again or closed, by whom it goes to and by nobody else" {
  stores("let_in_leftover", async fn(store) {
    let o = office_at(store)
    let app = o.app
    let (one, two) = (o.box(), o.box())
    let clerk = o.clerk()
    assert_eq(o.brought(brings_sent_as, one, 1L, "a", 1L), "shut")
    assert_eq(o.brought(brings_sent_as, two, 2L, "b", 1L), "shut")
    // A guest, who is let in and has nothing to do with it.
    let nobody = o.by(o.joined("Ann"))
    assert_eq(came_to(() => app.unfinished(by=nobody)), "not_allowed")
    let left = app.unfinished(by=clerk)
    assert_eq(left.map(l => (l.at, l.why)), [
      ("BringsSentAs", "shut"),
      ("BringsSentAs", "shut"),
    ])
    assert_true(left.iter().all(l => l.since == start))
    assert_eq(came_to(() => app.try_again(by=nobody, left[0])), "not_allowed")
    assert_eq(
      came_to(() => app.close_leftover(by=nobody, left[0])),
      "not_allowed",
    )
    assert_eq(came_to(() => app.try_again(by=clerk, left[0])), "shut")
    assert_eq(app.unfinished(by=clerk).length(), 2)
    ignore(app.dispatch(opens, by=clerk, [opens.f.box.to(one)]))
    ignore(app.dispatch(opens, by=clerk, [opens.f.box.to(two)]))
    app.try_again(by=clerk, left[0])
    app.close_leftover(by=clerk, left[1])
    assert_eq(app.unfinished(by=clerk).length(), 0)
    assert_eq(o.read().length(), 3)
    app.close()
  })
}

///|
async test "what is told after the commit is told once it is done, and changes nothing where it fails" {
  stores("let_in_told", async fn(store) {
    let heard = []
    let o = office_at(store, post_commit=[
      @app.post_commit("fails", async fn(what) {
        ignore(what.changes())
        fail("it is out of order")
      }),
      @app.post_commit("hears", async fn(what) {
        let of_ = what.changes().map(c => "\{c.entity} \{c.what}")
        heard.push("\{what.what} by \{what.who}: \{of_.join(", ")}")
      }),
    ])
    let box = o.box()
    ignore(o.app.dispatch(opens, by=o.clerk(), [opens.f.box.to(box)]))
    // Nothing was done, so nobody is told.
    let none = @m.Id::parse("none")
    assert_eq(
      came_to(() => o.app.dispatch(opens, by=o.clerk(), [opens.f.box.to(none)])),
      "not_found",
    )
    assert_eq(heard, [
      "Puts by system the clerk: Box born", "Opens by system the clerk: Box changed",
    ])
    assert_eq(o.brought(brings_as_is, box, 1L, "a", 1L), "done")
    assert_eq(o.read(), "1 a")
    o.app.close()
  })
}

///|
async test "several things are done by the time that was given for them, or none is" {
  stores("let_in_within", async fn(store) {
    let o = office_at(store)
    let clerk = o.clerk()
    let ann = o.joined("Ann")
    let gone = [leaves.f.who.to(ann)]
    let puts_two = async fn(within, pause : Int32) {
      came_to(() => {
        o.app.transaction(by=clerk, within~, async fn(tx) {
          let box = tx.dispatch(puts, []).born(box)[0]
          ignore(tx.dispatch(opens, [opens.f.box.to(box)]))
          @async.sleep(pause)
          // It is asked as of now, with what this one has done.
          ignore(tx.dispatch(leaves, gone))
          let she = tx.ask(faces, [faces.f.of_.to(ann)]).rows[0]
          assert_true(she[faces.f.here] is Gone)
          box
        })
      })
    }
    let late = puts_two(@m.seconds(1L), 3000)
    assert_true(late != "done", msg=late)
    let she = o.app.ask(faces, by=clerk, [faces.f.of_.to(ann)]).rows[0]
    assert_true(she[faces.f.here] is Here)
    assert_eq(puts_two(@m.minutes(1), 0), "done")
    // What another system reports has no place in one.
    let brings_in = came_to(() => {
      o.app.transaction(by=o.door.outside(the_press), within=@m.minutes(1), async fn(
        tx,
      ) {
        ignore(tx.dispatch(brings_as_is, []))
      })
    })
    assert_true(
      brings_in.contains("is reported by another system"),
      msg=brings_in,
    )
    o.app.close()
  })
}

///|
/// Of the same name as the one the office is opened with, and declared otherwise.
let leaves_quietly : @m.Interaction[Leaves, Unit, @m.System] = @m.interaction(
  "Leaves",
  who=@m.system,
  outcome=@m.done(),
  i => { who: i.arg_id("whoever", guest.name, @m.anyones()), },
)

///|
async test "what was declared otherwise is not what it was opened with, though it has the same name" {
  stores("let_in_same_name", async fn(store) {
    let o = office_at(store)
    let ann = o.joined("Ann")
    let go = async fn(by_which : @m.Interaction[Leaves, Unit, @m.System]) {
      came_to(() => {
        o.app.dispatch(by_which, by=o.clerk(), [by_which.f.who.to(ann)])
      })
    }
    assert_eq(
      go(leaves_quietly),
      "broken: Leaves is not among the interactions the application was opened with",
    )
    assert_eq(go(leaves), "done")
    o.app.close()
  })
}

///|
async test "an application is given what it asks for, no less and no more" {
  let opened = async fn(
    settings : Array[@m.SetTo],
    blobs : &@app.BlobStore?,
    keys : Array[(@m.DigestKey, Bytes)],
    store : @app.Store,
  ) {
    came_to(() => {
      let (app, _) = @app.App::open(
        office(1L),
        store~,
        settings~,
        blobs?,
        digest_keys=keys,
      )
      app.close()
    })
  }
  stores("let_in_given", async fn(store) {
    let (seven, shelf) = (most.set_to(7L), Some(a_shelf()))
    let said = "open App::open:"
    let wrong = [
      opened([], shelf, [], store),
      opened([seven, seven], shelf, [], store),
      opened([seven, @m.setting("least", @m.int).set_to(1L)], shelf, [], store),
      opened([seven], None, [], store),
      opened([seven], shelf, [(told_key, b"0123456789abcdef")], store),
      opened(
        [seven],
        shelf,
        [(told_key, b"0123456789abcdef"), (told_key, b"0123456789abcdef")],
        store,
      ),
    ]
    assert_eq(wrong, [
      "\{said} not given: setting most",
      "\{said} the setting most is given twice",
      "\{said} no such setting: least",
      "\{said} there are large objects, and nowhere to keep them (blobs=)",
      "\{said} no such digest key: told",
      "\{said} the digest key told is given twice",
    ])
    assert_eq(opened([seven], shelf, [], store), "done")
  })
}

///|
priv struct Seal {
  mark : @m.Field[Seal, String, @m.Fixed]
}

///|
priv struct Seals {
  word : @m.Field[Seals, @m.Secret[String], @m.Told]
  marks : @m.Digests[Seals]
  seals : @m.Appends[Seals, Seal]
}

///|
/// Of a word only what the key makes of it is kept.
fn sealing() -> (
  Array[@m.Module],
  @m.Interaction[Seals, Unit, @m.System],
  @m.Query[Marks],
) {
  let pen : @m.Pen[Seal] = @m.pen(@m.name("Seal"), c => {
    mark: c.col("mark", plain(200)),
  })
  let seal = pen.entity()
  let seals : @m.Interaction[Seals, Unit, @m.System] = @m.interaction(
    "Seals",
    who=@m.system,
    outcome=@m.done(),
    i => {
      word: i.arg("word", @m.secret(plain(20))),
      marks: i.digests(told_key),
      seals: i.appends(seal),
    },
    decide=(ctx, a, i) => {
      [pen.row(i.seals, [seal.f.mark.to(ctx.digest(i.marks, a[i.word]))])]
    },
  )
  let marks : @m.Query[Marks] = @m.query(
    "marks",
    of=seal,
    under=[
      @m.grant(
        "marks_all",
        of=seal,
        to=@m.system,
        allows=(_, _) => @m.lit(true),
        shows=s => [s.mark.see()],
      ),
    ],
    at_most=10,
    q => { mark: q.shows("mark", seal.f.mark), },
  )
  let together = @m.module_("seals", [seal.part(), seals.part(), marks.part()])
  ([together], seals, marks)
}

///|
priv struct Marks {
  mark : @m.Field[Marks, String, @m.Shown]
}

///|
/// On a database that is still there when the one that has opened it is closed.
async fn on_lasting(name : String, f : async (@app.Store) -> Unit) -> Unit {
  // Among what is built, so that no other checkout has the same.
  f(an_empty_file("_build/axiom_test_\{name}.db")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { f(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}

///|
async test "what a word is sealed with is a key that was given, and has to be the same the next time" {
  let (modules, seals, marks) = sealing()
  on_lasting("let_in_sealed", async fn(store) {
    let seal_with = async fn(
      keys : Array[(@m.DigestKey, Bytes)],
      word : String,
    ) {
      let (app, door) = @app.App::open(modules, store~, digest_keys=keys)
      let by = door.system("the clerk")
      ignore(app.dispatch(seals, by~, [seals.f.word.to(@m.Secret::of(word))]))
      let all = app.ask(marks, by~, []).rows.map(r => r[marks.f.mark])
      app.close()
      all
    }
    let key = b"0123456789abcdef0123456789abcdef"
    assert_eq(
      came_to(() => seal_with([], "a")),
      "open App::open: not given: digest key told",
    )
    assert_eq(seal_with([(told_key, key)], "a").length(), 1)
    ignore(seal_with([(told_key, key)], "b"))
    let all = seal_with([(told_key, key)], "a")
    assert_eq(all.length(), 3)
    let kinds : Map[String, Int32] = Map([])
    for one in all {
      assert_true(one != "a" && one != "b")
      kinds[one] = kinds.get(one).unwrap_or(0) + 1
    }
    assert_eq(kinds.length(), 2)
    let another = came_to(() => {
      seal_with([(told_key, b"another key, another key, another")], "a")
    })
    assert_true(another.has_prefix("open App::open: "), msg=another)
  })
}

///|
/// Nothing is in it: whatever an earlier run has left goes.
async fn an_empty_file(path : String) -> @app.Store {
  let under : &@driver.DatabaseDriver = @driver.SqliteDriver::open(path)
  ignore(under.execute("PRAGMA foreign_keys = OFF", []))
  for
    row in under.query(
      "SELECT \"name\" FROM \"sqlite_master\" WHERE \"type\" = 'table'",
      [],
    ) {
    if row.get_at(0) is Some(Text(name)) && !name.has_prefix("sqlite_") {
      ignore(under.execute("DROP TABLE \"\{name}\"", []))
    }
  }
  under.close()
  @app.sqlite(path)
}

///|
async test "one that was replaced does nothing any more, until it is said that it comes back" {
  on_lasting("let_in_back", async fn(store) {
    let old = office_at(store, step=1L)
    let box = old.box()
    let new = office_at(store, step=2L)
    let opens_by = async fn(o : Office) {
      came_to(() => o.app.dispatch(opens, by=o.clerk(), [opens.f.box.to(box)]))
    }
    let replaced = "broken: another version of the application has taken the database over (take_back=)"
    assert_eq(opens_by(old), replaced)
    assert_eq(opens_by(new), "done")
    old.app.close()
    // Opened as before it is still the one that was replaced.
    let still = came_to(async fn() {
      let still = office_at(store, step=1L)
      let said = opens_by(still)
      still.app.close()
      if said != "done" {
        fail(said)
      }
    })
    assert_true(still.contains("take_back="), msg=still)
    assert_eq(opens_by(new), "done")
    let back = office_at(store, step=1L, take_back=true)
    assert_eq(opens_by(back), "done")
    assert_eq(opens_by(new), replaced)
    back.app.close()
    new.app.close()
  })
}
