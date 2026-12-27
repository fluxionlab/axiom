// `land` on both databases, against landings written by hand.

///|
pub struct Board {
  title : @m.Field[Board, String, @m.Mutable]
  posts : @m.Field[Board, Int64, @m.Derived]
}

///|
pub struct Post {
  board : @m.Field[Post, @m.Id[Board], @m.Link]
  by : @m.Field[Post, @m.Id[Person], @m.Link]
  body : @m.Field[Post, @m.Personal[String], @m.Mutable]
  photo : @m.Field[Post, @m.Blob?, @m.Mutable]
  nr : @m.Field[Post, Int64, @m.Mutable]
}

///|
let board_name : @m.Name[Board] = @m.name("Board")

///|
let board : @m.Entity[Board] = @m.entity(board_name, c => {
  title: c.mutable("title", plain),
  posts: c.derived("posts", @m.int),
})

///|
let post : @m.Entity[Post] = @m.entity(@m.name("Post"), c => {
  let by = c.refers("by", person_name)
  {
    board: c.refers("board", board_name),
    by,
    body: c.held_by(
      c.mutable("body", @m.personal(@m.text(least=0, most=2000))),
      by,
    ),
    photo: c.mutable(
      "photo",
      @m.opt(@m.not_personal(@m.blob, why="a view of the sea")),
    ),
    nr: c.mutable("nr", @m.int),
  }
})

///|
fn item(name : String, ty : @plan.TypePlan) -> @plan.ItemPlan {
  {
    name,
    ty,
    whose: None,
    seen: false,
    missing: None,
    repeats: false,
    only_noted: false,
    holder: None,
    owners: [],
  }
}

///|
fn record(items : Array[(String, @plan.TypePlan)]) -> @plan.TypePlan {
  Record({
    who: {
      kind: Anyone,
      name: "anyone",
      of: None,
      live: [],
      never_stops: None,
      layer: None,
      only: [],
      waiver: None,
    },
    items: items.map(i => item(i.0, i.1)),
    checks: [],
    unfit: [],
  })
}

///|
/// An interaction, as far as `land` asks about it.
fn asked(name : String, once : @plan.OncePlan) -> @plan.AskPlan {
  {
    name,
    who: {
      kind: Anyone,
      name: "somebody",
      of: None,
      live: [],
      never_stops: None,
      layer: None,
      only: [],
      waiver: None,
    },
    items: [],
    checks: [],
    needs: [],
    once: Some(once),
    outcome: Done(ignoring=[]),
    appends: [],
    ones: [],
    reads: [],
    rewrites: [],
    refuses: [],
    digests: [],
    steps: [],
    decides: false,
  }
}

///|
fn club() -> @plan.Program {
  let program = program_of([
    @m.module_("club", [person.part(), pet.part(), board.part(), post.part()]),
  ])
  let name : @plan.TypePlan = Personal(Text(0, 200), false)
  {
    ..program,
    limits: [
      {
        ..limits("Person", [key_of(["name"], "name_taken")]),
        entity: "Person",
      },
      { ..limits("Post", []), sequences: [("nr", ["board"])], },
    ],
    asks: [
      asked("Do", PerCaller(["number"])),
      asked("Tell", Reported(["to", "at"], sent_as=[])),
    ],
    processes: [
      {
        name: "Print",
        entity: "Post",
        column: "body",
        starts: [],
        sends: [],
        times: 1,
        within: 1L,
        unknown: "",
        look_up: Never("no"),
        receipt: [
          item("number", Int),
          item("who", name),
          item("lines", List(record([("to", name), ("copies", Int)]))),
          item("scan", Opt(NotPersonal(Blob, "no"))),
          item("raw", Opt(NotPersonal(Json, "no"))),
        ],
        checks: [],
        completed: [],
        failed: [],
        turned: OnlyRecorded("no"),
        late: OnlyRecorded("no"),
      },
    ],
    fingerprint: "club",
  }
}

///|
fn key(entity : String, id : String) -> @plan.RowKey {
  { entity, id, }
}

///|
fn a_person(name : String) -> @plan.Cells {
  { "name": Text(name), "nick": Null, "best": Null, "tail": Null }
}

///|
fn a_board(title : String, posts : Int64) -> @plan.Cells {
  { "title": Text(title), "posts": Int(posts) }
}

///|
fn a_post(board : String, by : String, body : String) -> @plan.Cells {
  {
    "board": Text(board),
    "by": Text(by),
    "body": Text(body),
    "photo": Null,
    "nr": Int(1L),
  }
}

///|
fn with_cells(row : @plan.Cells, other : @plan.Cells) -> @plan.Cells {
  let out = row.copy()
  for name, v in other {
    out[name] = v
  }
  out
}

///|
/// One rule did all of it.
fn all_by(rule : String, arm : Int32, cells : @plan.Cells) -> Origins {
  let by : Array[Origin] = [{ rule, arm, }]
  { row: by, cells: cells.map((_, _) => by), }
}

///|
fn born(entity : String, id : String, now : @plan.Cells) -> Write {
  Born(key(entity, id), now~, by=all_by("decide", 0, now))
}

///|
fn changed(
  entity : String,
  id : String,
  was : @plan.Cells,
  other : @plan.Cells,
  adds~ : @plan.Cells = {},
) -> Write {
  Changed(
    key(entity, id),
    was~,
    now=with_cells(was, other),
    adds~,
    by=all_by("Rename", 1, other),
  )
}

///|
fn removed(entity : String, id : String, was : @plan.Cells) -> Write {
  Removed(key(entity, id), was~, by=all_by("Drop", 0, {}))
}

///|
fn event(id : String) -> EventRow {
  {
    id,
    cause: Asked("Do"),
    layers: [],
    from: None,
    received_at: 5L,
    done_at: 7L,
    payload: {},
    received: None,
    result: None,
    settings: {},
    once_key: None,
    payload_digest: None,
  }
}

///|
let every_lock : Holds = { row: _ => Some(Strong), key: _ => true, }

///|
/// The same when it has been asked whose the personal data in it are.
async fn asked_whose(
  tx : &@driver.TransactionConn,
  tables : Tables,
  landing : Landing,
) -> Landing {
  let (whose, _) = of_the_erased(tx, tables, landing.writes, landing.erased)
  { ..landing, whose, }
}

///|
/// A landing with these writes, in a transaction of its own.
async fn landed(
  driver : &@driver.DatabaseDriver,
  tables : Tables,
  event : EventRow,
  writes : Array[Write],
  personal~ : Array[PersonalItem] = [],
  requests~ : Array[Request] = [],
  concludes? : (String, Conclusion),
  whose? : Whose,
  erased~ : Array[Owner] = [],
  troubles~ : Array[Trouble] = [],
  fired~ : Array[Fired] = [],
  births~ : Map[@plan.RowKey, @plan.Cells] = Map([]),
  holds~ : Holds = every_lock,
  unchecked~ : Bool = false,
) -> Result[Landed, String] {
  try
    within(driver, tx => {
      let whose = match whose {
        Some(whose) => whose
        None => of_the_erased(tx, tables, writes, erased).0
      }
      tables.land_in(
        tx,
        {
          held: @hold.Held::none(tx),
          event,
          writes,
          whose,
          personal,
          requests,
          concludes,
          erased,
          troubles,
          fired,
          births,
        },
        holds,
        unchecked,
      )
    })
  catch {
    @run.Stop::Refused(why, at~, ..) => Err("\{why.code} at \{at}")
    @run.Stop::Again(why) => Err("again: \{why}")
    @run.Stop::Broken(why) => Err("broken: \{why}")
    err => raise err
  } noraise {
    done => Ok(done)
  }
}

///|
fn outcome(result : Result[Landed, String]) -> String {
  match result {
    Ok(_) => "done"
    Err(why) => why
  }
}

///|
async fn opened(
  driver : &@driver.DatabaseDriver,
  program : @plan.Program,
) -> Tables {
  let tables = Tables::new(program, driver.dialect())
  tables.open_in(@kernel.Cap::mint(), driver, false)
  tables
}

///|
/// Every text in every table, in the order of tables: what somebody finds who has the whole database.
async fn all_text(driver : &@driver.DatabaseDriver, tables : Tables) -> String {
  let out = StringBuilder()
  let names = [
    ..kernel_plans.map(p => @names.kernel_table(p.table)),
    ..tables.tables.map(t => @names.table(t.name)),
  ]
  for name in names {
    for row in driver.query("SELECT * FROM \{name}", []) {
      for v in row.values {
        match v {
          Text(s) => out.write_string("\{s}\n")
          _ => ()
        }
      }
    }
  }
  out.to_string()
}

///|
async fn count_of(driver : &@driver.DatabaseDriver, from : String) -> Int64 {
  let rows = driver.query("SELECT COUNT(*) FROM \{from}", [])
  guard rows is [row] && row.get_at(0) is Some(Int(n)) else { fail("no count") }
  n
}

///|
async fn stored_in(
  driver : &@driver.DatabaseDriver,
  tables : Tables,
  entity : String,
  id : String,
) -> @plan.Stored {
  let rows = driver.query(
    "SELECT \{tables.columns(entity, "t")} FROM \{@names.table(entity)} t WHERE t.\"id\" = '\{id}'",
    [],
  )
  guard rows is [row] else { fail("no row \{id}") }
  tables.read(entity, row)
}

///|
async fn rows_are_landed(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let first = landed(driver, tables, event("e1"), [
    // A row that points at one that comes later.
    born("Post", "p1", a_post("b1", "u1", "hello")),
    born("Person", "u1", a_person("Ann")),
    born("Board", "b1", a_board("sea", 1L)),
  ])
  guard first is Ok(done) else { fail(outcome(first)) }
  assert_eq(done.wrote.map(w => (w.row.id, w.statements, w.version)), [
    ("b1", 1, 1),
    ("u1", 1, 1),
    ("p1", 1, 1),
  ])
  let second = landed(driver, tables, event("e2"), [
    born("Post", "p2", a_post("b1", "u1", "again")),
    changed("Board", "b1", a_board("sea", 1L), { "posts": Int(2L) }, adds={
      "posts": Int(1L),
    }),
    changed("Person", "u1", a_person("Ann"), { "name": Text("Anna") }),
  ])
  assert_eq(outcome(second), "done")
  let person = stored_in(driver, tables, "Person", "u1")
  assert_eq((person.version, person.event), (2, "e2"))
  assert_eq(person.cells["name"], Text("Anna"))
  // A computed column that has changed is not a change of the row to anybody who has read it.
  let board = stored_in(driver, tables, "Board", "b1")
  assert_eq((board.version, board.event), (1, "e1"))
  assert_eq(board.cells["posts"], Int(2L))
  // What has not changed is not written.
  let none = landed(driver, tables, event("e3"), [
    changed("Board", "b1", a_board("sea", 2L), {}),
  ])
  guard none is Ok(done) else { fail(outcome(none)) }
  assert_eq(done.wrote.length(), 0)
  let last = landed(driver, tables, event("e4"), [
    removed("Post", "p2", a_post("b1", "u1", "again")),
    changed("Board", "b1", a_board("sea", 2L), { "posts": Int(1L) }, adds={
      "posts": Int(-1L),
    }),
  ])
  assert_eq(outcome(last), "done")
  assert_eq(count_of(driver, "\"Post\""), 1L)
  // The record of changes: what somebody is called is not in it, only that it has changed.
  assert_eq(on_record(driver, "e2"), [
    "Board b1 posts changed 1 2 0 [[\"Rename\",1]]", "Person u1 name changed - - 1 [[\"Rename\",1]]",
    "Post p2  born - - 0 [[\"decide\",0]]",
  ])
  assert_eq(on_record(driver, "e3"), [])
  // Of a row that goes, all that it had.
  assert_eq(on_record(driver, "e4"), [
    "Board b1 posts changed 2 1 0 [[\"Rename\",1]]", "Post p2  removed - - 0 [[\"Drop\",0]]",
    "Post p2 board removed b1 - 0 [[\"Drop\",0]]", "Post p2 body removed - - 1 [[\"Drop\",0]]",
    "Post p2 by removed u1 - 0 [[\"Drop\",0]]", "Post p2 nr removed 1 - 0 [[\"Drop\",0]]",
    "Post p2 photo removed - - 0 [[\"Drop\",0]]",
  ])
}

