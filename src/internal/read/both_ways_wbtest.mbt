// The database and the reading row by row have to say the same, whatever is made up.

///|
/// Every query is declared before the application is opened, those of all the worlds.
fn made_up_program(z : Rnd, worlds : Int32) -> @plan.Program {
  let entities = @m.module_("made_up", [
    user.part(),
    team.part(),
    mate.part(),
    seat.part(),
    site.part(),
    ware.part(),
    tag.part(),
    block.part(),
  ]).plan(cap).parts.filter_map(p => {
    if p is Entity(e, _) {
      Some(owned(e, "Site", "last", by="owner", to="User"))
    } else {
      None
    }
  })
  let queries : Array[@plan.QueryPlan] = []
  let waits : Array[@plan.WaitPlan] = []
  for w in 0..<worlds {
    for k in 0..<12 {
      queries.push(made(z, "q\{w}_\{k}", one=false))
    }
    for k in 0..<4 {
      let query = made(z, "w\{w}_\{k}", one=true)
      queries.push(query)
      waits.push({ name: "\{query.name}_done", query, until: until(z, query), })
    }
  }
  {
    ..@plan.Program::empty(),
    entities,
    derived: [
      looks_up(ware, "area", ware.f.place.then(site.f.title).see()),
      looks_up(site, "call", site.f.owner.then(user.f.phone).see()),
      looks_up(
        ware,
        "agent",
        ware.f.place.then(site.f.agent).maybe_then(user.f.bio).see(),
      ),
    ],
    queries,
    waits,
  }
}

///|
/// What a wait asks of what its query shows.
fn until(z : Rnd, query : @plan.QueryPlan) -> @plan.Ast {
  let some : Array[@plan.Ast] = [
    Apply(AtMost, [Lit(Int(z.next(5).to_int64())), Now]),
  ]
  for show in query.shows {
    let ty = match show.what {
      Told(_, ty) => ty
      Column({ ty, .. }, if_visible=false) if !ty.personal() && !ty.nullable() =>
        ty
      _ => continue
    }
    let it : @plan.Ast = Cell(Line, {
      from: query.name,
      hops: [],
      column: show.name,
      ty,
    })
    match ty.bare() {
      Int => some.push(Apply(AtMost, [Lit(Int(z.next(3).to_int64())), it]))
      Bool => some.push(it)
      _ => ()
    }
  }
  let one = z.pick(some)
  match z.next(3) {
    0 => Apply(And, [one, z.pick(some)])
    1 => Apply(Or, [Apply(Not, [one]), z.pick(some)])
    _ => one
  }
}

///|
/// The same condition with what is shown put in the place of its name.
fn with_shows(
  x : @plan.Ast,
  query : @plan.QueryPlan,
  hit : Hit,
) -> @plan.Ast raise Told {
  match x {
    Cell(Line, path) => {
      let at = query.shows.search_by(s => s.name == path.column).unwrap()
      match hit.shows[at] {
        Value(Int(n)) => Lit(Int(n))
        Value(Bool(b)) => Lit(Bool(b))
        _ => raise Nonsense("a wait asks what is not told")
      }
    }
    Apply(op, parts) => {
      let out = []
      for p in parts {
        out.push(with_shows(p, query, hit))
      }
      Apply(op, out)
    }
    x => x
  }
}

///|
priv struct Trying {
  bench : @trial.Bench
  env : @run.Env
  tables : @land.Tables
  now : Ref[Int64]
  /// What the two sides did not agree in.
  wrong : Array[String]
  /// How often each kind of answer came, so that nobody takes nothing for something.
  came : Map[String, Int32]
}

///|
fn Trying::saw(self : Trying, what : String) -> Unit {
  self.came[what] = self.came.get(what).unwrap_or(0) + 1
}

///|
async fn trying(bench : @trial.Bench) -> Trying {
  let now = Ref(0L)
  {
    bench,
    env: @run.Env::new(
      cap,
      bench.engine.env.driver,
      bench.engine.env.program,
      clock=() => now.val,
      blobs=bench.engine.env.blobs,
      settings=Map([]),
      digest_keys=Map([]),
      in_test=true,
    ),
    tables: bench.engine.tables,
    now,
    wrong: [],
    came: Map([]),
  }
}

///|
async fn Trying::fill(self : Trying, world : World) -> Unit {
  self.now.val = world.now
  self.bench.clear()
  for e in world.program.entities {
    for id, row in world.rows[e.name] {
      put_row(self.env, self.tables, e.name, id, row.iter().collect())
    }
  }
  for who in world.erasing {
    self.env.driver.execute(
      "INSERT INTO \{@names.kernel_table(Erasing)} (\"who\", \"id\", \"event\") VALUES ('\{who.kind}', '\{who.id}', 'e1') ON CONFLICT DO NOTHING",
      [],
    )
    |> ignore
  }
}

