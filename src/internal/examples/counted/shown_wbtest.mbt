// What is asked before anything is done, and what is written down of what was shown: lines that each bring a code
// of their own, and a page of which every row and more than one column goes on record.

///|
struct Batch {
  title : @m.Field[Batch, String, @m.Fixed]
}

///|
let batch_pen : @m.Pen[Batch] = @m.pen(@m.name("Batch"), c => {
  title: c.col("title", plain(1, 200)),
})

///|
let batch : @m.Entity[Batch] = batch_pen.entity()

///|
struct Bearer {
  name : @m.Field[Bearer, @m.Personal[String], @m.Fixed]
  state : @m.Field[Bearer, Phase, @m.Staged]
}

///|
let bearer_pen : @m.Pen[Bearer] = @m.pen(@m.name("Bearer"), c => {
  name: c.held_by_itself(
    c.col("name", @m.on_record(@m.text(least=1, most=200))),
  ),
  state: c.erases(c.state("state", all=[Open, Done, Ended], born=[Open]), on=[
    Done,
  ]),
})

///|
let bearer : @m.Entity[Bearer] = bearer_pen.entity()

///|
struct Voucher {
  batch : @m.Field[Voucher, @m.Id[Batch], @m.Link]
  bearer : @m.Field[Voucher, @m.Id[Bearer], @m.Link]
  nr : @m.Field[Voucher, Int64, @m.Fixed]
  code : @m.Field[Voucher, @m.Secret[String], @m.Fixed]
}

///|
let voucher_pen : @m.Pen[Voucher] = @m.pen(@m.name("Voucher"), c => {
  batch: c.refers("batch_id", batch.name),
  bearer: c.refers("bearer_id", bearer.name),
  nr: c.col("nr", @m.int),
  code: c.col("code", @m.secret(plain(1, 200))),
})

///|
let voucher : @m.Entity[Voucher] = voucher_pen.entity()

///|
struct Used {
  voucher : @m.Field[Used, @m.Id[Voucher], @m.Link]
}

///|
let used_pen : @m.Pen[Used] = @m.pen(@m.name("Used"), c => {
  voucher: c.refers("voucher_id", voucher.name),
})

///|
let used : @m.Entity[Used] = used_pen.entity()

///|
struct Issues {
  many : @m.Field[Issues, Int64, @m.Told]
  batches : @m.Appends[Issues, Batch]
  bearers : @m.Appends[Issues, Bearer]
  vouchers : @m.Appends[Issues, Voucher]
}

///|
/// So many vouchers, each of somebody else and with a code of its own.
let issues : @m.Interaction[Issues, Unit, @m.System] = @m.interaction(
  "Issues",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    batches: i.appends(batch),
    bearers: i.appends(bearer),
    vouchers: i.appends(voucher),
  },
  decide=(ctx, args, i) => {
    let b = batch_pen.numbered(ctx, i.batches, [batch.f.title.to("a batch")])
    let out = [b.row()]
    for n in 0..<args[i.many].to_int() {
      let p = bearer_pen.numbered(ctx, i.bearers, [
        bearer.f.name.to(@m.Personal::of("Bea")),
        bearer.f.state.born(Open),
      ])
      out.push(p.row())
      out.push(
        voucher_pen.row(i.vouchers, [
          voucher.f.batch.to(b.id()),
          voucher.f.bearer.to(p.id()),
          voucher.f.nr.to(n.to_int64()),
          voucher.f.code.to(@m.Secret::of("code \{n}")),
        ]),
      )
    }
    out
  },
)

///|
struct Coded {
  code : @m.Field[Coded, @m.Secret[String], @m.Told]
  voucher : @m.Field[Coded, @m.Id[Voucher], @m.Told]
}

///|
/// One line of a list: a voucher, and the code that belongs to it.
let coded : @m.Record[Coded] = @m.record(@m.system, i => {
  let code = i.arg("code", @m.secret(plain(1, 200)))
  {
    code,
    voucher: i.arg_id(
      "voucher_id",
      voucher.name,
      @m.by_code(voucher.f.code, code).on_its_own(why="any of them will do"),
    ),
  }
})

///|
struct Uses {
  lines : @m.Field[Uses, Array[@m.Args[Coded]], @m.Told]
  rows : @m.Appends[Uses, Used]
}