///|
/// What is on record of this dispatch, a line for each cell.
async fn on_record(
  driver : &@driver.DatabaseDriver,
  event : String,
) -> Array[String] {
  let rows = driver.query(
    "SELECT \"entity\", \"id\", \"column\", \"what\", \"was\", \"now\", \"hidden\", \"by\" FROM \"_Change_\" WHERE \"event\" = '\{event}' ORDER BY \"entity\", \"id\", \"column\"",
    [],
  )
  rows.map(r => {
    r.values
    .map(v => {
      match v {
        Text(s) => s
        Int(n) => "\{n}"
        Null => "-"
        other => @debug.to_string(other)
      }
    })
    .join(" ")
  })
}

///|
async test "sqlite: rows are landed, each with one statement" {
  on_sqlite(rows_are_landed)
}

///|
async test "postgres: rows are landed, each with one statement" {
  on_postgres(rows_are_landed)
}

///|
async fn nothing_wrong_is_landed(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let ann = a_person("Ann")
  let sea = a_board("sea", 1L)
  let hello = a_post("b1", "u1", "hello")
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Person", "u1", ann),
        born("Person", "u2", a_person("Bob")),
        born("Board", "b1", sea),
        born("Post", "p1", hello),
      ]),
    ),
    "done",
  )
  let try_it = async fn(writes : Array[Write]) {
    let before = all_text(driver, tables)
    let said = outcome(landed(driver, tables, event("e2"), writes))
    assert_eq(all_text(driver, tables), before)
    said
  }
  assert_eq(
    try_it([
      changed("Board", "b1", sea, { "title": Text("a") }),
      changed("Board", "b1", sea, { "title": Text("b") }),
    ]),
    "broken: Board b1 is written twice in one dispatch",
  )
  assert_eq(
    try_it([born("Board", "b2", { "title": Text("a") })]),
    "broken: Board b2 comes without its column posts",
  )
  assert_eq(
    try_it([born("Board", "b2", with_cells(sea, { "other": Null }))]),
    "broken: Board b2 comes with other, which is not kept",
  )
  assert_eq(
    try_it([
      changed("Board", "b1", sea, { "posts": Int(3L) }, adds={
        "posts": Int(1L),
      }),
    ]),
    "broken: Board.posts of b1 does not come to what is added to it",
  )
  let most = 9223372036854775807L
  assert_eq(
    try_it([
      changed(
        "Board",
        "b1",
        a_board("sea", most),
        { "posts": Int(most + 1L) },
        adds={ "posts": Int(1L) },
      ),
    ]),
    "broken: Board.posts goes beyond the largest number that can be kept",
  )
  assert_eq(
    try_it([changed("Board", "b9", sea, { "title": Text("a") })]),
    "broken: Board b9 is to be written and is not there",
  )
  // Keys: with a row that is there, and among the rows of one dispatch.
  assert_eq(
    try_it([born("Person", "u3", ann)]),
    "name_taken at Person.key(name)",
  )
  assert_eq(
    try_it([
      born("Person", "u3", a_person("Cid")),
      born("Person", "u4", a_person("Cid")),
    ]),
    "name_taken at Person.key(name)",
  )
  // References.
  assert_eq(
    try_it([removed("Board", "b1", sea)]),
    "still_referenced at Post.board",
  )
  assert_eq(
    try_it([
      removed("Board", "b1", sea),
      changed("Post", "p1", hello, { "body": Text("x") }),
    ]),
    "still_referenced at Post.board",
  )
  assert_eq(
    try_it([born("Post", "p2", a_post("b9", "u1", "x"))]),
    "not_found at Post.board",
  )
  // Several at once: the column that is declared first, whichever row stands first.
  for ids in [("p2", "p3"), ("p3", "p2")] {
    assert_eq(
      try_it([
        born("Post", ids.0, a_post("b9", "u1", "x")),
        born("Post", ids.1, a_post("b1", "u9", "x")),
      ]),
      "not_found at Post.by",
    )
    assert_eq(
      try_it([
        removed("Board", "b1", sea),
        born("Post", ids.0, a_post("b1", "u1", "x")),
        born("Post", ids.1, a_post("b9", "u1", "x")),
      ]),
      "still_referenced at Post.board",
    )
    assert_eq(
      try_it([
        removed("Board", "b1", sea),
        born("Post", ids.0, a_post("b1", "u9", "x")),
      ]),
      "not_found at Post.by",
    )
  }
  // Both together go.
  assert_eq(
    outcome(
      landed(driver, tables, event("e3"), [
        removed("Board", "b1", sea),
        removed("Post", "p1", hello),
      ]),
    ),
    "done",
  )
}

///|
async test "sqlite: what is wrong is told and changes nothing" {
  on_sqlite(nothing_wrong_is_landed)
}

///|
async test "postgres: what is wrong is told and changes nothing" {
  on_postgres(nothing_wrong_is_landed)
}

///|
async fn keys_change_hands(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let person = (n : String) => a_person(n)
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Person", "u1", person("Ann")),
        born("Person", "u2", person("Bob")),
        born("Person", "u3", person("Cid")),
      ]),
    ),
    "done",
  )
  let done = landed(driver, tables, event("e2"), [
    changed("Person", "u1", person("Ann"), { "name": Text("Bob") }),
    changed("Person", "u2", person("Bob"), { "name": Text("Ann") }),
    // Gives up its key to one that is born, and one that goes to one that changes.
    removed("Person", "u3", person("Cid")),
    born("Person", "u4", person("Cid")),
  ])
  guard done is Ok(done) else { fail(outcome(done)) }
  assert_eq(done.wrote.map(w => (w.row.id, w.statements, w.aside, w.version)), [
    ("u1", 1, true, 2),
    ("u2", 1, true, 2),
    ("u3", 1, false, 1),
    ("u4", 1, false, 1),
  ])
  assert_eq(got(driver, tables.table("Person"), "u1")["name"], Text("Bob"))
  assert_eq(count_of(driver, "\"Person\" WHERE \"_aside\" <> 0"), 0L)
  // It is a key again.
  assert_eq(
    outcome(
      landed(driver, tables, event("e3"), [born("Person", "u5", person("Ann"))]),
    ),
    "name_taken at Person.key(name)",
  )
}

///|
async test "sqlite: rows of one dispatch take each other's keys" {
  on_sqlite(keys_change_hands)
}

///|
async test "postgres: rows of one dispatch take each other's keys" {
  on_postgres(keys_change_hands)
}

///|
async fn what_is_not_held(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let ann = a_person("Ann")
  assert_eq(
    outcome(landed(driver, tables, event("e1"), [born("Person", "u1", ann)])),
    "done",
  )
  let rename = changed("Person", "u1", ann, { "name": Text("Bob") })
  let mut count = 1
  let with_ = async fn(
    strength : @plan.Strength?,
    keys : Bool,
    write : Write,
    unchecked : Bool,
  ) {
    count += 1
    let holds : Holds = { row: _ => strength, key: _ => keys, }
    outcome(
      landed(driver, tables, event("e\{count}"), [write], holds~, unchecked~),
    )
  }
  let row = "broken: writes what is not held: Person u1"
  let its_key = "the key (name) of Person u1"
  assert_eq(with_(None, true, rename, false), row)
  assert_eq(with_(Some(KeyShare), true, rename, false), row)
  assert_eq(
    with_(Some(Change), false, rename, false),
    "broken: writes what is not held: \{its_key}; \{its_key}",
  )
  assert_eq(with_(Some(Change), true, removed("Person", "u1", ann), false), row)
  assert_eq(
    with_(Some(Strong), false, removed("Person", "u1", ann), false),
    "broken: writes what is not held: \{its_key}",
  )
  // Nobody holds a row that is born; its key somebody does.
  assert_eq(
    with_(None, false, born("Person", "u2", a_person("Eve")), false),
    "broken: writes what is not held: the key (name) of Person u2",
  )
  assert_eq(
    with_(None, true, born("Person", "u2", a_person("Eve")), false),
    "done",
  )
  // A column that is in no key needs none.
  assert_eq(
    with_(
      Some(Change),
      false,
      changed("Person", "u1", ann, { "nick": Text("n") }),
      true,
    ),
    "done",
  )
}

///|
async test "sqlite: what is not held is not written" {
  on_sqlite(what_is_not_held)
}

///|
async test "postgres: what is not held is not written" {
  on_postgres(what_is_not_held)
}