///|
/// The looks that were written down since the last time, as the other side tells them.
async fn Trying::looks(self : Trying) -> Array[String] {
  let rows = self.env.driver.query(
    "SELECT \"found\" FROM \{@names.kernel_table(Access)}",
    [],
  )
  if rows.is_empty() {
    return []
  }
  self.env.driver.execute("DELETE FROM \{@names.kernel_table(Access)}", [])
  |> ignore
  let out = []
  for row in rows {
    guard row.get_at(0) is Some(Text(text)) &&
      @text.parse_json(text)
      is Object(
        {
          "column": String(column),
          "row": Array([String(kind), String(id)]),
          "through": Array([String(from), String(from_id)]),
          "owner": owner,
          "found": True,
          ..
        },
      ) else {
      fail("not a look at a row")
    }
    let at = "\{column} of \{kind} \{id} by \{from} \{from_id}"
    out.push(
      if owner is Array([String(kind), String(id)]) {
        "\{at}, of \{kind} \{id}"
      } else {
        at
      },
    )
  }
  out.sort()
  out
}

///|
/// What it comes to, as text.
async fn[T] outcome(f : async () -> T, tell : (T) -> String) -> String {
  tell(f()) catch {
    @run.Refused(plan, ..) => "\{plan.code} \{plan.status}"
    @run.Broken(why) => "broken: \{why}"
    e => "\{e}"
  }
}

///|
fn[T] outcome_by_row(f : () -> T raise Told, tell : (T) -> String) -> String {
  tell(f()) catch {
    Refused(why) => why
    Nonsense(why) => "broken: \{why}"
  }
}

///|
/// What one of them says in the place of the other's.
fn Trying::compare(
  self : Trying,
  what : String,
  by : @plan.ByPlan,
  args : @plan.Cells,
  database : String,
  by_row : String,
) -> Unit {
  if database != by_row {
    self.wrong.push(
      "\{what}\n  for \{@debug.to_string(by.kind)} \{by.name} \{@debug.to_string(by.layers.map(l => l.id))}\n  with \{@debug.to_string(args)}\n  the database: \{database}\n  row by row:   \{by_row}",
    )
  }
}

///|
fn told_row(id : String, shows : Array[Shown]) -> String {
  "\{id} \{@debug.to_string(shows)}"
}

///|
/// Page after page, and how many there are, and what went on record.
async fn Trying::ask(
  self : Trying,
  world : World,
  query : @plan.QueryPlan,
  by : @plan.ByPlan,
  args : @plan.Cells,
) -> Unit {
  let mut pages = 0
  let got = outcome(
    () => {
      let rows = []
      let mut after = None
      for ;; {
        let page = ask(self.env, self.tables, by, query, args, after~)
        pages += 1
        rows.append(page.rows.map(r => told_row(r.id, r.shows)))
        guard page.next is Some(_) else { return rows }
        // A page that goes on is full.
        assert_eq(page.rows.length(), query.at_most)
        after = page.next
      }
    },
    rows => rows.join("\n    "),
  )
  let hits = () => world.asks(by, query, args)
  let (there, refused) = (hits(), "") catch {
    Refused(why) | Nonsense(why) => ([], why)
  }
  self.compare(
    query.name,
    by,
    args,
    got,
    outcome_by_row(hits, hits => {
      hits.map(h => told_row(h.id, h.shows)).join("\n    ")
    }),
  )
  let looks = there.map(h => h.looks).flatten()
  looks.sort()
  self.compare(
    "\{query.name}: on record",
    by,
    args,
    self.looks().join("\n    "),
    looks.join("\n    "),
  )
  if !query.on_record {
    self.compare(
      "\{query.name}: how many",
      by,
      args,
      outcome(() => count(self.env, self.tables, by, query, args), n => "\{n}"),
      outcome_by_row(hits, hits => "\{hits.length()}"),
    )
  }
  self.saw(
    if refused != "" {
      refused
    } else if there.is_empty() {
      "none"
    } else if pages > 1 {
      "pages"
    } else {
      "one page"
    },
  )
  if !looks.is_empty() {
    self.saw("on record")
  }
}

///|
async fn Trying::wait(
  self : Trying,
  world : World,
  it : @plan.WaitPlan,
  by : @plan.ByPlan,
  args : @plan.Cells,
) -> Unit {
  let want = outcome_by_row(
    () => {
      guard world.asks(by, it.query, args) is [hit, ..] else {
        return "not there"
      }
      let eye : Eye = {
        world,
        by,
        me: nowhere,
        line: nowhere,
        host: nowhere,
        beside: [],
        args,
        sees: _ => false,
      }
      if eye.holds(with_shows(it.until, it.query, hit)) {
        "ready \{hit.id}"
      } else {
        "not yet \{hit.id}"
      }
    },
    s => s,
  )
  let got = outcome(
    () => wait(self.env, self.tables, Bells::new(), by, it, args, within=0L),
    waited => {
      match waited {
        Ready(row) => "ready \{row.id}"
        NotYet(row) => "not yet \{row.id}"
        NotThere => "not there"
      }
    },
  )
  self.compare(it.name, by, args, got, want)
  self.saw(
    if want.has_prefix("ready") {
      "wait: ready"
    } else if want.has_prefix("not yet") {
      "wait: not yet"
    } else if want == "not there" {
      "wait: not there"
    } else {
      "wait: refused"
    },
  )
}

