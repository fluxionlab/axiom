///|
priv struct Move {
  note : Field[Move, String?, Told]
  price : Field[Move, Decimal, Told]
  name : Field[Move, Edit[String?], Told]
  lines : Field[Move, Array[Args[MoveLine]], Told]
}

///|
priv struct MoveLine {
  count : Field[MoveLine, Int64, Told]
  mark : Field[MoveLine, Light?, Told]
}

///|
let move_line : Record[MoveLine] = record(anyone, i => {
  count: i.arg("count", int),
  mark: i.arg("mark", opt(one_of([Light::Red, Green]))),
})

///|
let move_ : Interaction[Move, Unit, Anyone] = interaction(
  "Move",
  who=anyone,
  outcome=done(),
  i => {
    note: i.arg("note", opt(text(least=1, most=9))),
    price: i.arg("price", decimal(9, 2)),
    name: i.arg("name", edit(opt(text(least=1, most=9)))),
    lines: i.arg("lines", list(move_line.ty)),
  },
  does=(_, _) => [],
)

///|
fn decoded(text : String) -> Result[@plan.Cells, BadInput?] raise {
  let json = @text.parse_json(text)
  let cells = move_.decode(json) catch {
    Refused::Refused(code~, status~, about~) => {
      assert_eq((code, status), ("bad_value", 422))
      return Err(about)
    }
  }
  Ok(values_of("Move", cells))
}

///|
test "a payload from outside is the one the code of the application would give" {
  let own : Array[Cell[Plain, Plain, Move]] = [
    move_.f.note.to(None),
    move_.f.price.to(units(1250L, scale=2)),
    move_.f.name.to(To(None)),
    move_.f.lines.to([
      move_line.of([move_line.f.count.to(1L), move_line.f.mark.to(Some(Red))]),
      move_line.of([move_line.f.count.to(2L)]),
    ]),
  ]
  assert_eq(
    decoded(
      "{\"price\":\"12.50\",\"name\":null,\"lines\":[{\"count\":1,\"mark\":\"red\"},{\"count\":2,\"mark\":null}]}",
    ),
    Ok(values_of("Move", own)),
  )
  let keeps : Array[Cell[Plain, Plain, Move]] = [
    move_.f.note.to(Some("a")),
    move_.f.price.to(units(0L, scale=2)),
    move_.f.name.to(Keep),
    move_.f.lines.to([]),
  ]
  assert_eq(
    decoded("{\"note\":\"a\",\"price\":0,\"lines\":[]}"),
    Ok(values_of("Move", keeps)),
  )
}

///|
test "what will not do is refused with the item, and without the value" {
  assert_eq(
    decoded("{\"price\":\"12.505\",\"lines\":[]}"),
    Err(Some({ field: "price", rule: "digits_after", limit: Some(2), })),
  )
  assert_eq(
    decoded("{\"price\":1,\"lines\":[{\"count\":\"13800000000\"}]}"),
    Err(Some({ field: "lines[0].count", rule: "integer", limit: None, })),
  )
}

///|
test "a record made in code with something wrong in it is told where it is used" {
  let f = move_line.f
  let said = (cells : Array[Cell[Plain, Plain, MoveLine]]) => {
    let line = move_line.of(cells)
    let used : Array[Cell[Plain, Plain, Move]] = [move_.f.lines.to([line])]
    let _ = values_of("Move", used) catch {
      @code.Misused(what) => {
        let _ = line.at(f.count) catch {
          @code.Misused(_) => return what
          err => raise err
        }
        return "it can be read"
      }
      err => raise err
    }
    ""
  }
  let one = f.count.to(1L)
  assert_eq(said([one]), "")
  let begins = "Move.lines is given a value that is not a record"
  assert_eq(said([]), "\{begins} with count")
  assert_eq(said([one, f.count.to(2L)]), "\{begins} with count given once")
  assert_eq(
    said([f.count.from(lit(1L))]),
    "\{begins} whose count is given with .to(..)",
  )
  assert_eq(move_line.of([one]).at(f.count), 1L)
}
