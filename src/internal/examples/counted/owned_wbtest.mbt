// What is somebody's by way of another row: each note is of whoever has the leaf it is on. Whose each of many is
// has to be found out where they are written, and once more before something made of them is sent again.

///|
struct Patron {
  name : @m.Field[Patron, @m.Personal[String], @m.Fixed]
  state : @m.Field[Patron, Phase, @m.Staged]
}

///|
let patron_pen : @m.Pen[Patron] = @m.pen(@m.name("Patron"), c => {
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=200)))),
  state: c.erases(c.state("state", all=[Open, Done, Ended], born=[Open]), on=[
    Done,
  ]),
})

///|
let patron : @m.Entity[Patron] = patron_pen.entity()

///|
struct Folio {
  owner : @m.Field[Folio, @m.Id[Patron], @m.Link]
}

///|
let folio_pen : @m.Pen[Folio] = @m.pen(@m.name("Folio"), c => {
  owner: c.refers("owner_id", patron.name),
})

///|
let folio : @m.Entity[Folio] = folio_pen.entity()

///|
/// It is sent out with what the last of its notes says, whoever wrote that.
struct Folder {
  said : @m.Field[Folder, String?, @m.Derived]
  state : @m.Field[Folder, PrintState, @m.Staged]
}

///|
let folder_pen : @m.Pen[Folder] = @m.pen(@m.name("Folder"), c => {
  said: c.derived("said", @m.opt(plain(1, 200))),
  state: c.state("state", all=[Asked, Unclear, Printed, Failed], born=[Asked]),
})

///|
let folder : @m.Entity[Folder] = folder_pen.entity()

///|
struct Note {
  folder : @m.Field[Note, @m.Id[Folder], @m.Link]
  folio : @m.Field[Note, @m.Id[Folio], @m.Link]
  nr : @m.Field[Note, Int64, @m.Fixed]
  body : @m.Field[Note, @m.Personal[String], @m.Fixed]
}

///|
let note_pen : @m.Pen[Note] = @m.pen(@m.name("Note"), c => {
  let on = c.refers("folio_id", folio.name)
  {
    folder: c.refers("folder_id", folder.name),
    folio: on,
    nr: c.col("nr", @m.int),
    body: c.held_by(
      c.col("body", @m.personal(@m.text(least=1, most=200))),
      on.then(folio.f.owner),
    ),
  }
})

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
/// As a note, but in no folder: nothing is worked out from it.
struct Scrap {
  folio : @m.Field[Scrap, @m.Id[Folio], @m.Link]
  body : @m.Field[Scrap, @m.Personal[String], @m.Fixed]
}

///|
let scrap_pen : @m.Pen[Scrap] = @m.pen(@m.name("Scrap"), c => {
  let on = c.refers("folio_id", folio.name)
  {
    folio: on,
    body: c.held_by(
      c.col("body", @m.personal(@m.text(least=1, most=200))),
      on.then(folio.f.owner),
    ),
  }
})

///|
let scrap : @m.Entity[Scrap] = scrap_pen.entity()

///|
let courier : @m.Process[Folder, Receipt] = folder_pen.process(
  "Courier",
  state=x => x.state,
  starts=[Asked],
  sends=x => [x[folder.f.said].sent("said")],
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { link: c.col("link", @m.text(least=1, most=200)), },
  completed=_ => [folder_goes(Printed)],
  failed=[
    @m.at(folder, _ => @m.own_row(), (x, _) => {
      @m.always(
        folder_pen.apply(
          x.moves(
            folder.f.state,
            from=[Asked, Unclear],
            to=Failed,
            or_refuse=over,
          ),
        ),
      )
    }),
  ],
  unknown=Unclear,
  look_up=@m.never_look_up(why="the courier keeps no books"),
  turned=@m.turned_only_recorded(why="somebody looks after the courier"),
)

///|
fn folder_goes(to : PrintState) -> @m.Step[@m.Answer[Folder, Receipt]] {
  @m.at(folder, _ => @m.own_row(), (x, _) => {
    @m.always(
      folder_pen.apply(
        x.moves(folder.f.state, from=[Asked, Unclear], to~, or_refuse=over),
      ),
    )
  })
}

///|
struct Opens {
  many : @m.Field[Opens, Int64, @m.Told]
  folders : @m.Appends[Opens, Folder]
  patrons : @m.Appends[Opens, Patron]
  folios : @m.Appends[Opens, Folio]
}

///|
/// A folder without a note, and so many folios, each of somebody else.
let opens : @m.Interaction[Opens, Unit, @m.System] = @m.interaction(
  "Opens",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    folders: i.appends(folder),
    patrons: i.appends(patron),
    folios: i.appends(folio),
  },
  decide=(ctx, args, i) => {
    let out = [folder_pen.row(i.folders, [folder.f.state.born(Asked)])]
    for _ in 0L..<args[i.many] {
      let p = patron_pen.numbered(ctx, i.patrons, [
        patron.f.name.to(@m.Personal::of("Bea")),
        patron.f.state.born(Open),
      ])
      out.append([p.row(), folio_pen.row(i.folios, [folio.f.owner.to(p.id())])])
    }
    out
  },
)

