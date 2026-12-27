// What the kernel foresees of a dispatch, and has not foreseen: which rows and keys are held before anything
// is done, and what each rule may do. In a test it stops there. In service nothing wrong may come of it
// either, and that is shown here with an engine that was not opened for a test: what was not held is held,
// and the dispatch begins again; and one that does what nobody has foreseen is not done at all.

///|
/// An application in service on a new database of each kind: the engine, and how often it has asked what time
/// it is, for by that it is seen how often a dispatch has asked.
async fn in_service(
  program : @plan.Program,
  f : async (@engine.Engine, Ref[Int32]) -> Unit,
) -> Unit {
  let on = async fn(driver : &@driver.DatabaseDriver) {
    defer @async.protect_from_cancel(() => driver.close())
    let asked = Ref(0)
    let env = @run.Env::new(
      @kernel.Cap::mint(),
      driver,
      program,
      clock=() => {
        asked.val += 1
        1_750_000_000_000L
      },
      blobs=None,
      settings=Map([]),
      digest_keys=Map([]),
      in_test=false,
    )
    let engine = @engine.Engine::open(
      env,
      Map([]),
      post_commit=[],
      take_back=false,
      table=@meet.judged(env.program).table,
    )
    let seed = async fn(entity : String, id : String, cells : @plan.Cells) {
      @engine.seed(engine, { entity, id, }, cells)
    }
    seed("User", "ann", people[0].2)
    seed(
      "Box",
      "b1",
      Map([("sum", Int(4L)), ("note", Int(0L)), ("state", Text("Open"))]),
    )
    seed(
      "Tag",
      "t1",
      Map([("box", Text("b1")), ("name", Int(1L)), ("n", Int(0L))]),
    )
    asked.val = 0
    f(engine, asked)
  }
  plainly(() => on(@driver.SqliteDriver::open_memory()))
  @trial.on_postgres("service", async fn(url) {
    plainly(() => on(@driver.PostgresDriver::open(url, max_connections=4)))
  })
}

///|
async fn go(engine : @engine.Engine) -> String {
  end_of(
    engine,
    Asked(
      interaction="Go",
      by=by_user("ann"),
      cells=Map([("box", Text("b1")), ("x", Int(2L)), ("y", Int(3L))]),
      seen=Map([]),
    ),
  )
}

///|
async fn one_number(engine : @engine.Engine, sql : String) -> Int64 {
  match engine.env.driver.query(sql, []) {
    [row] if row.get_at(0) is Some(Int(n)) => n
    _ => fail("not one number: \{sql}")
  }
}

///|
/// The tag of the box with this name.
fn tag_named(name : Int64) -> @plan.HostPlan {
  At(
    ByKey(
      key=0,
      [put("box", the_box), put("name", number(name))],
      missing=Skip(Some("there is none")),
    ),
  )
}

///|
/// The program in which it was not foreseen that these rows are gone by, or changed: of each it is only
/// made sure that nobody takes it away. And these keys are not among what is held.
fn without(
  program : @plan.Program,
  rows~ : (@plan.LockPlan) -> Bool = _ => false,
  keys~ : (@plan.KeyLockPlan) -> Bool = _ => false,
) -> @plan.Program {
  {
    ..program,
    roots: program.roots.map(root => {
      ..root,
      rows: root.rows.map(l => {
        if rows(l) {
          { ..l, strength: KeyShare, }
        } else {
          l
        }
      }),
      keys: root.keys.filter(k => !keys(k)),
    }),
  }
}

///|
async test "a rule does what was not foreseen: in service too nothing of it is done" {
  let b = sets("b", "note", plus(told("y"), number(1L)))
  // Of these two it is asked at the start which is first. A dispatch in service does not ask again, but it does make sure
  // that a rule does nothing that is not known of it: what is told at the start says nothing of that.
  @debug.assert_eq(
    @meet.judged(boxes([sets("a", "note", told("x")), b])).asked.map(one => {
      one.two()
    }),
    [("a", "b")],
  )
  in_service(boxes([b]), async fn(engine, _) {
    let note = () => {
      one_number(engine, "SELECT \"note\" FROM \{@names.table("Box")}")
    }
    // Now it does not know what the rule goes by and writes.
    let how = go(engine.overlooking("b"))
    guard how.contains("NOT-FORESEEN b ") else { fail(how) }
    assert_eq(note(), 0L)
    assert_eq(
      one_number(
        engine,
        "SELECT count(*) FROM \{@names.kernel_table(Trouble)} WHERE \"kind\" = 'not_foreseen' AND \"at\" = 'b'",
      ),
      1L,
    )
    assert_eq((go(engine), note()), ("done", 4L))
  })
}

