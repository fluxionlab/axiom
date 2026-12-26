// What a query lets out that no policy shows: refused when the application is opened, for whatever is
// made up; and where it is said as the refusal tells to say it, nothing of the column is told.

///|
/// What the application is refused with for this query.
fn refused_for(query : @plan.QueryPlan) -> Array[String] {
  let parts = @m.module_("made_up", [
    user.part(),
    team.part(),
    mate.part(),
    seat.part(),
    site.part(),
    ware.part(),
    tag.part(),
    block.part(),
  ]).plan(cap)
  @check.findings([{ ..parts, parts: [..parts.parts, Query(query)], }])
  .filter(f => f.check.has_prefix("C70"))
  .map(f => f.what)
}

///|
test "a query made up is refused if it lets something out, and only then" {
  let wrong = []
  let came : Map[String, Int32] = Map([])
  let mut fine = 0
  for seed in 0..<4000 {
    let z : Rnd = { s: seed.to_uint64() * 7919UL + 11UL, }
    let leaks : Leaks = { chances: seed % 23, what: None, }
    let query = made(z, "q", one=seed % 4 == 0, leaks~)
    let refused = refused_for(query)
    match leaks.what {
      None => fine += 1
      Some(what) => came[what] = came.get(what).unwrap_or(0) + 1
    }
    if (leaks.what is None) != refused.is_empty() {
      wrong.push(
        "\{seed}: lets out \{leaks.what.unwrap_or("nothing")}, refused with \{refused.join("; ")}",
      )
    }
    // The same program without a leak, as the comparison with the databases has it.
    let query = made(
      { s: seed.to_uint64() * 7919UL + 11UL, },
      "q",
      one=seed % 4 == 0,
    )
    let refused = refused_for(query)
    if !refused.is_empty() {
      wrong.push(
        "\{seed}: lets nothing out, refused with \{refused.join("; ")}",
      )
    }
  }
  if wrong is [_, ..] {
    fail(
      "\{wrong.length()} wrong\n\{wrong[:@cmp.minimum(8, wrong.length())].to_owned().join("\n")}",
    )
  }
  // Each way was there, and queries that let nothing out as well.
  let never = [..columns().keys(), "inner", "only_by", "only_to_exclude"].filter(c => {
      // Every policy shows the first two, and a secret goes nowhere but where it says whether he sees it.
      !came.contains(c) && !(c is ("price" | "at" | "code"))
    },
  )
  assert_eq(never, [])
  assert_true(fine > 20)
}

///|
pub struct Lit {
  least : @m.Field[Lit, Int64, @m.Given]
  most : @m.Field[Lit, Int64?, @m.Given]
  one : @m.Field[Lit, @m.Id[Lamp]?, @m.Given]
}

///|
/// Everybody sees `n` by the first, and `m` of what is open by the second.
fn lamp_grants(lamp : @m.Entity[Lamp]) -> Array[@m.Grant[Lamp]] {
  [
    @m.grant("sees_n", of=lamp, to=@m.anyone, allows=(_, _) => @m.lit(true), shows=c => {
      [c.n.see()]
    }),
    @m.grant("sees_m", of=lamp, to=@m.anyone, allows=(c, _) => c[lamp.f.open], shows=c => {
      [c.n.see(), c.m.see()]
    }),
  ]
}

///|
/// The lamps, one at a time, chosen and ordered by the number `by` tells of each.
fn lit_by(
  lamp : @m.Entity[Lamp],
  under : Array[@m.Grant[Lamp]],
  by : (@m.Line[Lamp, Lit]) -> @m.Expr[Lamp, Lit, Int64],
) -> @m.Query[Lit] {
  @m.query(
    "lit",
    of=lamp,
    under~,
    at_most=1,
    q => {
      ignore(q.id())
      ignore(q.shows("n", lamp.f.n))
      {
        least: q.arg("least", @m.int),
        most: q.arg("most", @m.opt(@m.int)),
        one: q.arg_id_opt("one", lamp.name, visible_by=under),
      }
    },
    where_=(c, q, f) => {
      by(c).at_least(q[f.least]) &
      q.if_given(f.most, v => c[lamp.f.m].at_most(v)) &
      q.if_given(f.one, v => c.id().equals(v))
    },
    order=(c, _, _) => @m.sorted([by(c).desc()]),
  )
}

///|
/// Goes through these lamps with the query, in a database of its own.
async fn with_lamps(
  lamp : @m.Entity[Lamp],
  query : @m.Query[Lit],
  rows : Array[(String, Array[@plan.Value])],
  look : async (@trial.Bench) -> Unit,
  postgres~ : Bool,
) -> Unit {
  let program = {
    ..@plan.Program::empty(),
    entities: [lamp_plan(lamp)],
    queries: [query.plan(cap)],
  }
  if postgres {
    @trial.on_postgres("let_out", url => {
      let bench = @trial.Bench::postgres(
        url~,
        schema="axiom_test_let_out",
        program,
        Map([]),
      )
      lamps_put(bench, lamp, rows~)
      look(bench)
      bench.close()
    })
  } else {
    @trial.on_sqlite(program, Map([]), bench => {
      lamps_put(bench, lamp, rows~)
      look(bench)
    })
  }
}