///|
async fn a_person_is_erased(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let ann : Owner = { kind: "Person", id: "u1", }
  let bob : Owner = { kind: "Person", id: "u2", }
  let hello = a_post("b1", "u1", "Annabel says hello")
  let gone : @plan.Cells = { "to": Gone, "said": Gone, "both": Gone }
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        { ..event("e1"), payload: gone, once_key: Some("k1"), },
        [
          born(
            "Person",
            "u1",
            with_cells(a_person("Annabel"), { "nick": Text("Annabel A.") }),
          ),
          // Whose name is that of a column, and who is called after her.
          born("Person", "u2", a_person("name")),
          born("Board", "b1", a_board("sea", 2L)),
          born("Post", "p1", hello),
          born("Post", "p2", a_post("b1", "u2", "a post of Bob")),
        ],
        personal=[
          { item: "to", value: Text("Annabel"), owner: ann, },
          { item: "said", value: Text("a word of Bob"), owner: bob, },
          { item: "both", value: Text("Annabel and Bob"), owner: ann, },
          { item: "both", value: Text("Annabel and Bob"), owner: bob, },
        ],
      ),
    ),
    "done",
  )
  let payload = async fn() {
    guard within(driver, tx => event_by_once(tx, tables, "k1")) is Some(e) else {
      fail("no event")
    }
    (e.row.payload, e.born.length())
  }
  assert_eq(
    payload(),
    (
      {
        "to": Text("Annabel"),
        "said": Text("a word of Bob"),
        "both": Text("Annabel and Bob"),
      },
      5,
    ),
  )
  let rows = async fn(owner : Owner) {
    within(driver, tx => rows_of(tx, tables, [owner]))
  }
  assert_eq(rows(ann), [
    (key("Person", "u1"), ["nick", "name"]),
    (key("Post", "p1"), ["body"]),
  ])
  assert_eq(within(driver, tx => is_erased(tx, tables, ann)), false)
  let person = stored_in(driver, tables, "Person", "u1").cells
  // Her name is not given up before the dispatch that erases it is over.
  let erased = changed("Person", "u1", person, { "name": Gone, "nick": Gone })
  for
    other in [
      born("Person", "u7", a_person("Annabel")),
      changed("Person", "u2", a_person("name"), { "name": Text("Annabel") }),
    ] {
    assert_eq(
      outcome(landed(driver, tables, event("e2"), [erased, other])),
      "name_taken at Person.key(name)",
    )
  }
  let only_rows : Holds = { row: _ => Some(Strong), key: _ => false, }
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        { ..event("e2"), payload: { "why": Gone }, },
        [
          changed("Person", "u1", person, { "name": Gone, "nick": Gone }),
          changed("Post", "p1", hello, { "body": Gone }),
        ],
        erased=[ann],
        holds=only_rows,
        // Of what comes with the erasing itself nothing is kept either.
        personal=[{ item: "why", value: Text("Annabel is tired"), owner: ann, }],
      ),
    ),
    "done",
  )
  assert_false(all_text(driver, tables).contains("Annabel"))
  assert_eq(rows(ann), [])
  assert_eq(within(driver, tx => is_erased(tx, tables, ann)), true)
  assert_eq(within(driver, tx => is_erased(tx, tables, bob)), false)
  // What is his stays.
  assert_eq(
    payload(),
    ({ "to": Gone, "said": Text("a word of Bob"), "both": Gone }, 5),
  )
  assert_eq(got(driver, tables.table("Person"), "u2")["name"], Text("name"))
  assert_eq(
    got(driver, tables.table("Post"), "p2")["body"],
    Text("a post of Bob"),
  )
  // Later too nothing of hers is kept, nor what is of both.
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        { ..event("e3"), payload: gone, once_key: Some("k3"), },
        [changed("Board", "b1", a_board("sea", 2L), { "title": Text("lake") })],
        personal=[
          { item: "to", value: Text("Annabel"), owner: ann, },
          { item: "both", value: Text("Annabel and Bob"), owner: bob, },
          { item: "both", value: Text("Annabel and Bob"), owner: ann, },
        ],
      ),
    ),
    "done",
  )
  assert_false(all_text(driver, tables).contains("Annabel"))
  // The name is free again.
  assert_eq(
    outcome(
      landed(driver, tables, event("e4"), [
        born("Person", "u9", a_person("Annabel")),
      ]),
    ),
    "done",
  )
}

///|
async test "sqlite: of somebody who is erased nothing is left, and of others all" {
  on_sqlite(a_person_is_erased)
}

///|
async test "postgres: of somebody who is erased nothing is left, and of others all" {
  on_postgres(a_person_is_erased)
}

///|
async fn nobody_of_that_kind(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let who : Owner = { kind: "Persn", id: "u1", }
  assert_eq(
    outcome(landed(driver, tables, event("e1"), [], erased=[who])),
    "broken: there is no Persn that could be erased",
  )
  let said = try within(driver, tx => rows_of(tx, tables, [who])) catch {
    @run.Stop::Broken(why) => why
    err => raise err
  } noraise {
    _ => "found"
  }
  assert_eq(said, "there is no entity Persn")
}

///|
async test "sqlite: a kind nobody is of cannot be erased" {
  on_sqlite(nobody_of_that_kind)
}

///|
async test "postgres: a kind nobody is of cannot be erased" {
  on_postgres(nobody_of_that_kind)
}

///|
fn report(id : String) -> Received {
  {
    id,
    cause: Completed("Print"),
    host: Some(key("Post", "p1")),
    their_key: Some("their \{id}"),
    at: 3L,
    by: [{ kind: "Person", id: "u2", }],
    cells: {
      "number": Int(9007199254740993L),
      "who": Text("Annabel"),
      "lines": Many([
        One({ "to": Text("Annabel B."), "copies": Int(1L) }),
        One({ "to": Text("Bob"), "copies": Int(2L) }),
      ]),
      "scan": Null,
      "raw": Text("{\"a\":[1.0,9007199254740993],\"b\":-0}"),
    },
  }
}

///|
async fn a_report_is_kept(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let ann : Owner = { kind: "Person", id: "u1", }
  assert_eq(within(driver, tx => keep(tx, tables, report("r1"))), New)
  let back = async fn(id : String) {
    guard within(driver, tx => received(tx, tables, id)) is Some(r) else {
      fail("nothing received")
    }
    r
  }
  let r = back("r1")
  assert_eq(r.cells, report("r1").cells)
  assert_eq(
    (r.cause, r.host, r.their_key, r.at, r.by),
    (
      Completed("Print"),
      Some(key("Post", "p1")),
      Some("their r1"),
      3L,
      [{ kind: "Person", id: "u2", }],
    ),
  )
  // The table itself has no personal data in it.
  let rows = driver.query("SELECT \"cells\" FROM \"_Received_\"", [])
  guard rows is [row] && row.get_at(0) is Some(Text(cells)) else {
    fail("none")
  }
  assert_false(cells.contains("Ann") || cells.contains("Bob"))
  // The same letter again; one that says something else, and that one again.
  let keep_one = async fn(id : String, change : @plan.Cells) {
    let r = report(id)
    within(driver, tx => {
      keep(tx, tables, {
        ..r,
        their_key: Some("their r1"),
        cells: with_cells(r.cells, change),
      })
    })
  }
  assert_eq(keep_one("r2", {}), Same("r1", None))
  // One number written in two ways is one, and two that a floating point number cannot tell are two.
  assert_eq(
    keep_one("r2", { "raw": Text("{\"b\":0,\"a\":[10e-1,9007199254740993.0]}") }),
    Same("r1", None),
  )
  assert_eq(
    keep_one("r0", { "raw": Text("{\"a\":[1.0,9007199254740992],\"b\":-0}") }),
    Other("r1"),
  )
  assert_eq(keep_one("r2", { "number": Int(9007199254740992L) }), Other("r1"))
  assert_eq(
    keep_one("r5", { "number": Int(9007199254740992L) }),
    Same("r2", Some(Differs)),
  )
  assert_eq(keep_one("r6", { "who": Text("Bob") }), Other("r1"))
  // Done: one item has turned out to be of Ann, and what nobody owns is gone.
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        {
          ..event("e1"),
          cause: Completed("Print"),
          received: Some("r1"),
          once_key: Some("k1"),
          payload: { "lines": Many([One({ "to": Gone, "copies": Int(1L) })]) },
        },
        [],
        personal=[
          { item: "lines.0.to", value: Text("Annabel B."), owner: ann, },
        ],
        concludes=("r1", Done),
      ),
    ),
    "done",
  )
  assert_eq(back("r1").cells["who"], Gone)
  assert_eq(count_of(driver, "\"_Personal_\" WHERE \"of_id\" = 'r1'"), 1L)
  // What is gone cannot be compared any more.
  assert_eq(keep_one("r8", { "who": Text("Cid") }), Same("r1", Some(Done)))
  guard within(driver, tx => event_by_once(tx, tables, "k1")) is Some(e) else {
    fail("no event")
  }
  assert_eq(e.row.payload, {
    "lines": Many([One({ "to": Text("Annabel B."), "copies": Int(1L) })]),
  })
  assert_eq((e.row.cause, e.row.received), (Completed("Print"), Some("r1")))
  // Once is enough.
  assert_eq(
    outcome(landed(driver, tables, event("e2"), [], concludes=("r1", Done))),
    "again: what was received is concluded already",
  )
  // Refused, somebody may still have it done; closed, nobody.
  assert_eq(within(driver, tx => keep(tx, tables, report("r3"))), New)
  within(driver, tx => {
    conclude(tx, tables, "r3", Refused({ code: "no", status: 409, }), at=9L)
  })
  assert_eq(back("r3").cells, report("r3").cells)
  assert_eq(
    within(driver, tx => {
      keep(tx, tables, { ..report("r9"), their_key: Some("their r3"), })
    }),
    Same("r3", Some(Refused({ code: "no", status: 409, }))),
  )
  within(driver, tx => {
    conclude(tx, tables, "r3", Closed("told by phone"), at=10L)
  })
  assert_eq(back("r3").cells["who"], Gone)
  let secret = try
    within(driver, tx => {
      let r = report("r4")
      r.cells["number"] = Text("x")
      r.cells["else"] = Null
      keep(tx, tables, r)
    })
  catch {
    @run.Stop::Broken(why) => why
    err => raise err
  } noraise {
    _ => "kept"
  }
  assert_eq(secret, "something is received that was not declared")
}

///|
async test "sqlite: a report is kept, done and closed" {
  on_sqlite(a_report_is_kept)
}

///|
async test "postgres: a report is kept, done and closed" {
  on_postgres(a_report_is_kept)
}

///|
async fn a_number_comes_once(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let next = async fn(board : String) {
    within(driver, tx => {
      next_number(@hold.Held::none(tx), tables, "Post", "nr", {
        "board": Text(board),
        "body": Text("no part of the group"),
      })
    })
  }
  assert_eq((next("b1"), next("b1"), next("b2"), next("b1")), (1L, 2L, 1L, 3L))
  // Rows a test puts there are counted.
  assert_eq(
    outcome(
      landed(driver, tables, { ..event("e1"), cause: Seed, }, [
        born("Person", "u1", a_person("Ann")),
        born("Board", "b2", a_board("sea", 2L)),
        born(
          "Post",
          "p1",
          with_cells(a_post("b2", "u1", "x"), { "nr": Int(7L) }),
        ),
        born(
          "Post",
          "p2",
          with_cells(a_post("b2", "u1", "x"), { "nr": Int(4L) }),
        ),
      ]),
    ),
    "done",
  )
  assert_eq(next("b2"), 8L)
  // The row with the highest goes, and its number is not given again.
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [
        removed(
          "Post",
          "p1",
          with_cells(a_post("b2", "u1", "x"), { "nr": Int(7L) }),
        ),
      ]),
    ),
    "done",
  )
  let two = within(driver, async fn(tx) {
    let held = @hold.Held::none(tx)
    let one = next_number(held, tables, "Post", "nr", { "board": Text("b2") })
    (one, next_number(held, tables, "Post", "nr", { "board": Text("b2") }))
  })
  assert_eq(two, (9L, 10L))
}

///|
async test "sqlite: a number is given once" {
  on_sqlite(a_number_comes_once)
}

///|
async test "postgres: a number is given once" {
  on_postgres(a_number_comes_once)
}

