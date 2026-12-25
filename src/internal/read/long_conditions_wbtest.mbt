// Conditions with many parts or many brackets, and lists with very many ids, are answered as short
// ones are.

///|
/// `n` is one of the first `count` numbers from 3 on, written out one by one.
fn one_of_many(
  c : @m.Line[Lamp, Lamps],
  f : Lamp,
  count : Int32,
) -> @m.Expr[Lamp, Lamps, Bool] {
  let mut out = c[f.n].equals(@m.lit(3L))
  for i in 1..<count {
    out = out | c[f.n].equals(@m.lit(3L + i.to_int64()))
  }
  out
}

///|
/// The same as one after the other is added at the front.
fn one_of_many_the_other_way(
  c : @m.Line[Lamp, Lamps],
  f : Lamp,
  count : Int32,
) -> @m.Expr[Lamp, Lamps, Bool] {
  let mut out = c[f.n].equals(@m.lit(3L))
  for i in 1..<count {
    out = c[f.n].equals(@m.lit(3L + i.to_int64())) | out
  }
  out
}

///|
/// `n` is none of `count` numbers from 4 on: every one of the parts has to hold.
fn none_of_many(
  c : @m.Line[Lamp, Lamps],
  f : Lamp,
  count : Int32,
) -> @m.Expr[Lamp, Lamps, Bool] {
  let mut out = c[f.n].more(@m.lit(2L))
  for i in 1..<count {
    out = out & c[f.n].equals(@m.lit(3L + i.to_int64())).negate()
  }
  out
}

///|
/// The same turned around so many times.
fn turned(
  c : @m.Line[Lamp, Lamps],
  f : Lamp,
  count : Int32,
) -> @m.Expr[Lamp, Lamps, Bool] {
  let mut out = c[f.n].equals(@m.lit(3L))
  for _ in 0..<count {
    out = out.negate()
  }
  out
}

///|
async fn very_long(postgres~ : Bool) -> Array[String] {
  let lamp = lamp_with("yes")
  let f = lamp.f
  let out = []
  for count in [20, 200] {
    for
      one in [
        ("parts", lamps_where(lamp, c => one_of_many(c, f, count))),
        ("brackets", lamps_where(lamp, c => turned(c, f, count))),
      ] {
      out.append(
        lamps_say("\{count} \{one.0}", lamp, one.1, "b d, 2", postgres~),
      )
    }
  }
  out
}

///|
/// More of them than SQLite goes deep.
async fn five_thousand(postgres~ : Bool) -> Array[String] {
  let lamp = lamp_with("yes")
  let f = lamp.f
  let count = 5000
  let out = []
  for
    one in [
      ("or", lamps_where(lamp, c => one_of_many(c, f, count)), "b d, 2"),
      (
        "or, the other way",
        lamps_where(lamp, c => one_of_many_the_other_way(c, f, count)),
        "b d, 2",
      ),
      ("and", lamps_where(lamp, c => none_of_many(c, f, count)), "a b d, 3"),
      (
        "and, by a policy",
        lamps_where(
          lamp,
          allows=c => {
            let mut out = c[f.n].more(@m.lit(2L))
            for i in 1..<count {
              out = out & c[f.n].equals(@m.lit(3L + i.to_int64())).negate()
            }
            out
          },
          _ => @m.lit(true),
        ),
        "a b d, 3",
      ),
      (
        "or, and it is not so",
        lamps_where(lamp, c => one_of_many(c, f, count).negate()),
        "a c, 2",
      ),
    ] {
    out.append(lamps_say(one.0, lamp, one.1, one.2, postgres~))
  }
  out
}

///|
async test "sqlite: a condition of five thousand parts is answered" {
  assert_eq(five_thousand(postgres=false), [])
}

///|
async test "postgres: a condition of five thousand parts is answered" {
  assert_eq(five_thousand(postgres=true), [])
}

///|
async test "sqlite: a condition of two hundred parts or brackets is answered" {
  assert_eq(very_long(postgres=false), [])
}

///|
async test "postgres: a condition of two hundred parts or brackets is answered" {
  assert_eq(very_long(postgres=true), [])
}

///|
pub struct Listed {
  ids : @m.Field[Listed, Array[@m.Id[Lamp]], @m.Given]
  lamp : @m.Field[Listed, @m.Id[Lamp], @m.Shown]
}

///|
/// Ids that are asked for by a list: none, one, one twice, and five thousand of which two are there.
async fn very_many_ids(postgres~ : Bool) -> Array[String] {
  let lamp = lamp_with("yes")
  let all : @m.Grant[Lamp] = @m.grant(
    "all",
    of=lamp,
    to=@m.anyone,
    allows=(_, _) => @m.lit(true),
    shows=c => [c.n.see()],
  )
  let q = @m.query(
    "listed",
    of=lamp,
    under=[all],
    at_most=9,
    q => Listed::{ ids: q.arg_ids("ids", lamp.name), lamp: q.id(), },
    where_=(c, q, f) => c.id().in_list(q[f.ids]),
  )
  let program = {
    ..@plan.Program::empty(),
    entities: [lamp_plan(lamp)],
    queries: [q.plan(cap)],
  }
  let out = []
  let look = async fn(bench : @trial.Bench) {
    lamps_put(bench, lamp)
    let many = Array::makei(5000, i => "no '\{i}'")
    many[4999] = "d"
    many[17] = "b"
    for
      one in [
        ([], ""),
        (["b"], "b"),
        (["b", "b", "B", "b "], "b"),
        (many, "b d"),
      ] {
      let args : @plan.Cells = { "ids": Many(one.0.map(s => Text(s))) }
      let page = ask(
        bench.engine.env,
        bench.engine.tables,
        @m.not_signed_in.plan(cap),
        q.plan(cap),
        args,
        after=None,
      )
      let got = page.rows.map(r => r.id).join(" ")
      if got != one.1 {
        out.push("of \{one.0.length()}: \{got}; and not \{one.1}")
      }
    }
  }
  if postgres {
    @trial.on_postgres("listed", url => {
      let bench = @trial.Bench::postgres(
        url~,
        schema="axiom_test_listed",
        program,
        Map([]),
      )
      look(bench)
      bench.close()
    })
  } else {
    @trial.on_sqlite(program, Map([]), look)
  }
  out
}

///|
async test "sqlite: rows are asked for by a list of any length" {
  assert_eq(very_many_ids(postgres=false), [])
}

///|
async test "postgres: rows are asked for by a list of any length" {
  assert_eq(very_many_ids(postgres=true), [])
}
