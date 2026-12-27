// Of the jugs of a yard each does the same at once: another comes, it goes, or it is put on another ledge, full or
// empty. A ledge is there as long as a full jug is on it, and a placard, put up by somebody, tells the same of its number.
// However many there are it takes the same statements, and an empty one, which is in no line, has none looked for.

///|
struct Jug {
  yard : @m.Field[Jug, @m.Id[Hall], @m.Link]
  ledge : @m.Field[Jug, Int64?, @m.Mutable]
  nr : @m.Field[Jug, Int64, @m.Fixed]
  full : @m.Field[Jug, Int64, @m.Mutable]
}

///|
let jug_pen : @m.Pen[Jug] = @m.pen(@m.name("Jug"), c => {
  yard: c.refers("yard_id", hall.name),
  ledge: c.mutable("ledge", @m.opt(@m.int)),
  nr: c.col("nr", @m.int),
  full: c.mutable("full", @m.int),
})

///|
let jug : @m.Entity[Jug] = jug_pen.entity()

///|
fn is_full(x : @m.Raw[Jug, @m.Plain]) -> @m.Expr[Jug, @m.Plain, Bool] {
  x[jug.f.full].more(@m.lit(0L))
}

///|
struct Ledge {
  yard : @m.Field[Ledge, @m.Id[Hall], @m.Link]
  no : @m.Field[Ledge, Int64, @m.Fixed]
  many : @m.Field[Ledge, Int64, @m.Derived]
  all : @m.Field[Ledge, Int64, @m.Derived]
  last : @m.Field[Ledge, Int64?, @m.Derived]
}

///|
let ledge : @m.Entity[Ledge] = @m.projection(
  @m.name("Ledge"),
  of=jug,
  many="many",
  (g, many) => {
    yard: g.by_ref("yard_id", jug.f.yard),
    no: g.maybe_by("no", jug.f.ledge),
    many,
    all: g.derived("all", @m.int),
    last: g.derived("last", @m.opt(@m.int)),
  },
  where_=is_full,
)

///|
/// All jugs with one number, full or empty, and what somebody has put up for that number, be it before.
struct Nook {
  yard : @m.Field[Nook, @m.Id[Hall], @m.Link]
  no : @m.Field[Nook, Int64, @m.Fixed]
  many : @m.Field[Nook, Int64, @m.Derived]
  placards : @m.Field[Nook, Int64, @m.Derived]
}

///|
let nook : @m.Entity[Nook] = @m.projection(
  @m.name("Nook"),
  of=jug,
  many="many",
  (g, many) => {
    yard: g.by_ref("yard_id", jug.f.yard),
    no: g.maybe_by("no", jug.f.ledge),
    many,
    placards: g.derived("placards", @m.int),
  },
)

///|
struct Placard {
  yard : @m.Field[Placard, @m.Id[Hall], @m.Link]
  no : @m.Field[Placard, Int64, @m.Fixed]
  many : @m.Field[Placard, Int64, @m.Derived]
  last : @m.Field[Placard, Int64?, @m.Derived]
}

///|
let placard_pen : @m.Pen[Placard] = @m.pen(
  @m.name("Placard"),
  c => {
    yard: c.refers("yard_id", hall.name),
    no: c.col("no", @m.int),
    many: c.derived("many", @m.int),
    last: c.derived("last", @m.opt(@m.int)),
  },
  keys=c => [@m.key([c.yard.col(), c.no.col()], or_refuse=full)],
)

///|
let placard : @m.Entity[Placard] = placard_pen.entity()

///|
struct Stacks {
  many : @m.Field[Stacks, Int64, @m.Told]
  /// All on one ledge, or each on its own.
  one : @m.Field[Stacks, Bool, @m.Told]
  full : @m.Field[Stacks, Int64, @m.Told]
  /// On each ledge there is a full one besides, to which nothing is done.
  beside : @m.Field[Stacks, Bool, @m.Told]
  /// And where they are put to there is an empty one.
  beyond : @m.Field[Stacks, Bool, @m.Told]
  yards : @m.Appends[Stacks, Hall]
  placards : @m.Appends[Stacks, Placard]
  jugs : @m.Appends[Stacks, Jug]
}