///|
/// All that comes back to somebody who tries one number after the other: every page with its rows and the
/// text the next one starts with, and how many there are.
async fn all_that_comes_back(
  lamp : @m.Entity[Lamp],
  query : @m.Query[Lit],
  rows : Array[(String, Array[@plan.Value])],
  postgres~ : Bool,
) -> Array[String] {
  let out = []
  let nobody = @m.not_signed_in.plan(cap)
  with_lamps(
    lamp,
    query,
    rows,
    bench => {
      let { env, tables, .. } = bench.engine
      for least in 0..<6 {
        let args : @plan.Cells = {
          "least": Int(least.to_int64()),
          "most": Null,
          "one": Null,
        }
        let mut after = None
        for ;; {
          let page = ask(env, tables, nobody, query.plan(cap), args, after~)
          out.push("\{least}: \{@debug.to_string(page)}")
          guard page.next is Some(next) else { break }
          after = Some(next)
        }
        out.push(
          "\{least}: \{count(env, tables, nobody, query.plan(cap), args)}",
        )
      }
    },
    postgres~,
  )
  out
}

///|
/// Lamps of which `b` is open and the others are not. `m` is what the others have there.
fn lamps_of(m : Array[Int64]) -> Array[(String, Array[@plan.Value])] {
  [
    ("a", [Bool(false), Bool(true), Int(1L), Int(m[0]), Null]),
    ("b", [Bool(true), Bool(true), Int(2L), Int(3L), Null]),
    ("c", [Bool(false), Bool(true), Int(3L), Int(m[1]), Null]),
  ]
}

///|
async fn nothing_told_of_what_is_hidden(postgres~ : Bool) -> Unit {
  let lamp = lamp_with("yes")
  let both = lamp_grants(lamp)
  let told = async fn(query, rows) {
    all_that_comes_back(lamp, query, rows, postgres~)
  }
  // As it was let through before: what he may not see decides what comes back.
  let plain = lit_by(lamp, both, c => c[lamp.f.m])
  assert_true(
    told(plain, lamps_of([1L, 5L])) != told(plain, lamps_of([4L, 2L])),
  )
  // With what counts where he may not see it, it does not, and `b` still goes by its own.
  let or_hidden = lit_by(lamp, both, c => {
    c.visible_or(lamp.f.m, hidden=@m.lit(0))
  })
  let once = told(or_hidden, lamps_of([1L, 5L]))
  assert_eq(told(or_hidden, lamps_of([4L, 2L])), once)
  assert_eq(once.filter(x => x.has_prefix("3: ")).length(), 2)
  assert_true(
    once.contains("0: 3") && once.contains("3: 1") && once.contains("4: 0"),
  )
  // Said by the policy: of a lamp that is not let through nothing is told, not even that there is one.
  let by_policy = lit_by(lamp, [both[1]], c => c[lamp.f.m])
  let once = told(by_policy, lamps_of([1L, 5L]))
  assert_eq(told(by_policy, lamps_of([4L, 2L])), once)
  assert_eq(told(by_policy, [lamps_of([0L, 0L])[1]]), once)
  assert_true(once.contains("0: 1") && once.contains("4: 0"))
}

///|
async test "sqlite: nothing that comes back tells of a column that is hidden" {
  nothing_told_of_what_is_hidden(postgres=false)
}

///|
async test "postgres: nothing that comes back tells of a column that is hidden" {
  nothing_told_of_what_is_hidden(postgres=true)
}

///|
/// Somebody who gives what goes by a column he may not see is told so whichever row he names, and one he
/// does not see is answered as one that is not there.
async fn the_same_for_any_row(postgres~ : Bool) -> Unit {
  let lamp = lamp_with("yes")
  let open_only : @m.Grant[Lamp] = @m.grant(
    "sees_open",
    of=lamp,
    to=@m.anyone,
    allows=(c, _) => c[lamp.f.open],
    shows=c => [c.n.see()],
  )
  let query = lit_by(lamp, [open_only], c => c[lamp.f.n])
  with_lamps(
    lamp,
    query,
    lamps_of([1L, 5L]),
    bench => {
      let { env, tables, .. } = bench.engine
      let answer = async fn(one : String, most : @plan.Value) {
        let args : @plan.Cells = {
          "least": Int(0L),
          "most": most,
          "one": Text(one),
        }
        ask(
          env,
          tables,
          @m.not_signed_in.plan(cap),
          query.plan(cap),
          args,
          after=None,
        ).rows
        .map(r => r.id)
        .join(" ") catch {
          Refused(r, ..) => "\{r.code} \{r.status}"
          e => raise e
        }
      }
      // `b` he sees, `a` he does not, and `x` is none.
      assert_eq([answer("b", Null), answer("a", Null), answer("x", Null)], [
        "b", "not_found 404", "not_found 404",
      ])
      for most in [0L, 3L] {
        assert_eq(
          [
            answer("b", Int(most)),
            answer("a", Int(most)),
            answer("x", Int(most)),
          ],
          [
            "filter_not_allowed 403", "filter_not_allowed 403", "filter_not_allowed 403",
          ],
        )
      }
    },
    postgres~,
  )
}

