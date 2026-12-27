// A decision that has asked what time it is hands over one row, and a great many rows two steps below it
// change with that: all of them are held at once, and it does not begin again for each.

///|
enum Fence {
  Standing
  Down
}

///|
impl @m.Choice for Fence with fn text(self) {
  match self {
    Standing => "standing"
    Down => "down"
  }
}

///|
impl @m.State for Fence with fn next(self) {
  match self {
    Standing => [Down]
    Down => []
  }
}

///|
struct Field_ {
  since : @m.Field[Field_, Int64, @m.Fixed]
}

///|
let field_ : @m.Pen[Field_] = @m.pen(@m.name("Meadow"), c => {
  since: c.col("since", @m.int),
})

///|
struct Row_ {
  meadow : @m.Field[Row_, @m.Id[Field_], @m.Link]
  fence : @m.Field[Row_, Fence, @m.Staged]
}

///|
let row_ : @m.Pen[Row_] = @m.pen(@m.name("FenceRow"), c => {
  meadow: c.refers("meadow_id", field_.entity().name),
  fence: c.state("fence", all=[Standing, Down], born=[Standing]),
})

///|
struct Post_ {
  row : @m.Field[Post_, @m.Id[Row_], @m.Link]
  fence : @m.Field[Post_, Fence, @m.Staged]
}

///|
let post_ : @m.Pen[Post_] = @m.pen(@m.name("FencePost"), c => {
  row: c.refers("row_id", row_.entity().name),
  fence: c.state("fence", all=[Standing, Down], born=[Standing]),
})

///|
struct Flood {
  meadow : @m.Field[Flood, @m.Id[Field_], @m.Link]
  at : @m.Field[Flood, @m.Time, @m.Fixed]
}

///|
let flood_ : @m.Pen[Flood] = @m.pen(@m.name("Flood"), c => {
  meadow: c.refers("meadow_id", field_.entity().name),
  at: c.col("at", @m.time),
})

///|
let not_standing : @m.Refusal = @m.refusal("not_standing")

///|
struct Floods {
  meadow : @m.Field[Floods, @m.Id[Field_], @m.Told]
  rows : @m.Appends[Floods, Flood]
}

///|
let floods : @m.Interaction[Floods, Unit, @m.System] = @m.interaction(
  "Floods",
  who=@m.system,
  outcome=@m.done(),
  i => {
    meadow: i.arg_id("meadow_id", field_.entity().name, @m.anyones()),
    rows: i.appends_one(flood_.entity()),
  },
  decide=(ctx, args, i) => {
    let flood = flood_.entity().f
    [
      flood_.row(i.rows, [
        flood.meadow.to(args[i.meadow]),
        flood.at.to(ctx.now()),
      ]),
    ]
  },
)

///|
async fn all_down(store : @app.Store, n : Int32) -> Unit {
  let (meadow, row, post, flood) = (
    field_.entity(),
    row_.entity(),
    post_.entity(),
    flood_.entity(),
  )
  let trial = @trial.Trial::open(
    [
      @m.module_(
        "meadows",
        [meadow.part(), row.part(), post.part(), flood.part(), floods.part()],
        wires=w => {
          w.on(flood.born(), [
            @m.each(
              row,
              within=row.f.meadow,
              of=e => e[flood.f.meadow],
              missing=not_standing,
              where_=(r, _) => r[row.f.fence].among([Standing]),
              (r, _) => {
                @m.always(
                  row_.apply(
                    r.moves(
                      row.f.fence,
                      from=[Standing],
                      to=Down,
                      or_refuse=not_standing,
                    ),
                  ),
                )
              },
            ),
          ])
          w.on(row.f.fence.enters(Down), [
            @m.each(
              post,
              within=post.f.row,
              of=e => e.id(),
              where_=(p, _) => p[post.f.fence].among([Standing]),
              door=@m.closed(
                (r, _) => r[row.f.fence].among([Down]),
                or_refuse=not_standing,
              ),
              (p, _) => {
                post_.in_turn(
                  @m.always(
                    post_.apply(
                      p.moves(
                        post.f.fence,
                        from=[Standing],
                        to=Down,
                        or_refuse=not_standing,
                      ),
                    ),
                  ),
                )
              },
            ),
          ])
        },
      ),
    ],
    store~,
    starts_at=start,
  )
  let one = trial.seed(meadow, [@trial.holds(meadow.f.since, 0L)])
  for _ in 0..<n {
    let r = trial.seed(row, [
      @trial.holds(row.f.meadow, one),
      @trial.holds(row.f.fence, Standing),
    ])
    ignore(
      trial.seed(post, [
        @trial.holds(post.f.row, r),
        @trial.holds(post.f.fence, Standing),
      ]),
    )
  }
  ignore(
    trial
    .app()
    .dispatch(floods, by=trial.door().system("the river"), [
      floods.f.meadow.to(one),
    ]),
  )
  assert_eq(trial.rows(post).filter(p => p[post.f.fence] is Down).length(), n)
  trial.close()
}

///|
async test "a great many rows below one that was decided are held at once" {
  all_down(@app.sqlite(":memory:"), 90)
  @bench.on_postgres("below", async fn(url) { all_down(@app.postgres(url), 90) })
}
