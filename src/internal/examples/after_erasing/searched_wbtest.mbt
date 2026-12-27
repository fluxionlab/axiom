///|
/// Every place of the database in which this word stands: the table and the column.
async fn places(t : @trial.Trial, word : String) -> Array[String] {
  let driver = t.under().env.driver
  let tables = driver.query(
    match driver.dialect() {
      Sqlite =>
        "SELECT \"name\" FROM sqlite_master WHERE \"type\" = 'table' ORDER BY \"name\""
      Postgres =>
        "SELECT table_name::text FROM information_schema.tables WHERE table_schema = current_schema() ORDER BY 1"
    },
    [],
  )
  let out = []
  for table in tables {
    guard table.get_at(0) is Some(Text(name)) else { fail("a table") }
    for row in driver.query("SELECT * FROM \"\{name}\"", []) {
      for i, value in row.values {
        let text = match value {
          Text(s) => s
          other => @debug.to_string(other)
        }
        let at = "\{name}.\{row.columns[i]}"
        if text.contains(word) && !out.contains(at) {
          out.push(at)
        }
      }
    }
  }
  out
}

///|
async fn told(f : async () -> Unit) -> String {
  f() catch {
    @m.Refused(code~, ..) => return code
    @app.Broken(why) => return why
    error => return "\{error}"
  }
  "done"
}

///|
fn his(word : String) -> @m.Personal[String?] {
  @m.Personal::of(Some(word))
}

///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
async fn opened(store : @app.Store, module_ : @m.Module) -> @trial.Trial {
  @trial.Trial::open([module_], store~, starts_at=start) catch {
    @app.Rejected(found) => fail(found.map(f => "\{f}").join("\n"))
  }
}

///|
async fn somebody(t : @trial.Trial, name : String) -> @m.Id[Guest] {
  t.seed(guest, [
    @trial.holds(guest.f.name, his(name)),
    @trial.holds(guest.f.presence, Here),
    @trial.holds(guest.f.going, Asking),
  ])
}

///|
async fn erased(t : @trial.Trial, him : @m.Id[Guest]) -> Unit {
  ignore(
    t
    .app()
    .dispatch(leaves, by=t.door().system("the desk"), [leaves.f.guest.to(him)]),
  )
}

///|
/// What each word stands for, and where it stands before he is erased. Afterwards it stands nowhere.
let words_of_his : Array[(String, String, Array[String])] = [
  ("his name", "w-name", ["Guest.name"]),
  (
    "given at birth, copied by a rule, in a payload, in a key and sent",
    "w-fixed",
    ["Copy.says", "Note.fixed", "_Personal_.value"],
  ),
  ("in a record of a list in a payload", "w-line", ["_Personal_.value"]),
  ("in a payload, and nobody says whose it is", "w-noted", []),
  ("reported, and written over since", "w-says-one", ["_Personal_.value"]),
  (
    "reported, and computed from",
    "w-says-two",
    ["Note.changed", "_Personal_.value"],
  ),
  ("reported, and left for somebody", "w-says-left", ["_Personal_.value"]),
  (
    "reported, into a column a rule fills",
    "w-fills-two",
    ["Note.filled", "_Personal_.value"],
  ),
  // A secret is kept only as long as something is to be done with it.
  ("a secret that is reported, and done", "w-pin-two", []),
  (
    "a secret that is reported, and left for somebody",
    "w-pin-left",
    ["_Personal_.value"],
  ),
  ("answered, and done", "w-answer-done", []),
  ("answered, and left for somebody", "w-answer-left", ["_Personal_.value"]),
  (
    "a secret that is answered, and left for somebody",
    "w-answer-pin-left",
    ["_Personal_.value"],
  ),
  (
    "said of a failure, and left for somebody",
    "w-message-left",
    ["_Personal_.value"],
  ),
]

///|
async fn whatever_was_his(store : @app.Store) -> Unit {
  let t = opened(store, all)
  let by = t.door().system("the desk")
  let ann = somebody(t, "w-name")
  let mut letter = 0L
  let takes_one = async fn(nr : Int64, word : String) {
    t
    .app()
    .dispatch(takes, by~, [
      takes.f.guest.to(ann),
      takes.f.nr.to(nr),
      takes.f.fixed.to(@m.Personal::of("w-fixed-\{word}")),
      takes.f.lines.to([
        line.of([line.f.says.to(@m.Personal::of("w-line-\{word}"))]),
      ]),
      takes.f.noted.to(his("w-noted-\{word}")),
    ])
    .born(note)[0]
  }
  let edit = async fn(
    one : @m.Id[Note],
    word : String,
    refused : Bool,
    rings : @m.Time?,
  ) {
    letter += 1L
    told(() => {
      ignore(
        t
        .app()
        .dispatch(edits, by~, [
          edits.f.letter.to(letter),
          edits.f.note.to(one),
          edits.f.says.to(his("w-says-\{word}")),
          edits.f.fills.to(his("w-fills-\{word}")),
          edits.f.pin.to(@m.Personal::of(@m.Secret::of("w-pin-\{word}"))),
          edits.f.rings.to(rings),
          edits.f.refused.to(refused),
        ]),
      )
    })
  }
  let says = async fn(one : @m.Id[Note], reply : @m.Reply[Said]) {
    told(() => t.answers(asks_him, one, reply))
  }
  let answer = (word : String, refused : Bool) => {
    @m.Reply::Completed([
      asks_him.f.who.to(ann),
      asks_him.f.says.to(@m.Personal::of("w-answer-\{word}")),
      asks_him.f.pin.to(@m.Personal::of(@m.Secret::of("w-answer-pin-\{word}"))),
      asks_him.f.refused.to(refused),
    ])
  }
  let one = takes_one(1L, "one")
  assert_eq(edit(one, "one", false, None), "done")
  assert_eq(edit(one, "two", false, None), "done")
  assert_eq(edit(one, "left", true, None), "not_yet")
  assert_eq(says(one, answer("done", false)), "done")
  assert_eq(says(takes_one(2L, "two"), answer("left", true)), "not_yet")
  assert_eq(
    says(takes_one(103L, "three"), Failed(code="no", message="w-message-left")),
    "not_yet",
  )
  // One is sent and nobody knows what became of it, one is not sent yet, and the timer of that one has gone off and was
  // refused.
  t.goes_silent(asks_him, takes_one(4L, "four"))
  assert_eq(edit(takes_one(5L, "five"), "timer", false, Some(start)), "done")
  t.pass(@m.minutes(1))
  // It is put down who has looked for what.
  let seen = t
    .app()
    .ask(looks, by=@m.not_signed_in, [
      looks.f.like.to(@m.Personal::of("w-looked-for")),
    ]).rows
  assert_eq(seen.length(), 5)
  for one in words_of_his {
    assert_eq((one.0, places(t, one.1)), (one.0, one.2))
  }
  assert_eq(places(t, "w-looked-for"), [])
  erased(t, ann)
  for one in words_of_his {
    assert_eq((one.0, places(t, one.1)), (one.0, []))
  }
  assert_eq(places(t, "w-"), [])
  t.close()
}

///|
async test "sqlite: whatever may carry something of his, none of it is left once he is erased" {
  whatever_was_his(@app.sqlite(":memory:"))
}

///|
async test "postgres: whatever may carry something of his, none of it is left once he is erased" {
  @bench.on_postgres("whatever_was_his", async fn(url) {
    whatever_was_his(@app.postgres(url))
  })
}