///|
async fn a_request_is_put_down(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let request : Request = {
    process: "Print",
    host: key("Post", "p1"),
    entry: 1,
    content: { "copies": Int(2L) },
  }
  let trouble : Trouble = {
    kind: "nowhere",
    at: "Print",
    row: None,
    due: None,
  }
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [], requests=[request], troubles=[
        trouble,
        { ..trouble, row: Some(key("Post", "p1")), },
      ]),
    ),
    "done",
  )
  let open = async fn() {
    within(driver, tx => troubles(tx, tables, "nowhere"))
  }
  let with_row = { ..trouble, row: Some(key("Post", "p1")), }
  assert_eq(open(), [trouble, with_row])
  let of_a_moment = { ..trouble, due: Some(-5L), }
  within(driver, tx => note(tx, tables, of_a_moment, at=7L))
  assert_eq(open(), [trouble, of_a_moment, with_row])
  within(driver, tx => settle(tx, tables, of_a_moment, why=None, at=8L))
  assert_eq(open(), [trouble, with_row])
  within(driver, tx => note(tx, tables, trouble, at=8L))
  assert_eq(open().length(), 2)
  let said_to_it = async fn() {
    driver
    .query(
      "SELECT \"why\" FROM \"_Trouble_\" WHERE \"row_id\" = '' AND \"due\" = ''",
      [],
    )
    .map(r => r.get_at(0))
  }
  within(driver, tx => {
    settle(tx, tables, trouble, why=Some("asked them by phone"), at=9L)
  })
  assert_eq(open(), [with_row])
  assert_eq(said_to_it(), [Some(Text("asked them by phone"))])
  assert_eq(within(driver, tx => troubles(tx, tables, "other")), [])
  within(driver, tx => note(tx, tables, trouble, at=9L))
  assert_eq(open(), [with_row, trouble])
  // It has come up again, and nobody has said anything to that.
  assert_eq(said_to_it(), [Some(Null)])
  let _ = driver.execute(
    "UPDATE \"_Request_\" SET \"step\" = 'left', \"tries\" = 3, \"holder\" = 'w', \"fault\" = 'x', \"first_at\" = 1, \"until\" = 2, \"fence\" = 4",
    [],
  )
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [], requests=[
        { ..request, entry: 2, },
      ]),
    ),
    "done",
  )
  let rows = driver.query(
    "SELECT \"entry\", \"event\", \"content\", \"step\", \"tries\", \"next_at\", \"holder\", \"fault\", \"first_at\", \"until\", \"fence\" FROM \"_Request_\"",
    [],
  )
  assert_eq(rows.map(r => r.values), [
    [
      Int(2L),
      Text("e2"),
      Text("{\"copies\":2}"),
      Text("to_send"),
      Int(0L),
      Int(7L),
      Null,
      Null,
      Null,
      Null,
      Int(5L),
    ],
  ])
  // The same request a second time finds the first.
  let once = { ..event("e3"), once_key: Some("k"), }
  assert_eq(outcome(landed(driver, tables, once, [])), "done")
  assert_eq(
    outcome(landed(driver, tables, { ..once, id: "e4", }, [])),
    "again: the same request was done just now",
  )
}

///|
async test "sqlite: a request is put down, and anew when the row comes back" {
  on_sqlite(a_request_is_put_down)
}

///|
async test "postgres: a request is put down, and anew when the row comes back" {
  on_postgres(a_request_is_put_down)
}

///|
priv struct Shelf {
  there : Map[String, Bytes]
  mut fails : Bool
}

///|
impl @run.BlobStore for Shelf with fn put(self, key, body) {
  if self.fails {
    raise Failure("the shelf")
  }
  self.there[key] = body
}

///|
impl @run.BlobStore for Shelf with fn get(self, key) {
  self.there.get(key)
}

///|
impl @run.BlobStore for Shelf with fn delete(self, key) {
  if self.fails {
    raise Failure("the shelf")
  }
  self.there.remove(key)
}

///|
async fn objects_come_and_go(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let shelf : Shelf = { there: {}, fails: false, }
  let mut now = 1000L
  let mut count = 0
  let keeping : Keeping = {
    cap: @kernel.Cap::mint(),
    driver,
    blobs: Some(shelf),
    clock: () => now,
  }
  let ann : Owner = { kind: "Person", id: "u1", }
  let put_one = async fn(by : Owner?) {
    tables.put_blob(
      keeping,
      () => {
        count += 1
        "key-number-\{count}"
      },
      by,
      "text/plain",
      b"abc",
    )
  }
  let round = async fn() { tables.blob_round(keeping, @run.Halt::new()) }
  let one = put_one(Some(ann))
  assert_eq(one, Many([Text("key-number-1"), Int(3L), Text("text/plain")]))
  let two = put_one(Some(ann))
  let _three = put_one(None)
  let his = async fn(by : Owner?, keys : Array[String]) {
    within(driver, tx => blobs_are_his(tx, tables, by~, keys))
  }
  assert_eq(
    his(Some(ann), ["key-number-1", "key-number-2", "key-number-1"]),
    true,
  )
  assert_eq(his(Some({ ..ann, id: "u2", }), ["key-number-1"]), false)
  assert_eq(his(Some(ann), ["key-number-1", "key-number-3"]), false)
  assert_eq(his(None, ["key-number-3"]), true)
  assert_eq(his(None, ["key-number-1"]), false)
  let seen = a_post("b1", "u1", "look")
  let with_photo = (v : @plan.Value) => with_cells(seen, { "photo": v })
  let first = landed(driver, tables, event("e1"), [
    born("Person", "u1", a_person("Ann")),
    born("Board", "b1", a_board("sea", 2L)),
    born("Post", "p1", with_photo(one)),
    born("Post", "p2", with_photo(one)),
  ])
  guard first is Ok(done) else { fail(outcome(first)) }
  assert_eq(done.blobs, false)
  // Within the day nobody asks; after it the two that no row has are gone.
  assert_eq(round().did, 0)
  now += Day
  assert_eq(round(), { did: 2, more: false, next_at: None, })
  assert_eq(shelf.there.keys().collect(), ["key-number-1"])
  assert_eq(tables.blob_body(keeping, "key-number-1"), Some(b"abc"))
  assert_eq(tables.blob_body(keeping, "key-number-2"), None)
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [
        changed("Post", "p1", with_photo(one), { "photo": two }),
      ]),
    ),
    "not_found at Post.photo",
  )
  // What is not landed in the end takes nothing away.
  let undone = try
    within(driver, async fn(tx) -> Unit {
      let _ = tables.land_in(
        tx,
        {
          held: @hold.Held::none(tx),
          event: { ..event("e9"), done_at: now, },
          writes: [
            changed("Post", "p1", with_photo(one), { "photo": Null }),
            changed("Post", "p2", with_photo(one), { "photo": Null }),
          ],
          personal: [],
          requests: [],
          concludes: None,
          whose: Whose::nobody(),
          erased: [],
          troubles: [],
          fired: [],
          births: Map([]),
        },
        every_lock,
        false,
      )
      raise Failure::Failure("thought better of it")
    })
  catch {
    Failure::Failure(why) => why
    err => raise err
  } noraise {
    _ => "done"
  }
  assert_eq(undone, "thought better of it")
  now += Day
  assert_eq(round().did, 0)
  assert_eq(tables.blob_body(keeping, "key-number-1"), Some(b"abc"))
  // One row lets go of it, and the other still has it.
  let let_go = landed(driver, tables, { ..event("e3"), done_at: now, }, [
    changed("Post", "p1", with_photo(one), { "photo": Null }),
  ])
  guard let_go is Ok(done) else { fail(outcome(let_go)) }
  assert_eq(done.blobs, true)
  assert_eq(round(), { did: 0, more: false, next_at: None, })
  assert_eq(shelf.there.length(), 1)
  // The other goes. From the moment it is to be taken away nobody gets it, whatever the store does.
  assert_eq(
    outcome(
      landed(driver, tables, { ..event("e4"), done_at: now, }, [
        removed("Post", "p2", with_photo(one)),
      ]),
    ),
    "done",
  )
  shelf.fails = true
  assert_eq(round(), { did: 0, more: false, next_at: Some(now + Soon), })
  assert_eq(shelf.there.length(), 1)
  assert_eq(tables.blob_body(keeping, "key-number-1"), None)
  assert_eq(his(Some(ann), ["key-number-1"]), false)
  assert_eq(
    outcome(
      landed(driver, tables, event("e5"), [
        changed("Post", "p1", with_photo(Null), { "photo": one }),
      ]),
    ),
    "not_found at Post.photo",
  )
  shelf.fails = false
  now += Soon
  assert_eq(round(), { did: 1, more: false, next_at: None, })
  assert_eq((shelf.there.length(), count_of(driver, "\"_Blob_\"")), (0, 0L))
  // One that never came to be in the store is forgotten too.
  shelf.fails = true
  let failed = try put_one(None) catch {
    @run.Stop::Again(why) => why
    err => raise err
  } noraise {
    _ => "put"
  }
  assert_eq(failed, "the store of large objects failed")
  assert_eq(count_of(driver, "\"_Blob_\""), 1L)
}

///|
async test "sqlite: a large object goes when no row has it any more" {
  on_sqlite(objects_come_and_go)
}

///|
async test "postgres: a large object goes when no row has it any more" {
  on_postgres(objects_come_and_go)
}

///|
async fn objects_that_wait(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let shelf : Shelf = { there: {}, fails: false, }
  let mut count = 0
  let mut now = 0L
  let keeping : Keeping = {
    cap: @kernel.Cap::mint(),
    driver,
    blobs: Some(shelf),
    clock: () => now,
  }
  let put_one = async fn() {
    tables.put_blob(
      keeping,
      () => {
        count += 1
        "key-number-\{count}"
      },
      None,
      "text/plain",
      b"abc",
    )
  }
  let (sent, told) = (put_one(), put_one())
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [], requests=[
        {
          process: "Print",
          host: key("Post", "p1"),
          entry: 1,
          content: { "picture": sent },
        },
      ]),
    ),
    "done",
  )
  let r = report("r1")
  r.cells["scan"] = told
  assert_eq(within(driver, tx => keep(tx, tables, r)), New)
  now = Day
  assert_eq(tables.blob_round(keeping, @run.Halt::new()).did, 0)
  assert_eq(shelf.there.length(), 2)
  // The other side has said that it has it, and may ask for the object still.
  let _ = driver.execute("UPDATE \"_Request_\" SET \"step\" = 'accepted'", [])
  let _ = driver.execute("UPDATE \"_Blob_\" SET \"ask_at\" = 0", [])
  assert_eq(tables.blob_round(keeping, @run.Halt::new()).did, 0)
  let rows = driver.query("SELECT \"content\" FROM \"_Request_\"", [])
  guard rows is [row] && row.get_at(0) is Some(Text(content)) else {
    fail("no request")
  }
  assert_eq(tables.request_content(content), { "picture": sent })
  // It is over: nobody will send it any more.
  let _ = driver.execute("UPDATE \"_Request_\" SET \"step\" = 'left'", [])
  let _ = driver.execute("UPDATE \"_Blob_\" SET \"ask_at\" = 0", [])
  assert_eq(tables.blob_round(keeping, @run.Halt::new()).did, 1)
}

///|
async test "sqlite: a large object that a request or a report has is still there" {
  on_sqlite(objects_that_wait)
}

///|
async test "postgres: a large object that a request or a report has is still there" {
  on_postgres(objects_that_wait)
}