///|
let uses : @m.Interaction[Uses, Unit, @m.System] = @m.interaction(
  "Uses",
  who=@m.system,
  outcome=@m.done(),
  i => { lines: i.arg("lines", @m.list(coded.ty)), rows: i.appends(used), },
  decide=(_, args, i) => {
    args[i.lines].map(line => {
      used_pen.row(i.rows, [used.f.voucher.to(line[coded.f.voucher])])
    })
  },
)

///|
struct Bearers {
  batch : @m.Field[Bearers, @m.Id[Batch], @m.Given]
  id : @m.Field[Bearers, @m.Id[Voucher], @m.Shown]
  name : @m.Field[Bearers, @m.Personal[String], @m.Shown]
}

///|
/// That a row was shown goes on record, and that the name in it was goes on record besides.
let bearers_in : @m.Query[Bearers] = @m.query(
  "bearers_in",
  of=voucher,
  under=[
    @m.grant(
      "voucher_for_the_system",
      of=voucher,
      to=@m.system,
      allows=(_, _) => @m.lit(true),
      shows=v => [v.batch.see(), v.nr.see(), v.bearer.then(bearer.f.name).see()],
    ),
  ],
  at_most=2000,
  q => {
    batch: q.arg_id("batch", batch.name),
    id: q.id(),
    name: q.shows("name", voucher.f.bearer.then(bearer.f.name)),
  },
  where_=(v, q, f) => v[voucher.f.batch].equals(q[f.batch]),
  order=(v, _, _) => @m.sorted([v[voucher.f.nr].asc()]),
).on_record()

///|
/// Told apart by a label, and no two in one room overlap.
struct Stay {
  label : @m.Field[Stay, String, @m.Fixed]
  room : @m.Field[Stay, String, @m.Fixed]
  from : @m.Field[Stay, Int64, @m.Fixed]
  until : @m.Field[Stay, Int64, @m.Fixed]
}

///|
let stay_pen : @m.Pen[Stay] = @m.pen(
  @m.name("Stay"),
  c => {
    label: c.col("label", plain(1, 200)),
    room: c.col("room", plain(1, 200)),
    from: c.col("from", @m.int),
    until: c.col("until", @m.int),
  },
  keys=x => [@m.key([x.label.col()], or_refuse=over)],
  apart=x => {
    [@m.no_overlap([x.room.col()], from=x.from, until=x.until, or_refuse=over)]
  },
)

///|
let stay : @m.Entity[Stay] = stay_pen.entity()

///|
struct Lodges {
  name : @m.Field[Lodges, String, @m.Told]
  many : @m.Field[Lodges, Int64, @m.Told]
  stays : @m.Appends[Lodges, Stay]
}

///|
/// So many stays, each in a room of its own.
let lodges : @m.Interaction[Lodges, Unit, @m.System] = @m.interaction(
  "Lodges",
  who=@m.system,
  outcome=@m.done(),
  i => {
    name: i.arg("name", plain(1, 200)),
    many: i.arg("many", @m.int),
    stays: i.appends(stay),
  },
  decide=(_, args, i) => {
    Array::makei(args[i.many].to_int(), n => {
      let name = "\{args[i.name]} \{n}"
      stay_pen.row(i.stays, [
        stay.f.label.to(name),
        stay.f.room.to(name),
        stay.f.from.to(1L),
        stay.f.until.to(5L),
      ])
    })
  },
)

///|
let shown : @m.Module = @m.module_("shown", [
  batch.part(),
  bearer.part(),
  voucher.part(),
  used.part(),
  stay.part(),
  lodges.part(),
  issues.part(),
  uses.part(),
  bearers_in.part(),
  @m.unfinished_goes_to(@m.system).part(),
])

///|
test "nothing is wrong with what is asked by a code and what is shown on record" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([shown.plan(cap)]).map(f => "\{f.check} \{f.at}: \{f.what}"),
    [],
  )
}

///|
/// So many vouchers, and the batch they are in.
async fn Yard::issued(self : Yard, many : Int32) -> (String, Array[String]) {
  let born = self.does(issues, self.door.system("the yard"), [
      issues.f.many.to(many.to_int64()),
    ]).born
  let of = (entity : String) => {
    born.iter().filter(r => r.entity == entity).map(r => r.id).collect()
  }
  (of("Batch")[0], of("Voucher"))
}

