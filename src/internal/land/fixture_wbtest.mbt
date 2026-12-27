// An application with a column of every type, two entities that refer to each other, one that refers
// to itself, and names that are as long as they may be or like those the kernel gives.

///|
pub(all) enum Mood {
  Glad
  Sad
}

///|
pub impl @m.Choice for Mood with fn text(self) {
  match self {
    Glad => "glad"
    Sad => "sad"
  }
}

///|
pub impl @m.State for Mood with fn next(self) {
  match self {
    Glad => [Sad]
    Sad => [Glad]
  }
}

///|
pub struct Person {
  name : @m.Field[Person, @m.Personal[String], @m.Mutable]
  nick : @m.Field[Person, @m.Personal[String?], @m.Mutable]
  best : @m.Field[Person, @m.Points[Pet]?, @m.Mutable]
  motto : @m.Field[Person, @m.Personal[String?], @m.Mutable]
}

///|
pub struct Pet {
  keeper : @m.Field[Pet, @m.Id[Person], @m.Link]
  mother : @m.Field[Pet, @m.Id[Pet]?, @m.Link]
  latest : @m.Field[Pet, @m.Points[Person]?, @m.Derived]
}

///|
let person_name : @m.Name[Person] = @m.name("Person")

///|
let pet_name : @m.Name[Pet] = @m.name("Pet")

///|
let person_pen : @m.Pen[Person] = @m.pen(person_name, c => {
  let nick = c.held_by_itself(
    c.mutable("nick", @m.personal(@m.opt(@m.text(least=0, most=200)))),
  )
  {
    name: c.held_by_itself(
      c.mutable("name", @m.personal(@m.text(least=1, most=200))),
    ),
    nick,
    best: c.mutable("best", @m.opt(@m.points_to(pet_name, why="moods change"))),
    motto: c.held_by_itself(
      c.mutable("motto", @m.personal(@m.opt(@m.text(least=0, most=4)))),
    ),
  }
})

///|
let person : @m.Entity[Person] = person_pen.entity()

///|
/// `latest` is computed: the reference it is taken from is what the database holds to a row.
let pet_pen : @m.Pen[Pet] = @m.pen(pet_name, c => {
  keeper: c.refers("keeper", person_name),
  mother: c.refers_opt("mother", pet_name),
  latest: c.derived(
    "latest",
    @m.opt(@m.points_to(person_name, why="who came last")),
  ),
})

///|
let pet : @m.Entity[Pet] = pet_pen.entity()

///|
let plain : @m.Type[String] = @m.not_personal(
  @m.text(least=0, most=2000),
  why="a word of the example",
)

///|
pub struct Every {
  text : @m.Field[Every, String, @m.Fixed]
  maybe : @m.Field[Every, String?, @m.Fixed]
  whole : @m.Field[Every, Int64, @m.Fixed]
  yes : @m.Field[Every, Bool, @m.Fixed]
  time : @m.Field[Every, @m.Time, @m.Fixed]
  span : @m.Field[Every, @m.Span, @m.Fixed]
  price : @m.Field[Every, @m.Decimal, @m.Fixed]
  json : @m.Field[Every, Json, @m.Fixed]
  photo : @m.Field[Every, @m.Blob, @m.Fixed]
  near : @m.Field[Every, @m.Vector, @m.Fixed]
  mood : @m.Field[Every, Mood, @m.Staged]
  one : @m.Field[Every, Mood, @m.Fixed]
  all : @m.Field[Every, Array[Int64?], @m.Fixed]
  code : @m.Field[Every, @m.Secret[String], @m.Fixed]
}

///|
let every_pen : @m.Pen[Every] = @m.pen(@m.name("Every"), c => {
  text: c.col("text", plain),
  maybe: c.col("maybe", @m.opt(plain)),
  whole: c.col("whole", @m.int),
  yes: c.col("yes", @m.bool),
  time: c.col("time", @m.time),
  span: c.col("span", @m.span),
  price: c.col("price", @m.decimal(18, 2)),
  json: c.col("json", @m.not_personal(@m.json, why="a word of the example")),
  photo: c.col("photo", @m.not_personal(@m.blob, why="a view of the sea")),
  near: c.col("near", @m.vector(3)),
  mood: c.state("mood", all=[Mood::Glad, Sad], born=[Glad]),
  one: c.col("one", @m.one_of([Mood::Glad, Sad])),
  all: c.col("all", @m.list(@m.opt(@m.int))),
  code: c.col("code", @m.secret(plain)),
})

///|
let every : @m.Entity[Every] = every_pen.entity()

///|
/// 63 letters, as many as a name may have.
let long : String = "a".repeat(63)