///|
test "what is kept as JSON comes back as it was" {
  let cells : @plan.Cells = {
    "null": Null,
    "gone": Gone,
    "text": Text("a \"b\" \u{1F600}"),
    "int": Int(-9223372036854775808L),
    "real": Real(0.1),
    "whole": Real(3.0),
    "bool": Bool(false),
    "many": Many([Null, Gone, Many([]), Int(1L)]),
    "floats": Floats([1.0, 0.5]),
    "one": One({ "gone": Bool(true), "real": Real(1.0), "one": Null }),
  }
  let text = @text.json_text(kept_cells(cells))
  assert_eq(unkept_cells(@text.parse_json(text)), cells)
  for bad in [@plan.Value::Real(1.0 / 0.0), Floats([0.0 / 0.0]), Text("a\u{0}")] {
    let said = try kept(bad) catch {
      Broken(_) => "refused"
      _ => "else"
    } noraise {
      _ => "kept"
    }
    assert_eq(said, "refused")
  }
}

///|
/// What one database would refuse, or keep as something else, neither is sent.
async fn values_fit(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = Tables::new(program_of([example]), driver.dialect())
  tables.open_in(@kernel.Cap::mint(), driver, false)
  let good : @plan.Cells = {
    "text": Text("t"),
    "maybe": Null,
    "whole": Int(9007199254740993L),
    "yes": Bool(true),
    "time": Int(1L),
    "span": Int(1L),
    "price": Int(1L),
    "json": Text("{\"a\":[1,9007199254740993]}"),
    "photo": Null,
    "near": Floats([1.0, 0.5, 0.0]),
    "mood": Text("glad"),
    "one": Text("sad"),
    "all": Many([Int(1L), Null]),
    "code": Text("c"),
  }
  let shelf : Shelf = { there: {}, fails: false, }
  good["photo"] = tables.put_blob(
    { cap: @kernel.Cap::mint(), driver, blobs: Some(shelf), clock: () => 1L, },
    () => "a-key",
    None,
    "image/png",
    b"x",
  )
  assert_eq(
    outcome(landed(driver, tables, event("e1"), [born("Every", "a", good)])),
    "done",
  )
  assert_eq(got(driver, tables.table("Every"), "a"), good)
  let deep = "[".repeat(3000) + "]".repeat(3000)
  let half = "a" + (0xD800).unsafe_to_char().to_string()
  let bad : Array[(String, @plan.Value)] = [
    ("text", Text(half)),
    ("text", Text("a\u{0}b")),
    ("text", Int(1L)),
    ("text", Null),
    ("text", Gone),
    ("whole", Text("1")),
    ("whole", Real(1.5)),
    ("yes", Int(1L)),
    ("json", Text("{")),
    ("json", Text(deep)),
    ("json", Text("\"" + half + "\"")),
    ("near", Floats([1.0, 0.5])),
    ("near", Floats([1.0, 0.5, 0.0 / 0.0])),
    ("near", Floats([1.0, 0.5, 1.0 / 0.0])),
    ("all", Many([Text("1")])),
  ]
  let mut count = 0
  for one in bad {
    count += 1
    assert_eq(
      outcome(
        landed(driver, tables, event("b\{count}"), [
          born(
            "Every",
            "b\{count}",
            with_cells(good, Map::from_array([(one.0, one.1)])),
          ),
        ]),
      ),
      "broken: not a value of the column Every.\{one.0}",
      msg="\{count}",
    )
  }
  assert_eq(count_of(driver, "\"Every\""), 1L)
}

///|
async test "sqlite: a value that does not fit is not sent" {
  on_sqlite(values_fit)
}

///|
async test "postgres: a value that does not fit is not sent" {
  on_postgres(values_fit)
}

///|
async fn timers_go_off(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, seats())
  let glad = a_seat("s1", { "at": Int(100L) })
  let sad = a_seat("s2", { "at": Int(100L), "mood": Text("sad") })
  let row = key("Seat", "s1")
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Seat", "s1", glad),
        born("Seat", "s2", sad),
        born("Seat", "s3", a_seat("s3", {})),
      ]),
    ),
    "done",
  )
  let waiting = async fn() {
    driver
    .query(
      "SELECT s.\"id\" FROM \"Seat\" s WHERE \{tables.waits("Leave", "s")} ORDER BY s.\"id\"",
      [],
    )
    .map(r => r.get_at(0))
  }
  let fired = async fn() {
    within(driver, tx => fired_at(tx, tables, timer="Leave", row~))
  }
  assert_eq((waiting(), fired()), ([Some(Text("s1"))], None))
  // It has gone off, and nothing else of the row changes.
  let once = landed(driver, tables, event("e2"), [], fired=[
    { row, timer: "Leave", at: Some(100L), },
  ])
  guard once is Ok(done) else { fail(outcome(once)) }
  assert_eq(done.wrote, [{ row, statements: 1, aside: false, version: 1, }])
  assert_eq((waiting(), fired()), ([], Some(100L)))
  assert_eq(stored_in(driver, tables, "Seat", "s1").event, "e1")
  // Another moment, in one statement with the row.
  let again = landed(
    driver,
    tables,
    event("e3"),
    [changed("Seat", "s1", glad, { "at": Int(200L), "one": Text("x") })],
    fired=[{ row, timer: "Leave", at: None, }],
  )
  guard again is Ok(done) else { fail(outcome(again)) }
  assert_eq(done.wrote, [{ row, statements: 1, aside: false, version: 2, }])
  assert_eq((waiting(), fired()), ([Some(Text("s1"))], None))
  assert_eq(
    outcome(
      landed(driver, tables, event("e4"), [], fired=[
        { row, timer: "Leave", at: Some(200L), },
      ]),
    ),
    "done",
  )
  assert_eq((waiting(), fired()), ([], Some(200L)))
  // Put off, and called back to the very moment it has gone off for.
  for n, moved in [(200L, 300L), (300L, 200L)] {
    assert_eq(
      outcome(
        landed(driver, tables, event("m\{n}"), [
          changed(
            "Seat",
            "s1",
            with_cells(glad, { "at": Int(moved.0), "one": Text("x") }),
            { "at": Int(moved.1) },
          ),
        ]),
      ),
      "done",
    )
    assert_eq((waiting(), fired()), ([Some(Text("s1"))], None))
  }
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e5"),
        [],
        fired=[{ row, timer: "Leave", at: None, }],
        holds={ row: _ => Some(KeyShare), key: _ => true, },
      ),
    ),
    "broken: writes what is not held: Seat s1",
  )
  assert_eq(
    outcome(
      landed(driver, tables, event("e5"), [], fired=[
        { row, timer: "Go", at: None, },
      ]),
    ),
    "broken: Seat has no timer Go",
  )
}

///|
async test "sqlite: a timer goes off once for a moment" {
  on_sqlite(timers_go_off)
}

///|
async test "postgres: a timer goes off once for a moment" {
  on_postgres(timers_go_off)
}

///|
/// Under a key of its own what says the same again would not be put down. So these are put down without one,
/// and get the number they would have had under it here.
async fn numbered(
  driver : &@driver.DatabaseDriver,
  id : String,
  nr : Int64,
) -> Unit {
  let _ = driver.execute(
    "UPDATE \"_Received_\" SET \"nr\" = \{nr} WHERE \"id\" = '\{id}'",
    [],
  )
}

///|
/// An answer that says the same is the same answer, whichever way the JSON in it is written.
async fn the_same_answer_in_other_words(
  driver : &@driver.DatabaseDriver,
) -> Unit {
  let tables = opened(driver, club())
  let host = key("Post", "p1")
  let mut at = 0L
  let told = async fn(id : String, cause : @plan.RootKey, cells : @plan.Cells) {
    at += 1L
    let r : Received = { ..report(id), cause, their_key: None, at, cells, }
    assert_eq(within(driver, tx => keep(tx, tables, r)), New)
    numbered(driver, id, at)
    within(driver, tx => standing(tx, tables, process="Print", host~, before=id)).map(s => {
        s.received
      },
    )
  }
  let yes = async fn(id : String, raw : String) {
    told(
      id,
      Completed("Print"),
      with_cells(report(id).cells, { "raw": Text(raw) }),
    )
  }
  assert_eq(
    told("no", Failed("Print"), { "code": Text("no"), "message": Text("") }),
    None,
  )
  assert_eq(
    yes("first", "{\"a\":[1.0,2],\"b\":{\"c\":0,\"d\":null}}"),
    Some("no"),
  )
  assert_eq(
    yes("names", "{\"b\":{\"d\":null,\"c\":0},\"a\":[1.0,2]}"),
    Some("no"),
  )
  assert_eq(
    yes("numbers", "{\"a\":[1,2.0e0],\"b\":{\"c\":-0,\"d\":null}}"),
    Some("no"),
  )
  // Another order in a list, or nothing in the place of null, is something else.
  assert_eq(
    yes("list", "{\"a\":[2,1.0],\"b\":{\"c\":0,\"d\":null}}"),
    Some("numbers"),
  )
  assert_eq(yes("null", "{\"a\":[2,1.0],\"b\":{\"c\":0}}"), Some("list"))
  // What is personal in it is kept apart, and is compared as well.
  let program = club()
  let echo : @plan.ProcessPlan = {
    ..program.processes[0],
    name: "Echo",
    receipt: [item("notes", List(record([("said", Personal(Json, false))])))],
  }
  let tables = Tables::new(
    { ..program, processes: [..program.processes, echo], },
    driver.dialect(),
  )
  let echoed = async fn(id : String, said : String) {
    at += 1L
    let r : Received = {
      ..report(id),
      cause: Completed("Echo"),
      their_key: Some("E"),
      at,
      cells: { "notes": Many([One({ "said": Text(said) })]) },
    }
    within(driver, tx => keep(tx, tables, r))
  }
  assert_eq(echoed("e1", "{\"a\":1.0,\"b\":null}"), New)
  assert_eq(echoed("e2", "{\"b\":null,\"a\":1.0}"), Same("e1", None))
  assert_eq(echoed("e3", "{\"a\":1,\"b\":null}"), Same("e1", None))
  assert_eq(echoed("e4", "{\"a\":2,\"b\":null}"), Other("e1"))
}

///|
async test "sqlite: the same answer written in another way is the same answer" {
  on_sqlite(the_same_answer_in_other_words)
}

///|
async test "postgres: the same answer written in another way is the same answer" {
  on_postgres(the_same_answer_in_other_words)
}