///|
let stacks : @m.Interaction[Stacks, Unit, @m.System] = @m.interaction(
  "Stacks",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    one: i.arg("one", @m.bool),
    full: i.arg("full", @m.int),
    beside: i.arg("beside", @m.bool),
    beyond: i.arg("beyond", @m.bool),
    yards: i.appends(hall),
    placards: i.appends(placard),
    jugs: i.appends(jug),
  },
  decide=(ctx, args, i) => {
    let at = hall_pen.numbered(ctx, i.yards, [hall.f.state.born(Open)])
    let out = [at.row()]
    let puts = (no : Int64, nr : Int64, full : Int64) => {
      out.push(
        jug_pen.row(i.jugs, [
          jug.f.yard.to(at.id()),
          jug.f.ledge.to(Some(no)),
          jug.f.nr.to(nr),
          jug.f.full.to(full),
        ]),
      )
    }
    for nr in 0L..<args[i.many] {
      let no = if args[i.one] { 0L } else { nr }
      if no == nr {
        // Placards stand where they are now, and where they are put to.
        for no in [no, no + 1000L] {
          out.push(
            placard_pen.row(i.placards, [
              placard.f.yard.to(at.id()),
              placard.f.no.to(no),
            ]),
          )
        }
        if args[i.beyond] {
          puts(no + 1000L, 6000L + nr, 0L)
        }
        if args[i.beside] {
          puts(no, 5000L + nr, 1L)
        }
      }
      puts(no, nr, args[i.full])
    }
    out
  },
)

///|
struct Handles {
  yard : @m.Field[Handles, @m.Id[Hall], @m.Told]
}

///|
let handles : @m.Interaction[Handles, Unit, @m.System] = @m.interaction(
  "Handles",
  who=@m.system,
  outcome=@m.done(),
  i => { yard: i.arg_id("yard_id", hall.name, @m.anyones()), },
)

///|
/// What becomes of each.
#derive(@debug.Debug)
priv enum Handled {
  /// An empty one comes, or a full one.
  Another(Int64)
  /// A full one comes, where there is no ledge yet.
  Beyond
  Goes_
  /// It is put on another ledge, where there is none yet; or on none.
  PutTo
  PutAway
  /// It is emptied, or filled.
  Turned
}

///|
fn handled(what : Handled) -> @m.Module {
  @m.module_(
    "ledges",
    [
      hall.part(),
      reeve.part(),
      patron.part(),
      plot.part(),
      jug.part(),
      ledge.part(),
      nook.part(),
      placard.part(),
      stacks.part(),
      handles.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      let j = jug.f
      let value = (x : @m.Raw[Jug, @m.Plain]) => x[j.nr]
      let on_ledge = @m.alike(j.yard.is_in(ledge.f.yard), more=[
        j.ledge.maybe_is_in(ledge.f.no),
      ])
      w.compute(ledge.f.all, @m.count(jug, by=on_ledge))
      w.compute(
        ledge.f.last,
        @m.latest(jug, by=on_ledge, value~, order=value, where_=is_full),
      )
      w.compute(
        nook.f.placards,
        @m.count(
          placard,
          by=@m.alike(placard.f.yard.is_in(nook.f.yard), more=[
            placard.f.no.is_in(nook.f.no),
          ]),
        ),
      )
      w.compute(hall.f.total, @m.count(jug, by=j.yard))
      let by_placard = @m.alike(j.yard.is_in(placard.f.yard), more=[
        j.ledge.maybe_is_in(placard.f.no),
      ])
      w.compute(placard.f.many, @m.count(jug, by=by_placard, where_=is_full))
      w.compute(
        placard.f.last,
        @m.latest(jug, by=by_placard, value~, order=value, where_=is_full),
      )
      w.when_asked(handles, (i, _) => {
        [
          @m.each(
            jug,
            within=j.yard,
            of=e => e[i.yard],
            missing=not_found,
            where_=(x, _) => x[j.nr].less(@m.lit(5000L)),
            through=jug_pen.rows_in_turn(),
            (x, _) => {
              @m.always(
                jug_pen.apply(
                  match what {
                    Another(full) =>
                      jug_pen.born(_ => {
                        [
                          j.yard.from(x[j.yard]),
                          j.ledge.from(x[j.ledge]),
                          j.nr.from(x[j.nr] + @m.lit(1000L)),
                          j.full.from(@m.lit(full)),
                        ]
                      })
                    Beyond =>
                      jug_pen.born(_ => {
                        [
                          j.yard.from(x[j.yard]),
                          j.ledge.from(
                            @m.some(x[j.ledge].or(@m.lit(0L)) + @m.lit(1000L)),
                          ),
                          j.nr.from(x[j.nr] + @m.lit(1000L)),
                          j.full.from(@m.lit(1L)),
                        ]
                      })
                    Goes_ => x.remove()
                    PutTo =>
                      x.set(
                        j.ledge,
                        @m.some(x[j.ledge].or(@m.lit(0L)) + @m.lit(1000L)),
                      )
                    PutAway => x.set(j.ledge, @m.none())
                    Turned => x.set(j.full, @m.lit(1L) - x[j.full])
                  },
                ),
              )
            },
          ),
        ]
      })
    },
  )
}