///|
pub struct Named {
  aside : @m.Field[Named, String, @m.Fixed]
  version : @m.Field[Named, String, @m.Fixed]
  event : @m.Field[Named, String, @m.Fixed]
  nick : @m.Field[Named, @m.Personal[String?], @m.Fixed]
  nick_erased : @m.Field[Named, String, @m.Fixed]
  long : @m.Field[Named, @m.Personal[String?], @m.Fixed]
  long_too : @m.Field[Named, @m.Id[Person], @m.Link]
}

///|
let named_pen : @m.Pen[Named] = @m.pen(@m.name("b".repeat(63)), c => {
  let nick = @m.personal(@m.opt(@m.text(least=0, most=200)))
  let who = c.refers("a".repeat(62) + "b", person_name)
  {
    aside: c.col("aside", plain),
    version: c.col("version", plain),
    event: c.col("event", plain),
    nick: c.held_by(c.col("nick", nick), who),
    nick_erased: c.col("nick_erased", plain),
    long: c.held_by(c.col(long, nick), who),
    long_too: who,
  }
})

///|
let named : @m.Entity[Named] = named_pen.entity()

///|
let example : @m.Module = @m.module_("example", [
  person.part(),
  pet.part(),
  every.part(),
  named.part(),
])

///|
fn program_of(modules : Array[@m.Module]) -> @plan.Program {
  let cap = @kernel.Cap::mint()
  let entities = []
  for m in modules {
    for part in m.plan(cap).parts {
      if part is Entity(e, _) {
        entities.push(e)
      }
    }
  }
  { ..@plan.Program::empty(), entities, }
}

///|
/// A module with one entity.
fn[E] alone(entity : @m.Entity[E]) -> Array[Table] {
  tables_of(program_of([@m.module_("alone", [entity.part()])]))
}

///|
/// Writes a row, or changes the columns that are given when `change`.
async fn put(
  tx : &@driver.TransactionConn,
  table : Table,
  id : String,
  values : Map[String, @plan.Value],
  change~ : Bool = false,
) -> Unit {
  let cells : Array[(String, @driver.SqlValue)] = []
  for name, value in values {
    cells.append(table.written(table.column(name).unwrap(), value))
  }
  let d = tx.dialect()
  if change {
    let sets = cells.mapi((i, c) => {
      "\{d.quote_identifier(c.0)} = \{d.placeholder(i + 1)}"
    })
    let _ = tx.execute(
      "UPDATE \{d.quote_identifier(table.name)} SET \{sets.join(", ")} WHERE \"id\" = \{d.placeholder(cells.length() + 1)}",
      [..cells.map(c => c.1), Text(id)],
    )
  } else {
    let all = [
      ("id", @driver.SqlValue::Text(id)),
      (bare(@names.own(Version)), Int(1L)),
      (bare(@names.own(LastEvent)), Text("e1")),
      ..cells,
    ]
    let _ = tx.execute(
      "INSERT INTO \{d.quote_identifier(table.name)} (\{all.map(c => d.quote_identifier(c.0)).join(", ")}) VALUES (\{all.mapi((i, _) => d.placeholder(i + 1)).join(", ")})",
      all.map(c => c.1),
    )
  }
}

///|
async fn[T] within(
  driver : &@driver.DatabaseDriver,
  f : async (&@driver.TransactionConn) -> T,
) -> T {
  @driver.with_transaction(@kernel.Cap::mint(), driver, f)
}

///|
/// The values of a row, by column.
async fn got(
  driver : &@driver.DatabaseDriver,
  table : Table,
  id : String,
) -> Map[String, @plan.Value] {
  let d = driver.dialect()
  let rows = driver.query(
    "SELECT * FROM \{@names.table(table.name)} WHERE \"id\" = \{d.placeholder(1)}",
    [Text(id)],
  )
  guard rows is [row] else { fail("no row \{id}") }
  table.stored(row).cells
}

///|
fn on(driver : &@driver.DatabaseDriver, tables : Array[Table]) -> Tables {
  { ..Tables::new(@plan.Program::empty(), driver.dialect()), tables, }
}

///|
/// What opening these tables says, a line for each difference; nothing when they are opened.
async fn said(
  driver : &@driver.DatabaseDriver,
  tables : Array[Table],
) -> Array[String] {
  on(driver, tables).open_in(@kernel.Cap::mint(), driver, false) catch {
    Broken(why) => {
      let lines = why.split("\n").map(l => l.to_owned()).collect()
      return if lines[0].has_prefix("the tables in the database are not") {
        lines[1:].to_owned()
      } else {
        lines
      }
    }
    err => raise err
  }
  []
}