///|
struct Writes {
  folder : @m.Field[Writes, @m.Id[Folder], @m.Told]
  folios : @m.Field[Writes, Array[@m.Id[Folio]], @m.Told]
  loose : @m.Field[Writes, Bool, @m.Told]
  notes : @m.Appends[Writes, Note]
  scraps : @m.Appends[Writes, Scrap]
}

///|
/// A note on each of these folios, all in one folder; or a scrap on each, where they are `loose`.
let writes : @m.Interaction[Writes, Unit, @m.System] = @m.interaction(
  "Writes",
  who=@m.system,
  outcome=@m.done(),
  i => {
    folder: i.arg_id("folder_id", folder.name, @m.anyones()),
    folios: i.arg_ids(
      "folio_ids",
      folio.name,
      @m.anyones().on_its_own(why="each note is of whoever has its folio"),
    ),
    loose: i.arg("loose", @m.bool),
    notes: i.appends(note),
    scraps: i.appends(scrap),
  },
  decide=(_, args, i) => {
    args[i.folios].mapi((nr, at) => {
      let body = @m.Personal::of("note \{nr + 1}")
      if args[i.loose] {
        scrap_pen.row(i.scraps, [scrap.f.folio.to(at), scrap.f.body.to(body)])
      } else {
        note_pen.row(i.notes, [
          note.f.folder.to(args[i.folder]),
          note.f.folio.to(at),
          note.f.nr.to(nr.to_int64()),
          note.f.body.to(body),
        ])
      }
    })
  },
)

///|
struct Leaves {
  patron : @m.Field[Leaves, @m.Id[Patron], @m.Told]
}

///|
/// Somebody goes, and what is his is erased.
let leaves : @m.Interaction[Leaves, Unit, @m.System] = @m.interaction(
  "Leaves",
  who=@m.system,
  outcome=@m.done(),
  i => { patron: i.arg_id("patron_id", patron.name, @m.anyones()), },
)

///|
let owned : @m.Module = @m.module_(
  "owned",
  [
    patron.part(),
    folio.part(),
    folder.part(),
    note.part(),
    scrap.part(),
    courier.part(),
    opens.part(),
    writes.part(),
    leaves.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.when_asked(leaves, (i, _) => {
      [
        @m.at(
          patron,
          e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
          (x, _) => goes(patron_pen, x, patron.f.state, Done),
        ),
      ]
    })
    w.compute(
      folder.f.said,
      @m.latest(
        note,
        by=note.f.folder,
        value=x => x[note.f.body].or_erased(@m.lit("nobody")),
        order=x => x[note.f.nr],
      ),
    )
  },
)

///|
test "nothing is wrong with what is somebody's by way of another row" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([owned.plan(cap)]).map(f => "\{f.check} \{f.at}: \{f.what}"),
    [],
  )
}

///|
/// So many notes are written, each of somebody else; and the folder with them is sent, which fails, and is sent
/// once more. What was sent for the one or the other, and what the courier was given.
async fn Yard::notes(
  self : Yard,
  many : Int32,
  given : Array[String],
  again~ : Bool,
) -> (Array[Sent], String) {
  let system = self.door.system("the yard")
  let born = self.does(opens, system, [opens.f.many.to(many.to_int64())]).born
  let of = (entity : String) => {
    born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
  }
  let put = async fn() {
    ignore(
      self.does(writes, system, [
        writes.f.folder.to(@m.Id::parse(of("Folder")[0])),
        writes.f.folios.to(of("Folio").map(id => @m.Id::parse(id))),
        writes.f.loose.to(false),
      ]),
    )
  }
  given.clear()
  if !again {
    return (self.watched.during(put), "")
  }
  put()
  let halt = @run.Halt::new()
  assert_eq(self.worker.deliver_round(halt).did, 1)
  self.now.val += 120_000L
  let sent = self.watched.during(() => {
    assert_eq(self.worker.deliver_round(halt).did, 1)
  })
  // It is not to be sent a third time beside what comes next.
  ignore(
    self.watched.under.execute("UPDATE \"_Request_\" SET \"step\" = 'left'", []),
  )
  (sent, given.join("; "))
}

///|
async test "whose each of many is, where they are written" {
  let given = []
  on_both(under => Yard::open(under, owned, [carries(given)]), async fn(yard) {
    takes_the_same(
      yard,
      "notes, each somebody's by way of another row",
      many => yard.notes(many, given, again=false),
      _ => [],
    )
  })
}

///|
async test "whether any of those it was made of has been erased, before something is sent again" {
  let given = []
  on_both(under => Yard::open(under, owned, [carries(given)]), async fn(yard) {
    takes_the_same(
      yard,
      "what is made of many notes is sent again",
      many => yard.notes(many, given, again=true),
      n => ["note \{n}; note \{n}"],
    )
  })
}