///|
async fn one_answer_and_the_next(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let host = key("Post", "p1")
  let mut nr = 0L
  let put_answer = async fn(
    id : String,
    at : Int64,
    cause : @plan.RootKey,
    cells : @plan.Cells,
  ) {
    assert_eq(
      within(driver, tx => {
        keep(tx, tables, { ..report(id), cause, their_key: None, at, cells, })
      }),
      New,
    )
    nr += 1L
    numbered(driver, id, nr)
  }
  let no : @plan.Cells = {
    "code": Text("no"),
    "message": Text("Annabel is out"),
  }
  let yes = report("").cells
  put_answer("a1", 1L, Failed("Print"), no)
  put_answer("a2", 2L, Completed("Print"), yes)
  // The last two at one moment, and by the clock the third is the first of all: only the number tells.
  put_answer("a3", 0L, Completed("Print"), yes)
  put_answer("a4", 0L, Failed("Print"), no)
  let before = async fn(id : String) {
    within(driver, tx => standing(tx, tables, process="Print", host~, before=id))
  }
  within(driver, tx => conclude(tx, tables, "a1", Done, at=4L))
  within(driver, tx => conclude(tx, tables, "a2", GaveUp, at=4L))
  assert_eq(before("a1"), None)
  assert_eq(
    before("a2"),
    Some({ received: "a1", completed: false, conclusion: Some(Done), }),
  )
  // What says the same again is not what it stands against.
  assert_eq(
    before("a3"),
    Some({ received: "a1", completed: false, conclusion: Some(Done), }),
  )
  assert_eq(
    before("a4"),
    Some({ received: "a3", completed: true, conclusion: None, }),
  )
  // One that somebody has closed does not count.
  within(driver, tx => conclude(tx, tables, "a3", Closed("asked them"), at=5L))
  assert_eq(
    before("a4"),
    Some({ received: "a2", completed: true, conclusion: Some(GaveUp), }),
  )
  let other = within(driver, tx => {
    standing(tx, tables, process="Print", host=key("Post", "p2"), before="a4")
  })
  assert_eq(other, None)
  // The other side may write a name into its message.
  let rows = driver.query(
    "SELECT \"id\" FROM \"_Received_\" WHERE \"cells\" LIKE '%Annabel%'",
    [],
  )
  assert_eq(rows.length(), 0)
}

///|
async test "sqlite: which answer another one stands against" {
  on_sqlite(one_answer_and_the_next)
}

///|
async test "postgres: which answer another one stands against" {
  on_postgres(one_answer_and_the_next)
}

///|
/// A table with a column of every type that is personal data, each given and none that may be absent.
fn all_personal() -> @plan.Program {
  let types : Array[(String, @plan.TypePlan)] = [
    ("text", Text(0, 9)),
    ("whole", Int),
    ("yes", Bool),
    ("time", Time),
    ("span", Span),
    ("price", Decimal(18, 2)),
    ("json", Json),
    ("photo", Blob),
    ("near", Vector(2)),
    ("one", OneOf(["glad"])),
    ("all", List(Text(0, 9))),
    ("record", record([("a", Text(0, 9))])),
  ]
  // Each where it has to be there, and where it may be missing.
  for t in types.copy() {
    types.push(("maybe_\{t.0}", Opt(t.1)))
  }
  let whose : @plan.OwnerPlan = {
    path: { from: "Human", hops: [], column: "id", ty: Id("Human"), },
    to: "Human",
    shared: false,
    once: false,
  }
  {
    ..@plan.Program::empty(),
    fingerprint: "all",
    entities: [
      {
        name: "Human",
        columns: [
          ..types.map(t => @plan.ColumnPlan::{
            name: t.0,
            ty: Personal(t.1, false),
            how: Mutable,
            owners: [whose],
            group: None,
          }),
          // Seen by him, and not his.
          {
            name: "shared",
            ty: Personal(Text(0, 9), false),
            how: Mutable,
            owners: [{ ..whose, shared: true, }],
            group: None,
          },
        ],
        projects: None,
      },
      {
        name: "Note",
        columns: [
          {
            name: "of",
            ty: Opt(Id("Human")),
            how: Mutable,
            owners: [],
            group: None,
          },
        ],
        projects: None,
      },
      {
        name: "Line",
        columns: [
          { name: "note", ty: Id("Note"), how: Link, owners: [], group: None, },
          {
            // His by way of the note.
            name: "words",
            ty: Personal(Text(0, 99), false),
            how: Mutable,
            owners: [
              {
                path: {
                  from: "Line",
                  hops: [{ via: "note", to: "Note", maybe: false, now: true, }],
                  column: "of",
                  ty: Id("Human"),
                },
                to: "Human",
                shared: false,
                once: false,
              },
            ],
            group: None,
          },
        ],
        projects: None,
      },
    ],
  }
}

///|
async fn every_type_is_erased(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, all_personal())
  let shelf : Shelf = { there: Map([]), fails: false, }
  let keeping : Keeping = {
    cap: @kernel.Cap::mint(),
    driver,
    blobs: Some(shelf),
    clock: () => 7L,
  }
  let photo = tables.put_blob(keeping, () => "a-key", None, "image/png", b"x")
  let human : @plan.Cells = {
    "text": Text("t"),
    "whole": Int(1L),
    "yes": Bool(true),
    "time": Int(1L),
    "span": Int(1L),
    "price": Int(1L),
    "json": Text("[1]"),
    "photo": photo,
    "near": Floats([1.0, 0.5]),
    "one": Text("glad"),
    "all": Many([Text("a")]),
    "record": One({ "a": Text("b") }),
  }
  for name, value in human.copy() {
    human["maybe_\{name}"] = value
  }
  human["shared"] = Text("s")
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Human", "u1", human),
        born("Note", "n1", { "of": Text("u1") }),
        born("Note", "n2", { "of": Null }),
        born("Line", "l1", { "note": Text("n1"), "words": Text("his") }),
        born("Line", "l2", { "note": Text("n2"), "words": Text("nobody's") }),
      ]),
    ),
    "done",
  )
  // JSON that says the same in other words is no change.
  let same_words = landed(driver, tables, event("e9"), [
    changed("Human", "u1", human, { "json": Text("[1.0]") }),
  ])
  guard same_words is Ok(done) else { fail(outcome(same_words)) }
  assert_eq(done.wrote, [])
  let him : Owner = { kind: "Human", id: "u1", }
  let his = within(driver, tx => rows_of(tx, tables, [him]))
  let columns = human.keys().filter(n => n != "shared").collect()
  assert_eq(his, [(key("Human", "u1"), columns), (key("Line", "l1"), ["words"])])
  let gone : @plan.Cells = Map([])
  for name in columns {
    gone[name] = Gone
  }
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e2"),
        [
          changed("Human", "u1", human, gone),
          changed("Line", "l1", { "note": Text("n1"), "words": Text("his") }, {
            "words": Gone,
          }),
        ],
        erased=[him],
      ),
    ),
    "done",
  )
  assert_eq(
    stored_in(driver, tables, "Human", "u1").cells,
    with_cells(human, gone),
  )
  // The object goes with it, at once.
  assert_eq(tables.blob_round(keeping, @run.Halt::new()).did, 1)
  assert_eq(shelf.there.length(), 0)
}

///|
async test "sqlite: a value of any type is erased" {
  on_sqlite(every_type_is_erased)
}

///|
async test "postgres: a value of any type is erased" {
  on_postgres(every_type_is_erased)
}

///|
async fn texts_in_order(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let titles = ["B", "a", "a b", "ab", "z", "\u{E9}", "\u{FFFD}", "\u{1F600}"]
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e1"),
        titles.mapi((i, t) => born("Board", "b\{i}", a_board(t, 0L))),
      ),
    ),
    "done",
  )
  let rows = driver.query(
    "SELECT \"title\" FROM \"Board\" ORDER BY \"title\"",
    [],
  )
  assert_eq(rows.map(r => r.get_at(0)), titles.map(t => Some(Text(t))))
}

///|
async test "sqlite: texts are in the order of their characters" {
  on_sqlite(texts_in_order)
}

///|
async test "postgres: texts are in the order of their characters" {
  on_postgres(texts_in_order)
}

///|
async test "postgres: a row that is put aside does not keep others from pointing at it" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    let (ann, bob) = (a_person("Ann"), a_person("Bob"))
    assert_eq(
      outcome(
        landed(driver, tables, event("e1"), [
          born("Person", "u1", ann),
          born("Person", "u2", bob),
          born("Board", "b1", a_board("sea", 0L)),
        ]),
      ),
      "done",
    )
    within(driver, async fn(tx) {
      let _ = tables.land_in(
        tx,
        asked_whose(tx, tables, {
          held: @hold.Held::none(tx),
          event: event("e2"),
          writes: [
            changed("Person", "u1", ann, { "name": Text("Bob") }),
            changed("Person", "u2", bob, { "name": Text("Ann") }),
          ],
          personal: [],
          requests: [],
          concludes: None,
          whose: Whose::nobody(),
          erased: [],
          troubles: [],
          fired: [],
          births: Map([]),
        }),
        every_lock,
        false,
      )
      // Another session, while this one is not over.
      @async.with_timeout(5000, () => {
        assert_eq(
          outcome(
            landed(driver, tables, event("e3"), [
              born("Post", "p1", a_post("b1", "u1", "x")),
            ]),
          ),
          "done",
        )
      })
    })
  })
}

///|
async test "postgres: an object is not taken away while a row comes to have it" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    let shelf : Shelf = { there: Map([]), fails: false, }
    let keeping : Keeping = {
      cap: @kernel.Cap::mint(),
      driver,
      blobs: Some(shelf),
      clock: () => Day,
    }
    let photo = tables.put_blob(
      { ..keeping, clock: () => 0L, },
      () => "a-key",
      None,
      "image/png",
      b"x",
    )
    @async.with_task_group(fn(group) {
      let landed_ : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
      group.spawn_bg(async fn() {
        within(driver, async fn(tx) {
          let _ = tables.land_in(
            tx,
            asked_whose(tx, tables, {
              held: @hold.Held::none(tx),
              event: event("e1"),
              writes: [
                born("Person", "u1", a_person("Ann")),
                born("Board", "b1", a_board("sea", 0L)),
                born(
                  "Post",
                  "p1",
                  with_cells(a_post("b1", "u1", "x"), { "photo": photo }),
                ),
              ],
              personal: [],
              requests: [],
              concludes: None,
              whose: Whose::nobody(),
              erased: [],
              troubles: [],
              fired: [],
              births: Map([]),
            }),
            every_lock,
            false,
          )
          landed_.put(())
          @async.sleep(300)
        })
      })
      group.spawn_bg(async fn() {
        landed_.get()
        assert_eq(tables.blob_round(keeping, @run.Halt::new()).did, 0)
      })
    })
    assert_eq(shelf.there.length(), 1)
    assert_eq(tables.blob_body(keeping, "a-key"), Some(b"x"))
  })
}

///|
async test "postgres: of two that hand in one report at once only one is new" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    let said : Array[Kept] = []
    @async.with_task_group(fn(group) {
      let first : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
      group.spawn_bg(async fn() {
        within(driver, async fn(tx) {
          said.push(keep(tx, tables, report("r1")))
          first.put(())
          @async.sleep(300)
        })
      })
      group.spawn_bg(async fn() {
        first.get()
        let kept = within(driver, tx => {
          keep(tx, tables, { ..report("r2"), their_key: Some("their r1"), })
        })
        said.push(kept)
      })
    })
    assert_eq(said, [New, Same("r1", None)])
  })
}