///|
/// What is told of each number, by the ledges and by the placards; and what comes of counting it by hand.
let told_and_by_hand : String =
  #|SELECT
  #|  (SELECT count(*) FROM "Ledge"),
  #|  (SELECT count(DISTINCT j."ledge") FROM "Jug" j WHERE j."full" > 0),
  #|  (SELECT count(*) FROM "Ledge" r WHERE
  #|    r."many" <> (SELECT count(*) FROM "Jug" j WHERE j."ledge" = r."no" AND j."full" > 0)
  #|    OR r."all" <> (SELECT count(*) FROM "Jug" j WHERE j."ledge" = r."no")
  #|    OR r."last" IS NOT (SELECT max(j."nr") FROM "Jug" j WHERE j."ledge" = r."no" AND j."full" > 0)),
  #|  (SELECT count(*) FROM "Placard" r WHERE
  #|    r."many" <> (SELECT count(*) FROM "Jug" j WHERE j."ledge" = r."no" AND j."full" > 0)
  #|    OR r."last" IS NOT (SELECT max(j."nr") FROM "Jug" j WHERE j."ledge" = r."no" AND j."full" > 0))

///|
/// The same of the nooks.
let nooks_by_hand : String =
  #|SELECT
  #|  (SELECT count(*) FROM "Nook"),
  #|  (SELECT count(DISTINCT j."ledge") FROM "Jug" j),
  #|  (SELECT count(*) FROM "Nook" n WHERE
  #|    n."many" <> (SELECT count(*) FROM "Jug" j WHERE j."ledge" = n."no")
  #|    OR n."placards" <> (SELECT count(*) FROM "Placard" p WHERE p."no" = n."no"))

///|
async test "whether what comes, goes or is put elsewhere counts or not, it takes no more where there are more" {
  let wrong = []
  let mut tried = 0
  for what in [Another(0L), Another(1L), Beyond, Goes_, PutTo, PutAway, Turned] {
    for full in [0L, 1L] {
      for one in [true, false] {
        for beside in [(true, true), (false, true), (false, false)] {
          let (beside, beyond) = beside
          let all = []
          let name = "\{@debug.to_string(what)}, full \{full}, on one ledge \{one}, another beside it \{beside}, one beyond \{beyond}"
          for many in [1, 4, 12] {
            let under : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
            let yard = Yard::open(under, handled(what), [])
            let system = yard.door.system("the yard")
            let at = yard.does(stacks, system, [
                stacks.f.many.to(many.to_int64()),
                stacks.f.one.to(one),
                stacks.f.full.to(full),
                stacks.f.beside.to(beside),
                stacks.f.beyond.to(beyond),
              ]).born
              .iter()
              .find_first(r => r.entity == "Hall")
              .unwrap().id
            let sent = yard.watched.during(() => {
              ignore(
                yard.does(handles, system, [handles.f.yard.to(@m.Id::parse(at))]),
              ) catch {
                @run.Stop::Broken(why) => wrong.push("\{name}, \{many}: \{why}")
                error => raise error
              }
            })
            all.push((many, sent))
            let row = yard.watched.under.query(told_and_by_hand, [])[0]
            if row.get_at(0) != row.get_at(1) ||
              row.get_at(2) != Some(Int(0L)) ||
              row.get_at(3) != Some(Int(0L)) {
              wrong.push("\{name}, \{many}: \{@debug.to_string(row.values)}")
            }
            let row = yard.watched.under.query(nooks_by_hand, [])[0]
            if row.get_at(0) != row.get_at(1) || row.get_at(2) != Some(Int(0L)) {
              wrong.push(
                "\{name}, \{many}, nooks: \{@debug.to_string(row.values)}",
              )
            }
            under.close()
          }
          if told_apart(all) is Some(why) {
            wrong.push("\{name}: \{why}")
          }
          tried += 1
        }
      }
    }
  }
  assert_eq(tried, 84)
  assert_eq(wrong.join("\n"), "")
}