///|
/// Everybody it is of has been erased long ago. Nothing of it is kept, and what is computed from it goes by that;
/// which of them are gone is asked for all at once, whichever row tells of whom it is.
async test "whose each of many is, where all of them were erased before" {
  on_both(under => Yard::open(under, owned, [carries([])]), async fn(yard) {
    let system = yard.door.system("the yard")
    takes_the_same(
      yard,
      "notes, each of somebody erased before, by way of another row",
      async fn(many) {
        let born = yard.does(opens, system, [opens.f.many.to(many.to_int64())]).born
        let of = (entity : String) => {
          born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
        }
        for id in of("Patron") {
          ignore(
            yard.does(leaves, system, [leaves.f.patron.to(@m.Id::parse(id))]),
          )
        }
        let at = of("Folder")[0]
        let sent = yard.watched.during(() => {
          ignore(
            yard.does(writes, system, [
              writes.f.folder.to(@m.Id::parse(at)),
              writes.f.folios.to(of("Folio").map(id => @m.Id::parse(id))),
              writes.f.loose.to(false),
            ]),
          )
        })
        let told = async fn(sql : String) {
          match yard.watched.under.query(sql, []) {
            [row] =>
              match row.get_at(0) {
                Some(Int(n)) => "\{n}"
                Some(Text(text)) => text
                _ => "none"
              }
            _ => "not one"
          }
        }
        let empty = told(
          "SELECT COUNT(*) FROM \"Note\" WHERE \"folder_id\" = '\{at}' AND \"body\" IS NULL",
        )
        let said = told(
          "SELECT \"said\" FROM \"Folder\" WHERE \"id\" = '\{at}'",
        )
        (sent, "\{empty} with nothing in it, \{said} said it last")
      },
      n => ["\{n} with nothing in it, nobody said it last"],
    )
  })
}

///|
/// One among many has gone. What is written of his is not kept, and that of the others is; and what was made of
/// something of his is not sent again, for under the same key it would say something else.
async test "one among many has been erased" {
  let given = []
  on_both(under => Yard::open(under, owned, [carries(given)]), async fn(yard) {
    let system = yard.door.system("the yard")
    let halt = @run.Halt::new()
    let born = yard.does(opens, system, [opens.f.many.to(20L)]).born
    let of = (entity : String) => {
      born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
    }
    let folios = of("Folio")
    let put = async fn(loose : Bool) {
      ignore(
        yard.does(writes, system, [
          writes.f.folder.to(@m.Id::parse(of("Folder")[0])),
          writes.f.folios.to(folios.map(id => @m.Id::parse(id))),
          writes.f.loose.to(loose),
        ]),
      )
    }
    // Which of them have nothing in them.
    let empty = async fn(table : String) {
      yard.watched.under
      .query("SELECT \"folio_id\" FROM \"\{table}\" WHERE \"body\" IS NULL", [])
      .map(row => row.get_at(0))
    }
    put(false)
    assert_eq(yard.worker.deliver_round(halt).did, 1)
    ignore(
      yard.does(leaves, system, [
        leaves.f.patron.to(@m.Id::parse(of("Patron")[6])),
      ]),
    )
    @debug.assert_eq(empty("Note"), [Some(Text(folios[6]))])
    put(true)
    @debug.assert_eq(empty("Scrap"), [Some(Text(folios[6]))])
    yard.now.val += 120_000L
    assert_eq(yard.worker.deliver_round(halt).did, 1)
    assert_eq(given, ["note 20"])
    @debug.assert_eq(
      yard.watched.under
      .query("SELECT \"step\" FROM \"_Request_\"", [])
      .map(row => row.get_at(0)),
      [Some(Text("left"))],
    )
    given.clear()
  })
}

///|
/// What somebody has two steps away is found by two indexes, however the database reckons. Without the first of them
/// it is told.
async test "a statement over two tables that no index helps is told" {
  on_both(under => Yard::open(under, owned, [carries([])]), async fn(yard) {
    ignore(
      yard.does(opens, yard.door.system("the yard"), [opens.f.many.to(20L)]),
    )
    let driver = yard.watched.under
    let first = if driver.dialect() is Postgres { "$1::text" } else { "?1" }
    let told = async fn() {
      let one = @bench.Paths::new()
      one.sent(
        "SELECT t0.\"id\" FROM \"Note\" t0 JOIN \"Folio\" t1 ON t1.\"id\" = t0.\"folio_id\" WHERE t1.\"owner_id\" IN (\{first})",
        1,
      )
      one.whole(driver).length()
    }
    assert_eq(told(), 0)
    ignore(driver.execute("DROP INDEX \"Folio.owner_id\"", []))
    assert_eq(told(), 1)
    ignore(
      driver.execute(
        "CREATE INDEX \"Folio.owner_id\" ON \"Folio\" (\"owner_id\")",
        [],
      ),
    )
  })
}

///|
/// Puts down what it was given, and never arrives.
fn carries(given : Array[String]) -> @m.Handler {
  courier.handled_by(it => {
    if it.content is { "said": String(said), .. } {
      given.push(said)
    }
    fail("the courier is ill")
  })
}