///|
async test "postgres: two dispatches never have one number" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    let given : Array[Int64] = []
    @async.with_task_group(fn(group) {
      for _ in 0..<8 {
        group.spawn_bg(async fn() {
          let n = within(driver, async fn(tx) {
            let n = next_number(@hold.Held::none(tx), tables, "Post", "nr", {
              "board": Text("b1"),
            })
            @async.sleep(10)
            n
          })
          given.push(n)
        })
      }
    })
    given.sort()
    assert_eq(given, [1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L])
  })
}

///|
async fn a_key_among_states(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, seats())
  let sad = (id : String) => {
    a_seat(id, { "room": Text("r"), "mood": Text("sad") })
  }
  let glad = (id : String) => a_seat(id, { "room": Text("r") })
  let done_with = async fn(id : String, writes : Array[Write]) {
    outcome(landed(driver, tables, event(id), writes))
  }
  // Two that are outside have the same.
  assert_eq(
    done_with("e1", [
      born("Seat", "s1", sad("s1")),
      born("Seat", "s2", sad("s2")),
    ]),
    "done",
  )
  let comes_in = (id : String) => {
    changed("Seat", id, sad(id), { "mood": Text("glad") })
  }
  let goes_out = (id : String) => {
    changed("Seat", id, glad(id), { "mood": Text("sad") })
  }
  assert_eq(done_with("e2", [comes_in("s1")]), "done")
  assert_eq(
    done_with("e3", [comes_in("s2")]),
    "seat_taken at Seat.key(room, place)",
  )
  // One goes out and the other comes in, in one dispatch, and in either order.
  assert_eq(done_with("e4", [goes_out("s1"), comes_in("s2")]), "done")
  assert_eq(done_with("e5", [comes_in("s1"), goes_out("s2")]), "done")
  // The old one is over and a new one is born with its key; one is removed for a new one.
  assert_eq(
    done_with("e6", [born("Seat", "s3", glad("s3")), goes_out("s1")]),
    "done",
  )
  assert_eq(
    done_with("e7", [
      born("Seat", "s4", glad("s4")),
      removed("Seat", "s3", glad("s3")),
    ]),
    "done",
  )
  assert_eq(count_of(driver, "\"Seat\" WHERE \"mood\" = 'glad'"), 1L)
  assert_eq(count_of(driver, "\"Seat\" WHERE \"_aside\" = 1"), 0L)
}

///|
async test "sqlite: a key among states is had on coming in, and given up on going out" {
  on_sqlite(a_key_among_states)
}

///|
async test "postgres: a key among states is had on coming in, and given up on going out" {
  on_postgres(a_key_among_states)
}

///|
/// A whole number that no floating point number is, everywhere the kernel keeps something of its own.
async fn a_whole_number_stays(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let n = 9007199254740993L
  let sea = a_board("sea", 0L)
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        {
          ..event("e1"),
          payload: { "n": Int(n) },
          settings: { "most": Int(n) },
          once_key: Some("once"),
        },
        [
          born("Person", "u1", a_person("Ann")),
          born("Board", "b1", sea),
          born("Post", "p1", a_post("b1", "u1", "x")),
        ],
        requests=[
          {
            process: "Print",
            host: key("Post", "p1"),
            entry: 1,
            content: { "n": Int(n) },
          },
        ],
      ),
    ),
    "done",
  )
  assert_eq(
    outcome(
      landed(driver, tables, event("e2"), [
        changed("Board", "b1", sea, { "posts": Int(n) }, adds={
          "posts": Int(n),
        }),
        changed("Post", "p1", a_post("b1", "u1", "x"), { "nr": Int(n) }),
      ]),
    ),
    "done",
  )
  assert_eq(stored_in(driver, tables, "Board", "b1").cells["posts"], Int(n))
  let again = within(driver, tx => event_by_once(tx, tables, "once"))
  guard again is Some(e) else { fail("no event") }
  assert_eq((e.row.payload["n"], e.row.settings["most"]), (Int(n), Int(n)))
  let r = report("r1")
  r.cells["number"] = Int(n)
  assert_eq(within(driver, tx => keep(tx, tables, r)), New)
  let back = within(driver, tx => received(tx, tables, "r1"))
  assert_eq(back.map(b => b.cells["number"]), Some(Int(n)))
  for kept in ["\"_Request_\" WHERE \"content\"", "\"_Change_\" WHERE \"now\""] {
    assert_true(count_of(driver, "\{kept} LIKE '%\{n}%'") >= 1L, msg=kept)
  }
}

///|
async test "sqlite: a whole number stays the same wherever it is kept" {
  on_sqlite(a_whole_number_stays)
}

///|
async test "postgres: a whole number stays the same wherever it is kept" {
  on_postgres(a_whole_number_stays)
}

///|
async fn a_birth_is_kept(driver : &@driver.DatabaseDriver) -> Unit {
  let plan = seats()
  let tables = opened(driver, {
    ..plan,
    limits: [
      limits("Seat", [{ ..key_of(["phone"], "phone_taken"), replays: true, }]),
    ],
  })
  let row = key("Seat", "s1")
  let first = a_seat("s1", {})
  assert_eq(
    outcome(
      landed(driver, tables, { ..event("e1"), done_at: 70L, }, [
        born("Seat", "s1", first),
      ]),
    ),
    "done",
  )
  assert_eq(
    outcome(
      landed(driver, tables, { ..event("e2"), done_at: 80L, }, [
        changed("Seat", "s1", first, { "room": Text("r") }),
      ]),
    ),
    "done",
  )
  // One that something else has become of already when it is landed.
  assert_eq(
    outcome(
      landed(
        driver,
        tables,
        event("e3"),
        [born("Seat", "s3", a_seat("s3", { "room": Text("new") }))],
        births=Map([(key("Seat", "s3"), a_seat("s3", {}))]),
      ),
    ),
    "done",
  )
  let births = within(driver, tx => {
    births_of(tx, tables, "Seat", ["s1", "s2", "s3"])
  })
  for id in ["s1", "s3"] {
    let now = stored_in(driver, tables, "Seat", id)
    assert_eq(births[id].cells(now, ["room"]), a_seat(id, {}))
    assert_eq(births[id].cells(now, []), now.cells)
  }
  assert_eq(births.get(row.id).map(b => b.at), Some(70L))
  assert_false(births.contains("s2"))
}

///|
async test "sqlite: when a row was born is kept for a key that replays" {
  on_sqlite(a_birth_is_kept)
}

///|
async test "postgres: when a row was born is kept for a key that replays" {
  on_postgres(a_birth_is_kept)
}

///|
async fn a_refusal_writes_nothing(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let (ann, bob) = (a_person("Ann"), a_person("Bob"))
  assert_eq(
    outcome(
      landed(driver, tables, event("e1"), [
        born("Person", "u1", ann),
        born("Person", "u2", bob),
        born("Board", "b1", a_board("sea", 0L)),
        born("Post", "p1", a_post("b1", "u1", "x")),
      ]),
    ),
    "done",
  )
  let nick = changed("Person", "u2", bob, { "nick": Text("Bobby") })
  for
    wrong in [
      (born("Person", "u7", ann), "name_taken at Person.key(name)"),
      (born("Post", "p2", a_post("b9", "u1", "x")), "not_found at Post.board"),
      (removed("Person", "u1", ann), "still_referenced at Post.by"),
    ] {
    // Whoever catches it goes on in the same transaction, and finds everything as it was.
    within(driver, async fn(tx) {
      let landing : Landing = {
        held: @hold.Held::none(tx),
        event: event("e2"),
        writes: [nick, wrong.0],
        personal: [],
        requests: [],
        concludes: None,
        whose: Whose::nobody(),
        erased: [],
        troubles: [],
        fired: [],
        births: Map([]),
      }
      let told = try
        tables.land_in(tx, asked_whose(tx, tables, landing), every_lock, false)
      catch {
        @run.Stop::Refused(why, at~, ..) => "\{why.code} at \{at}"
        err => raise err
      } noraise {
        _ => "done"
      }
      assert_eq(told, wrong.1)
      let rows = tx.query(
        "SELECT COUNT(*) FROM \"Person\" WHERE \"nick\" IS NOT NULL",
        [],
      )
      assert_eq(rows.map(r => r.get_at(0)), [Some(Int(0L))])
    })
  }
}

///|
async test "sqlite: what is refused has written nothing" {
  on_sqlite(a_refusal_writes_nothing)
}

///|
async test "postgres: what is refused has written nothing" {
  on_postgres(a_refusal_writes_nothing)
}

///|
test "a number of JSON is what it says" {
  let alike = (a : String, b : String) => same(Json, Text(a), Text(b))
  for
    pair in [
      ("1", "1.0"),
      ("100", "1e2"),
      ("-0", "0.00"),
      ("{\"a\":1,\"b\":2}", "{\"b\":2.0,\"a\":1}"),
    ] {
    assert_true(alike(pair.0, pair.1), msg=pair.0)
  }
  for
    pair in [
      ("9007199254740992", "9007199254740993"),
      ("1e400", "2e400"),
      ("1e-400", "0"),
      ("1e9999999999999999", "2e9999999999999999"),
      ("1e-9999999999999999", "0"),
      ("1", "\"1\""),
      ("[1,2]", "[2,1]"),
      ("{\"a\":null}", "{}"),
    ] {
    assert_false(alike(pair.0, pair.1), msg=pair.0)
  }
}

///|
async fn a_key_with_a_name_in_it(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let ann : Owner = { kind: "Person", id: "u1", }
  let bob : Owner = { kind: "Person", id: "u2", }
  let put_event = async fn(
    id : String,
    cause : @plan.RootKey,
    item : String,
    owner : Owner,
  ) {
    let e : EventRow = {
      ..event(id),
      cause,
      once_key: Some("key of \{id}"),
      payload_digest: Some("digest of \{id}"),
    }
    let personal : Array[PersonalItem] = [
      { item, value: Text("a name"), owner, },
    ]
    assert_eq(outcome(landed(driver, tables, e, [], personal~)), "done")
  }
  put_event("e1", Asked("Tell"), "to.name", ann)
  put_event("e2", Asked("Tell"), "topic", ann)
  put_event("e3", Asked("Tell"), "to", bob)
  put_event("e4", Asked("Do"), "to", ann)
  // The key is of another version of the application: it goes, too.
  put_event("e5", Asked("Gone by now"), "to", ann)
  assert_eq(
    outcome(landed(driver, tables, event("e6"), [], erased=[ann])),
    "done",
  )
  // What comes after it is not kept in this way either.
  put_event("e7", Asked("Tell"), "to", ann)
  put_event("e8", Asked("Tell"), "why", ann)
  let rows = driver.query(
    "SELECT \"id\", \"once_key\", \"payload_digest\" FROM \"_Event_\" ORDER BY \"id\"",
    [],
  )
  assert_eq(rows.map(r => r.values), [
    [Text("e1"), Null, Null],
    [Text("e2"), Text("key of e2"), Null],
    [Text("e3"), Text("key of e3"), Text("digest of e3")],
    [Text("e4"), Text("key of e4"), Null],
    [Text("e5"), Null, Null],
    [Text("e6"), Null, Null],
    [Text("e7"), Null, Null],
    [Text("e8"), Text("key of e8"), Null],
  ])
  // The same request once more is one nobody has heard of, and is done.
  let known = async fn(id : String) {
    within(driver, tx => event_by_once(tx, tables, "key of \{id}")) is Some(_)
  }
  assert_eq((known("e1"), known("e2")), (false, true))
  assert_eq(
    outcome(
      landed(driver, tables, { ..event("e9"), once_key: Some("key of e1"), }, []),
    ),
    "done",
  )
}