///|
async fn Yard::rows_of(self : Yard, table : String) -> Int32 {
  self.watched.under.query("SELECT \"id\" FROM \"\{table}\"", []).length()
}

///|
/// Each of so many vouchers is used, by its code.
async fn Yard::uses_vouchers(
  self : Yard,
  many : Int32,
) -> (Array[Sent], String) {
  let (_, ids) = self.issued(many)
  let codes : Map[String, String] = Map([])
  for
    row in self.watched.under.query(
      "SELECT \"id\", \"code\" FROM \"Voucher\"",
      [],
    ) {
    if (row.get_at(0), row.get_at(1)) is (Some(Text(id)), Some(Text(code))) {
      codes[id] = code
    }
  }
  let lines = ids.map(id => {
    coded.of([
      coded.f.voucher.to(@m.Id::parse(id)),
      coded.f.code.to(@m.Secret::of(codes[id])),
    ])
  })
  let before = self.rows_of("Used")
  let sent = self.watched.during(() => {
    ignore(
      self.does(uses, self.door.system("the yard"), [uses.f.lines.to(lines)]),
    )
  })
  (sent, "\{self.rows_of("Used") - before} used")
}

///|
/// He is shown so many of them at once.
async fn Yard::page_on_record(
  self : Yard,
  by : @plan.ByPlan,
  many : Int32,
) -> (Array[Sent], String) {
  let (at, _) = self.issued(many)
  let before = self.rows_of("_Access_")
  let sent = self.watched.during(() => {
    let page = @read.ask(
      self.engine.env,
      self.engine.tables,
      by,
      bearers_in.plan(self.cap),
      bearers_in.args([bearers_in.f.batch.to(@m.Id::parse(at))], self.cap),
      after=None,
    )
    assert_eq(page.rows.length(), many)
  })
  (sent, "\{self.rows_of("_Access_") - before} looks")
}

///|
async test "lines that each bring a code of their own" {
  on_both(under => Yard::open(under, shown, []), async fn(yard) {
    takes_the_same(
      yard,
      "lines, each with a code of its own",
      many => yard.uses_vouchers(many),
      n => ["\{n} used"],
    )
  })
}

///|
async test "a page of which every row and a column go on record" {
  on_both(under => Yard::open(under, shown, []), async fn(yard) {
    let by = yard.door.system("the yard").plan(yard.cap)
    takes_the_same(
      yard,
      "a page on record",
      many => yard.page_on_record(by, many),
      n => ["\{2 * n} looks"],
    )
  })
}

///|
/// A statement is put together from so many lines at most. However many there are, every further two hundred take
/// one question more, and every further five hundred rows of the page one statement that written down who has looked.
async test "beyond two hundred lines, and beyond five hundred rows on record" {
  on_both(under => Yard::open(under, shown, []), async fn(yard) {
    let by = yard.door.system("the yard").plan(yard.cap)
    let of = (sent : Array[Sent], word : String) => {
      sent.iter().filter(s => s.sql.contains(word)).count()
    }
    let asked = []
    for many in [200, 400, 600] {
      asked.push(of(yard.uses_vouchers(many).0, " AS _beside"))
    }
    @debug.assert_eq(asked, [1, 2, 3])
    let written = []
    for many in [500, 1000, 1500] {
      written.push(
        of(yard.page_on_record(by, many).0, "INSERT INTO \"_Access_\""),
      )
    }
    @debug.assert_eq(written, [1, 2, 3])
  })
}

///|
/// Whether a room is free is locked last, and its number may come before or after what is held already. One alone is
/// before or after, and among many some are before and some after.
async test "rows of which no two may overlap, each with a key" {
  on_both(under => Yard::open(under, shown, []), async fn(yard) {
    for name in ["a", "b", "c", "d", "e", "f"] {
      takes_the_same(
        yard,
        "stays",
        async fn(many) {
          let before = yard.rows_of("Stay")
          let sent = yard.watched.during(() => {
            ignore(
              yard.does(lodges, yard.door.system("the yard"), [
                lodges.f.name.to("\{name}\{many}"),
                lodges.f.many.to(many.to_int64()),
              ]),
            )
          })
          (sent, "\{yard.rows_of("Stay") - before} stays")
        },
        n => ["\{n} stays"],
      )
    }
  })
}
