// Rules that each make a row with the same key: the key refuses it, and no order is asked for.

///|
async test "two make a row with one key" {
  let f = stool.f
  let makes = (n : Int64) => {
    @m.at(hall, e => @m.by_id(e[push_.f.hall]), (x, _) => {
      @m.always(
        @m.apply(
          @m.born(stool, _ => {
            [
              f.hall.from(x.id()),
              f.k.from(@m.lit(6L)),
              f.n.from(@m.lit(n)),
              f.m.from(@m.lit(0L)),
              f.st.born(P),
            ]
          }),
        ),
      )
    })
  }
  let go = async fn(
    name : String,
    steps : Array[@m.Step[Push]],
    by : Array[Int64],
  ) {
    came(name, "refused", stools_module(steps), [("Stool", "\"k\", \"n\"")], async fn(
      t,
    ) {
      let id = t.seed(hall, [@trial.holds(hall.f.most, 0L)])
      pushed(t, id, by)
    })
  }
  go("one rule, two causes", [makes(0L)], [1L, 1L])
  go("two rules, one cause", [makes(0L), makes(0L)], [1L])
  go("two rules, one cause, not the same row", [makes(0L), makes(1L)], [1L])
}