///|
async test "sqlite: a key with the name of somebody in it goes with him" {
  on_sqlite(a_key_with_a_name_in_it)
}

///|
async test "postgres: a key with the name of somebody in it goes with him" {
  on_postgres(a_key_with_a_name_in_it)
}

///|
async fn no_number_after_the_last(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let next = async fn() {
    try
      within(driver, tx => {
        next_number(@hold.Held::none(tx), tables, "Post", "nr", {
          "board": Text("b1"),
        })
      })
    catch {
      @run.Stop::Broken(_) => "broken"
      err => raise err
    } noraise {
      n => n.to_string()
    }
  }
  assert_eq(next(), "1")
  let _ = driver.execute(
    "UPDATE \"_Number_\" SET \"last\" = 9223372036854775806",
    [],
  )
  assert_eq(next(), "9223372036854775807")
  assert_eq(next(), "broken")
  assert_eq(next(), "broken")
}

///|
async test "sqlite: after the last number there is none" {
  on_sqlite(no_number_after_the_last)
}

///|
async test "postgres: after the last number there is none" {
  on_postgres(no_number_after_the_last)
}

///|
async test "postgres: of two that say the same against an earlier report only one is kept" {
  on_postgres(async fn(driver) {
    let tables = opened(driver, club())
    let other = (id : String) => {
      let r = { ..report(id), their_key: Some("their r1"), }
      r.cells["number"] = Int(77L)
      r
    }
    assert_eq(within(driver, tx => keep(tx, tables, report("r1"))), New)
    let said : Array[Kept] = []
    @async.with_task_group(fn(group) {
      let first : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
      group.spawn_bg(async fn() {
        within(driver, async fn(tx) {
          said.push(keep(tx, tables, other("r2")))
          first.put(())
          @async.sleep(300)
        })
      })
      group.spawn_bg(async fn() {
        first.get()
        said.push(within(driver, tx => keep(tx, tables, other("r3"))))
      })
    })
    assert_eq(said, [Other("r1"), Same("r2", Some(Differs))])
    assert_eq(count_of(driver, "\"_Received_\""), 2L)
  })
}

///|
/// What is told of one thing, one after the other, and what becomes of it.
async fn answers_that_turn(driver : &@driver.DatabaseDriver) -> Unit {
  let tables = opened(driver, club())
  let host = key("Post", "p1")
  let mut at = 0L
  let told = async fn(id : String, thing : String, says : String) {
    at += 1L
    let failed = says.has_prefix("no")
    let r : Received = {
      ..report(id),
      cause: if failed {
        Failed("Print")
      } else {
        Completed("Print")
      },
      their_key: Some(thing),
      at,
      cells: if failed {
        { "code": Text(says), "message": Text("") }
      } else {
        with_cells(report(id).cells, { "number": Int(says.length().to_int64()) })
      },
    }
    within(driver, tx => keep(tx, tables, r))
  }
  let ends = async fn(id : String, conclusion : Conclusion) {
    within(driver, tx => conclude(tx, tables, id, conclusion, at~))
  }
  let before = async fn(id : String) {
    within(driver, tx => standing(tx, tables, process="Print", host~, before=id)).map(s => {
        s.received
      },
    )
  }
  // No, yes, and no in other words: each takes back the one before.
  assert_eq(told("a1", "A", "no"), New)
  ends("a1", Done)
  assert_eq(told("a2", "A", "yes"), New)
  assert_eq(before("a2"), Some("a1"))
  ends("a2", Done)
  assert_eq(told("a3", "A", "no more"), New)
  assert_eq(before("a3"), Some("a2"))
  // The very same as one before it is that one, whatever was said since.
  assert_eq(told("a4", "A", "no"), Same("a1", Some(Done)))
  assert_eq(told("a5", "A", "yes"), Same("a2", Some(Done)))
  assert_eq(told("a6", "A", "no more"), Same("a3", None))
  // One that does not agree is held against the last that counts, and does not count itself.
  assert_eq(told("a7", "A", "no way"), Other("a3"))
  assert_eq(told("a8", "A", "no way"), Same("a7", Some(Differs)))
  assert_eq(told("a9", "A", "yes, yes"), New)
  assert_eq(before("a9"), Some("a3"))
  // Closed, it is as if it had not been told, but for the very same.
  let _ = driver.execute("DELETE FROM \"_Received_\"", [])
  assert_eq(told("b1", "B", "yes"), New)
  ends("b1", Closed("a mistake of theirs"))
  assert_eq(
    told("b2", "B", "yes"),
    Same("b1", Some(Closed("a mistake of theirs"))),
  )
  assert_eq(told("b3", "B", "yes, all"), New)
  assert_eq(before("b3"), None)
  // Another thing is none of this.
  assert_eq(told("c1", "C", "yes"), New)
  // An answer may have in it what a failure has. Done and failed are not the same for that.
  let program = club()
  let echo : @plan.ProcessPlan = {
    ..program.processes[0],
    name: "Echo",
    receipt: [
      item("code", Text(0, 9)),
      item("message", Personal(Text(0, 9), false)),
    ],
  }
  let tables = Tables::new(
    { ..program, processes: [..program.processes, echo], },
    driver.dialect(),
  )
  let echoed = async fn(id : String, cause : @plan.RootKey) {
    at += 1L
    let r : Received = {
      ..report(id),
      cause,
      their_key: Some("D"),
      at,
      cells: { "code": Text("x"), "message": Text("y") },
    }
    within(driver, tx => keep(tx, tables, r))
  }
  assert_eq(echoed("d1", Completed("Echo")), New)
  assert_eq(echoed("d2", Failed("Echo")), New)
  assert_eq(echoed("d3", Completed("Echo")), Same("d1", None))
}

///|
async test "sqlite: an answer is taken back, told again, or does not agree" {
  on_sqlite(answers_that_turn)
}

///|
async test "postgres: an answer is taken back, told again, or does not agree" {
  on_postgres(answers_that_turn)
}

///|
async fn the_key_of_a_report(driver : &@driver.DatabaseDriver) -> Unit {
  let program = club()
  let tables = opened(driver, {
    ..program,
    asks: program.asks.map(a => {
      if a.name == "Tell" {
        { ..a, items: [item("nr", Int)], }
      } else {
        a
      }
    }),
  })
  let ann : Owner = { kind: "Person", id: "u1", }
  let put_report = async fn(id : String, item : String) {
    let r : Received = {
      id,
      cause: Asked("Tell"),
      host: None,
      their_key: Some("key of \{id}"),
      at: 1L,
      by: [],
      cells: { "nr": Int(1L) },
    }
    assert_eq(within(driver, tx => keep(tx, tables, r)), New)
    assert_eq(
      outcome(
        landed(
          driver,
          tables,
          { ..event("of \{id}"), cause: Asked("Tell"), received: Some(id), },
          [],
          personal=[{ item, value: Text("Annabel"), owner: ann, }],
          concludes=(id, Done),
        ),
      ),
      "done",
    )
  }
  put_report("r1", "to")
  put_report("r2", "topic")
  // Another with the key of the first, which was not done as it says something else.
  let other : Received = {
    id: "r1 again",
    cause: Asked("Tell"),
    host: None,
    their_key: Some("key of r1"),
    at: 2L,
    by: [],
    cells: { "nr": Int(2L) },
  }
  assert_eq(within(driver, tx => keep(tx, tables, other)), Other("r1"))
  assert_eq(
    outcome(landed(driver, tables, event("e"), [], erased=[ann])),
    "done",
  )
  // One that is done only after she is gone.
  put_report("r3", "to")
  let rows = driver.query(
    "SELECT \"id\", \"their_key\" FROM \"_Received_\" ORDER BY \"id\"",
    [],
  )
  assert_eq(rows.map(r => r.values), [
    [Text("r1"), Null],
    [Text("r1 again"), Null],
    [Text("r2"), Text("key of r2")],
    [Text("r3"), Null],
  ])
}

///|
async test "sqlite: the key of a report goes with whom it tells of" {
  on_sqlite(the_key_of_a_report)
}

///|
async test "postgres: the key of a report goes with whom it tells of" {
  on_postgres(the_key_of_a_report)
}

///|
test "the same thing told again, with another code and another moment" {
  let column = (name : String, ty : @plan.TypePlan, how : @plan.How) => @plan.ColumnPlan::{
    name,
    ty,
    how,
    owners: [],
    group: None,
  }
  let tables = Tables::new(
    {
      ..@plan.Program::empty(),
      entities: [
        {
          name: "Pass",
          columns: [
            column("code", Text(0, 9), Fixed),
            column("until", Opt(Time), Fixed),
            column("rest", Json, Fixed),
            column("nr", Int, Fixed),
            column("uses", Int, Derived),
            column("by", Id("Person"), Caller("Person")),
          ],
          projects: None,
        },
      ],
      limits: [{ ..limits("Pass", []), sequences: [("nr", [])], }],
    },
    Sqlite,
  )
  let row = (code : String, until : Int64, rest : String, given : Int64) => {
    let out : @plan.Cells = {
      "code": Text(code),
      "until": Int(until),
      "rest": Text(rest),
      "nr": Int(given),
      "uses": Int(given),
      "by": Text("u\{given}"),
    }
    out
  }
  let old = row("abc", 1100L, "[1]", 1L)
  let alike = (
    new : @plan.Cells,
    decided : Array[String],
    codes : Array[String],
    times : Array[Int64],
  ) => {
    tables.told_again(
      { entity: "Pass", now: 5000L, decided, codes, times, },
      old~,
      born=1000L,
      new~,
    )
  }
  // Born at 1000 and good for 100; now it is 5000.
  let again = row("xyz", 5100L, "[1.0]", 2L)
  assert_true(alike(again, ["code", "until"], ["code"], []))
  // A code that was asked for, and one a rule has made.
  assert_false(alike(again, ["code", "until"], [], []))
  assert_false(alike(again, ["until"], ["code"], []))
  // A moment that a rule has worked out, or that was in the payload, is compared as it is.
  assert_false(alike(again, ["code"], ["code"], []))
  assert_false(alike(again, ["code", "until"], ["code"], [5100L]))
  assert_true(alike(row("abc", 1100L, "[1]", 2L), ["until"], [], [1100L]))
  // Another span, and another content.
  assert_false(
    alike(row("abc", 5101L, "[1]", 2L), ["code", "until"], ["code"], []),
  )
  assert_false(
    alike(row("abc", 5100L, "[2]", 2L), ["code", "until", "rest"], ["code"], []),
  )
}

///|
/// The next number of one group.
async fn next_number(
  held : @hold.Held,
  tables : Tables,
  entity : String,
  column : String,
  within : @plan.Cells,
) -> Int64 raise @run.Stop {
  draw_numbers(held, tables, [{ entity, column, within, }], [1])[0]
}