///|
/// What is handed back of one ware, all of these columns or none.
async fn Trying::replay(
  self : Trying,
  world : World,
  by : @plan.ByPlan,
  id : String,
  columns : Array[String],
) -> Unit {
  let under : Array[@plan.PolicyPlan] = []
  for q in world.program.queries {
    for p in q.under {
      if !under.iter().any(u => u.name == p.name) {
        under.push(p)
      }
    }
  }
  let entity = world.program.entity("Ware").unwrap()
  let query : @plan.QueryPlan = {
    name: "replay",
    entity: "Ware",
    under,
    args: [],
    shows: columns.map(c => {
      name: c,
      what: Column(
        { from: "Ware", hops: [], column: c, ty: entity.column(c).unwrap().ty, },
        if_visible=true,
      ),
    }),
    where_: Apply(Equal, [IdOf(Line), Lit(Text(id))]),
    order: Sorted([]),
    at_most: 1,
    on_record: false,
  }
  let looks = []
  let want = outcome_by_row(
    () => {
      world.admits(by)
      let hits = world.asks(by, query, {}) catch {
        Refused(_) => []
        e => raise e
      }
      guard hits is [hit] else {
        return "only the id \{@debug.to_string(columns)}"
      }
      let hidden = []
      for i, c in columns {
        if hit.shows[i] is Hidden {
          hidden.push(c)
        }
      }
      if hidden.is_empty() {
        looks.append(hit.looks)
        @debug.to_string(hit.shows)
      } else {
        "only the id \{@debug.to_string(hidden)}"
      }
    },
    s => s,
  )
  let got = outcome(
    () => {
      @driver.with_transaction(cap, self.env.driver, tx => {
        gives_now(
          tx,
          self.env,
          self.tables,
          by,
          { entity: "Ware", id, },
          columns,
          act="replay",
          now=world.now,
        )
      })
    },
    now => {
      match now {
        Given(cells) =>
          @debug.to_string(columns.map(c => Shown::Value(cells[c])))
        OnlyId(hidden) => "only the id \{@debug.to_string(hidden)}"
      }
    },
  )
  self.compare("replay of \{id}", by, {}, got, want)
  looks.sort()
  self.compare(
    "replay of \{id}: on record",
    by,
    {},
    self.looks().join("\n    "),
    looks.join("\n    "),
  )
  self.saw(
    if want.has_prefix("only") {
      "replay: only the id"
    } else if want.has_prefix("[") {
      "replay: given"
    } else {
      "replay: refused"
    },
  )
}

///|
async fn Trying::run(self : Trying, z : Rnd, worlds : Int32) -> Unit {
  let program = self.env.program
  for w in 0..<worlds {
    let world = world_of(z, program)
    self.fill(world)
    for q in program.queries {
      if q.name.has_prefix("q\{w}_") {
        for _ in 0..<3 {
          self.ask(world, q, somebody_calls(z, q.under), some_arguments(z))
        }
      }
    }
    for it in program.waits {
      if it.name.has_prefix("w\{w}_") {
        for _ in 0..<3 {
          self.wait(
            world,
            it,
            somebody_calls(z, it.query.under),
            some_arguments(z),
          )
        }
      }
    }
    for _ in 0..<6 {
      let columns = z.pick([
        ["price"],
        ["price", "note"],
        ["contact"],
        ["code", "price"],
        ["memo", "contact"],
        ["area", "life"],
        ["agent", "price"],
      ])
      self.replay(
        world,
        somebody_calls(z, program.queries[0].under),
        "i\{z.next(8)}",
        columns,
      )
    }
    // The first ones tell enough.
    if self.wrong.length() > 3 {
      break
    }
  }
}

///|
fn Trying::end(self : Trying) -> Unit raise {
  for wrong in self.wrong {
    println(wrong)
  }
  assert_eq(self.wrong.length(), 0)
}

///|
/// The same ones every time. To look further, take another seed and more worlds.
let worlds : Int32 = 40

///|
fn made_up_bench() -> @plan.Program {
  made_up_program({ s: 991UL, }, worlds)
}

///|
async fn both_ways(bench : @trial.Bench) -> Unit {
  let it = trying(bench)
  it.run({ s: 17UL, }, worlds)
  it.end()
  // Nobody takes nothing for something: every kind of answer has come, and not only once.
  for
    what in [
      "pages", "one page", "none", "on record", "not_found 404", "filter_not_allowed 403",
      "off 403", "left_team 403", "no_seat 403", "second_factor 403", "wait: ready",
      "wait: not yet", "wait: not there", "replay: given", "replay: only the id",
    ] {
    if it.came.get(what).unwrap_or(0) < 10 {
      fail("\{what} came \{it.came.get(what).unwrap_or(0)} times")
    }
  }
}

///|
async test "both ways" {
  @trial.on_sqlite(made_up_bench(), Map([]), both_ways)
}

///|
async test "both ways, on PostgreSQL" {
  @trial.on_postgres("read_both_ways", url => {
    let bench = @trial.Bench::postgres(
      url~,
      schema="axiom_test_both_ways",
      made_up_bench(),
      Map([]),
    )
    both_ways(bench)
    bench.close()
  })
}
