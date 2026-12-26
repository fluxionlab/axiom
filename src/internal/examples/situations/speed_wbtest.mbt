// How long a dispatch takes where a layer has as many turns as there are rows, against one that finds
// the same rows and leaves them as they are. Only where it is asked for: `AXIOM_ROWS=30,100,300`.

///|
async test "many turns in one layer" {
  let sizes = if @env.get_env_var("AXIOM_ROWS") is Some(s) {
    s.split(",").to_array().map(x => @string.parse_int(x))
  } else {
    []
  }
  for size in sizes {
    let stools = Array::makei(size, i => (i.to_int64(), 0L, 0L, "p"))
    let time = async fn(cond : C) {
      let one : R = {
        how: Each(None, false, false, false),
        cond,
        yes: { n: None, m: None, move_: 2, },
        other: None,
        place: None,
      }
      let t = @env.now()
      let (got, _) = engine_does(
        @app.sqlite(":memory:"),
        [one],
        false,
        [1L],
        stools,
        0L,
        false,
      )
      (
        (@env.now() - t).reinterpret_as_int64(),
        got.split("|").to_array()[1].to_owned(),
      )
    }
    let (idle, a) = time(NLess(0L))
    let (busy, b) = time(All)
    println("\{size} rows: \{busy - idle} ms (\{a} ;\{b})")
  }
}