///|
async test "sqlite: what he may not go by is refused alike for every row" {
  the_same_for_any_row(postgres=false)
}

///|
async test "postgres: what he may not go by is refused alike for every row" {
  the_same_for_any_row(postgres=true)
}

///|
/// A policy that shows nothing: the rows are counted, and none is handed over.
async fn only_counted(postgres~ : Bool) -> Unit {
  let lamp = lamp_with("yes")
  let counts : @m.Grant[Lamp] = @m.grant(
    "counts",
    of=lamp,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows=_ => [],
  )
  let query = lit_by(lamp, [counts], _ => @m.lit(1))
  with_lamps(
    lamp,
    query,
    lamps_of([1L, 5L]),
    bench => {
      let { env, tables, .. } = bench.engine
      let nobody = @m.not_signed_in.plan(cap)
      let args : @plan.Cells = { "least": Int(0L), "most": Null, "one": Null }
      assert_eq(count(env, tables, nobody, query.plan(cap), args), 3)
      let told = "\{@debug.to_string(ask(env, tables, nobody, query.plan(cap), args, after=None))}" catch {
          Broken(why) => why
          e => raise e
        }
      assert_eq(
        told, "lit: the policy counts shows nothing, so its rows can only be counted",
      )
    },
    postgres~,
  )
}

///|
async test "sqlite: where nothing is shown the rows are only counted" {
  only_counted(postgres=false)
}

///|
async test "postgres: where nothing is shown the rows are only counted" {
  only_counted(postgres=true)
}

///|
#derive(Eq)
pub(all) enum LampsBy {
  ByN
  ByM
}

///|
pub impl @m.Choice for LampsBy with fn text(self) {
  match self {
    ByN => "n"
    ByM => "m"
  }
}

///|
pub struct Sorted_ {
  way : @m.Field[Sorted_, LampsBy, @m.Given]
}

///|
/// He chooses the order himself, and one of the two goes by a column that not every policy shows: whoever does not
/// see it everywhere is refused that order, and only that one.
async fn chosen_by_hidden(postgres~ : Bool) -> Unit {
  let lamp = lamp_with("yes")
  let query : @m.Query[Sorted_] = @m.query(
    "sorted",
    of=lamp,
    under=lamp_grants(lamp),
    at_most=3,
    q => {
      ignore(q.id())
      { way: q.arg("way", @m.one_of([ByN, ByM])), }
    },
    order=(c, q, f) => {
      q.choose(f.way, all=[ByN, ByM], way => {
        match way {
          ByN => [c[lamp.f.n].asc()]
          ByM => [c[lamp.f.m].asc()]
        }
      })
    },
  )
  let plan = query.plan(cap)
  let program = {
    ..@plan.Program::empty(),
    entities: [lamp_plan(lamp)],
    queries: [plan],
  }
  let look = async fn(bench : @trial.Bench) {
    lamps_put(bench, lamp, rows=lamps_of([1L, 5L]))
    let { env, tables, .. } = bench.engine
    let by = @m.not_signed_in.plan(cap)
    let said = async fn(way : String) {
      let args : @plan.Cells = { "way": Text(way) }
      let rows = ask(env, tables, by, plan, args, after=None).rows
        .map(r => r.id)
        .join(" ") catch {
          Refused(r, ..) => r.code
          e => raise e
        }
      let n = count(env, tables, by, plan, args).to_string() catch {
        Refused(r, ..) => r.code
        e => raise e
      }
      (rows, n)
    }
    assert_eq(said("n"), ("a b c", "3"))
    assert_eq(said("m"), ("filter_not_allowed", "filter_not_allowed"))
  }
  if postgres {
    @trial.on_postgres("chosen_by_hidden", url => {
      let bench = @trial.Bench::postgres(
        url~,
        schema="axiom_test_chosen_by_hidden",
        program,
        Map([]),
      )
      look(bench)
      bench.close()
    })
  } else {
    @trial.on_sqlite(program, Map([]), look)
  }
}

///|
async test "sqlite: an order he chooses by what he may not see is refused" {
  chosen_by_hidden(postgres=false)
}

///|
async test "postgres: an order he chooses by what he may not see is refused" {
  chosen_by_hidden(postgres=true)
}
