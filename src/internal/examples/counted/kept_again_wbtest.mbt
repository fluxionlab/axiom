// Every house of a street is let for so long from when that was received, by a key that replays. Told once more, each
// is held against its own row, as that comes out by when the first was received: all of that is read at once.

///|
struct Let_ {
  house : @m.Field[Let_, @m.Id[House], @m.Link]
  until : @m.Field[Let_, @m.Time, @m.Fixed]
}

///|
let let_already : @m.Refusal = @m.refusal("let_already")

///|
let let_pen : @m.Pen[Let_] = @m.pen(
  @m.name("Let"),
  c => {
    house: c.refers("house_id", house.name),
    until: c.col("until", @m.time),
  },
  keys=l => [@m.key([l.house.col()], replays=true, or_refuse=let_already)],
)

///|
let let_ : @m.Entity[Let_] = let_pen.entity()

///|
struct Lets {
  street : @m.Field[Lets, @m.Id[Street], @m.Told]
  span : @m.Field[Lets, @m.Span, @m.Told]
}

///|
let lets : @m.Interaction[Lets, Unit, @m.System] = @m.interaction(
  "Lets",
  who=@m.system,
  outcome=@m.done(),
  i => {
    street: i.arg_id("street_id", street.name, @m.anyones()),
    span: i.arg("span", @m.span),
  },
)

///|
fn lets_rules(i : Lets, _ : @m.Me[Lets, @m.System]) -> Array[@m.Step[Lets]] {
  [
    @m.each(
      house,
      within=house.f.street,
      of=e => e[i.street],
      missing=not_found,
      where_=(_, _) => @m.lit(true),
      through=let_pen.rows_in_turn(),
      (x, e) => {
        @m.always(
          let_pen.births(_ => {
            [
              let_.f.house.from(x.id()),
              let_.f.until.from(e.received().plus(e[i.span])),
            ]
          }),
        )
      },
    ),
  ]
}

///|
async test "many rows told once more that go by when the first was received" {
  let module_ = streets_with([let_.part(), lets.part()], wires=w => {
    w.when_asked(lets, lets_rules)
  })
  on_both(under => Yard::open(under, module_, []), async fn(yard) {
    takes_the_same(
      yard,
      "so many rows told once more, each by when the first was received",
      async fn(many) {
        let system = yard.door.system("the yard")
        let id = yard.lays(many).0
        let asks = async fn(minutes : Int64) {
          ignore(
            yard.does(lets, system, [
              lets.f.street.to(@m.Id::parse(id)),
              lets.f.span.to(@m.minutes(minutes)),
            ]),
          )
        }
        asks(10L)
        let sent = yard.watched.during(() => asks(10L))
        let other = try asks(30L) catch {
          @run.Stop::Refused(why, ..) => why.code
          error => raise error
        } noraise {
          _ => "done"
        }
        assert_eq(other, "let_already")
        guard yard.watched.under.query(
            "SELECT count(*) || ' let' FROM \"Let\" l JOIN \"House\" m ON m.\"id\" = l.\"house_id\" WHERE m.\"street_id\" = '\{id}'",
            [],
          )
          is [row] &&
          row.get_at(0) is Some(Text(says)) else {
          fail("there is no count")
        }
        (sent, says)
      },
      n => ["\{n} let"],
    )
  })
}