///|
async test "what is gone by and was not foreseen to be held is held in service, and all is done anew" {
  let sum = cell(Host, "Tag", "sum", Int, hops=[
    { via: "box", to: "Box", maybe: false, now: false, },
  ])
  let copies = step("a", "Tag", tag_named(1L), [Set(put("n", sum))])
  let all = boxes([copies])
  let n = "SELECT \"n\" FROM \{@names.table("Tag")}"
  let again = async fn(
    what : String,
    program : @plan.Program,
    times : Int32,
    sql : String,
    expect : Int64,
  ) {
    in_service(program, async fn(engine, asked) {
      assert_eq((what, go(engine)), (what, "done"))
      // It asks what time it is once for the dispatch, and twice for each attempt.
      assert_eq((what, asked.val), (what, 1 + 2 * times))
      assert_eq((what, one_number(engine, sql)), (what, expect))
    })
  }
  again("all is held", all, 1, n, 4L)
  again("the box is not", without(all, rows=l => l.entity == "Box"), 2, n, 4L)
  again(
    "the tag is not, and it is written",
    without(all, rows=l => l.entity == "Tag"),
    2,
    n,
    4L,
  )
  again(
    "the key it is looked for by is not",
    without(all, keys=k => k.why is LookedFor),
    2,
    n,
    4L,
  )
  let each = boxes([
    step("a", "Thing", things(yes, order=AnyOrder("each on its own")), [
      Set(put("m", number(1L))),
    ]),
    sets("b", "note", number(5L)),
  ])
  let note = "SELECT \"note\" FROM \{@names.table("Box")}"
  again("what the set belongs to is", each, 1, note, 5L)
  again(
    "what the set belongs to is not",
    without(each, rows=l => l.entity == "Box"),
    2,
    note,
    5L,
  )
}

///|
/// However many are not held, it is done anew once: all of them are found out before that. And nobody is
/// told what came of it before, be it that it is done or that it is refused.
async test "all that is not held is found out at once, and no refusal is told before" {
  let few = step(
    "a",
    "Thing",
    things(yes, order=By([{ of: "at", rising: true, }])),
    [],
  )
  let sum = cell(Host, "Thing", "sum", Int, hops=[
    { via: "box", to: "Box", maybe: false, now: false, },
  ])
  let less = @plan.Ast::Apply(Less, [of_thing("m"), sum])
  let program = (arms : Array[@plan.ArmPlan]) => {
    without(boxes([{ ..few, arms, }]), rows=l => {
      l.entity == "Thing" || l.entity == "Box"
    })
  }
  let ends = async fn(name : String, program : @plan.Program, end : String) {
    in_service(program, async fn(engine, asked) {
      for i in 0..<100 {
        @engine.seed(
          engine,
          { entity: "Thing", id: "t\{i}", },
          Map([
            ("box", Text("b1")),
            ("kind", Int(0L)),
            ("n", Int(1L)),
            ("m", Int(5L)),
            ("at", Int(i.to_int64())),
            ("state", Text("New")),
          ]),
        )
      }
      asked.val = 0
      assert_eq((name, go(engine), asked.val), (name, end, 5))
    })
  }
  ends(
    "each of a hundred is asked",
    program([
      { if_: When(less), then: Apply([Set(put("m", number(1L)))]), },
      { if_: Otherwise, then: Skip(Some("it has enough")), },
    ]),
    "done",
  )
  ends(
    "the first is refused",
    program([
      { if_: When(less), then: Apply([Set(put("m", number(1L)))]), },
      { if_: Otherwise, then: Refuse(refusal("enough")), },
    ]),
    "enough",
  )
}

///|
/// Somebody else has the box in hand and changes it. Whoever goes by it waits for that, also where it was
/// not foreseen that he goes by it.
async test "whoever goes by a row that was not foreseen waits for whoever changes it" {
  let sum = cell(Host, "Tag", "sum", Int, hops=[
    { via: "box", to: "Box", maybe: false, now: false, },
  ])
  let program = without(
    boxes([step("a", "Tag", tag_named(1L), [Set(put("n", sum))])]),
    rows=l => l.entity == "Box",
  )
  in_service(program, async fn(engine, _) {
    let env = engine.env
    guard env.driver.dialect() is Postgres else { return }
    let mut how = ""
    @async.with_task_group(async fn(group) {
      @driver.with_transaction(env.cap, env.driver, async fn(tx) {
        ignore(tx.execute("UPDATE \{@names.table("Box")} SET \"sum\" = 9", []))
        group.spawn_bg(async fn() { how = go(engine) })
        // It stands before the row, and nobody but this one can let it go on.
        for ;; {
          let waits = env.driver.query(
            "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
            [],
          )
          if waits is [row] && row.get_at(0) is Some(Int(1L)) {
            break
          }
          assert_eq(how, "")
          @async.sleep(5)
        }
      })
    })
    assert_eq(how, "done")
    assert_eq(
      one_number(engine, "SELECT \"n\" FROM \{@names.table("Tag")}"),
      9L,
    )
  })
}
