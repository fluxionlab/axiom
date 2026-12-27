// Whether it is said of all rules which is first is seen before anybody is asked for a connection. What is looked
// through for it may take its time, and a database that waits for an application meanwhile waits for nothing.

///|
priv struct Scale {
  n : @m.Field[Scale, Int64, @m.Mutable]
}

///|
priv struct Reads {
  scale : @m.Field[Reads, @m.Id[Scale], @m.Told]
}

///|
/// Two rules write into one column of one row. `places`: it is said which of them is first.
fn scales(places~ : Bool) -> @m.Module {
  let scale_pen : @m.Pen[Scale] = @m.pen(@m.name("Scale"), c => {
    n: c.mutable("n", @m.int),
  })
  let scale : @m.Entity[Scale] = scale_pen.entity()
  let gone = @m.refusal("no_such_scale")
  let writes = (i : Reads, n : Int64, place : Int32) => {
    let step : @m.Step[Reads] = @m.at(
      scale,
      e => @m.by_id(e[i.scale], missing=@m.refuse(gone)),
      (s, _) => {
        let sets = @m.always(scale_pen.apply(s.set(scale.f.n, @m.lit(n))))
        if places {
          scale_pen.in_turn(sets, place~)
        } else {
          sets
        }
      },
    )
    step
  }
  let reads : @m.Interaction[Reads, Unit, @m.System] = @m.interaction(
    "Reads",
    who=@m.system,
    outcome=@m.done(),
    i => { scale: i.arg_id("scale", scale.name, @m.anyones()), },
  )
  @m.module_("scales", [scale.part(), reads.part()], wires=w => {
    w.when_asked(reads, (i, _) => [writes(i, 1L, 1), writes(i, 2L, 2)])
  })
}

///|
/// Opened in service, and what is said where that does not come off.
async fn what_stops(store : @app.Store, places~ : Bool) -> Array[String] {
  let (app, _) = @app.App::open([scales(places~)], store~) catch {
    @app.Rejected(found) => return found.map(f => f.check)
  }
  app.close()
  []
}

///|
/// Neither of them is there: whoever asks for a connection is told so. So the one that is told of its rules has asked for
/// none.
async test "which rule is first is asked before a connection is" {
  let nowhere = [
    @app.sqlite("no such folder/of an application.db"),
    @app.postgres("postgresql://nobody@127.0.0.1:1/none"),
  ]
  for store in nowhere {
    @debug.assert_eq(what_stops(store, places=false), ["C73.who_is_first"])
    @debug.assert_eq(what_stops(store, places=true), ["open"])
  }
  // Nor does it take a database to ask for that alone.
  let asked = places => @app.check_all([scales(places~)]).map(f => f.check)
  @debug.assert_eq(asked(false), ["C73.who_is_first"])
  @debug.assert_eq(asked(true), [])
  // And with somebody there it is opened.
  @debug.assert_eq(what_stops(@app.sqlite(":memory:"), places=true), [])
  @debug.assert_eq(what_stops(@app.sqlite(":memory:"), places=false), [
    "C73.who_is_first",
  ])
}
