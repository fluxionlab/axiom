// The latest of many, with many at once who add to them and take from them.

///|
enum LineState {
  Shown
  Hidden
}

///|
impl @m.Choice for LineState with fn text(self) {
  match self {
    Shown => "shown"
    Hidden => "hidden"
  }
}

///|
impl @m.State for LineState with fn next(self) {
  match self {
    Shown => [Hidden]
    Hidden => [Shown]
  }
}

///|
struct Talk {
  last_body : @m.Field[Talk, Int64?, @m.Derived]
  last_at : @m.Field[Talk, Int64?, @m.Derived]
  first_body : @m.Field[Talk, Int64?, @m.Derived]
}

///|
let talk_pen : @m.Pen[Talk] = @m.pen(@m.name("Talk"), c => {
  last_body: c.derived("last_body", @m.opt(@m.int)),
  last_at: c.derived("last_at", @m.opt(@m.int)),
  first_body: c.derived("first_body", @m.opt(@m.int)),
})

///|
let talk : @m.Entity[Talk] = talk_pen.entity()

///|
struct Said {
  talk : @m.Field[Said, @m.Id[Talk], @m.Link]
  at : @m.Field[Said, Int64, @m.Fixed]
  body : @m.Field[Said, Int64, @m.Fixed]
  state : @m.Field[Said, LineState, @m.Staged]
}

///|
let said__pen : @m.Pen[Said] = @m.pen(@m.name("Said"), c => {
  talk: c.refers("talk_id", talk.name),
  at: c.col("at", @m.int),
  body: c.col("body", @m.int),
  state: c.state("state", all=[Shown, Hidden], born=[Shown]),
})

///|
let said_ : @m.Entity[Said] = said__pen.entity()

///|
struct Open_ {
  talks : @m.Appends[Open_, Talk]
}

///|
let open_talk : @m.Interaction[Open_, Unit, @m.System] = @m.interaction(
  "OpenTalk",
  who=@m.system,
  outcome=@m.done(),
  i => { talks: i.appends(talk), },
  decide=(_, _, i) => [talk_pen.row(i.talks, [])],
)

///|
struct Say {
  talk : @m.Field[Say, @m.Id[Talk], @m.Told]
  at : @m.Field[Say, Int64, @m.Told]
  body : @m.Field[Say, Int64, @m.Told]
  lines : @m.Appends[Say, Said]
}

///|
let say : @m.Interaction[Say, Unit, @m.System] = @m.interaction(
  "Say",
  who=@m.system,
  outcome=@m.done(),
  i => {
    talk: i.arg_id("talk_id", talk.name, @m.anyones()),
    at: i.arg("at", @m.int),
    body: i.arg("body", @m.int),
    lines: i.appends(said_),
  },
  decide=(_, args, i) => {
    [
      said__pen.row(i.lines, [
        said_.f.talk.to(args[i.talk]),
        said_.f.at.to(args[i.at]),
        said_.f.body.to(args[i.body]),
        said_.f.state.born(Shown),
      ]),
    ]
  },
)

///|
struct TurnLine {
  line : @m.Field[TurnLine, @m.Id[Said], @m.Told]
  hide : @m.Field[TurnLine, Bool, @m.Told]
}

///|
let turn : @m.Interaction[TurnLine, Unit, @m.System] = @m.interaction(
  "TurnLine",
  who=@m.system,
  outcome=@m.done(),
  i => {
    line: i.arg_id("line_id", said_.name, @m.anyones()),
    hide: i.arg("hide", @m.bool),
  },
)

///|
fn turn_rules(
  i : TurnLine,
  _ : @m.Me[TurnLine, @m.System],
) -> Array[@m.Step[TurnLine]] {
  [
    @m.at(said_, e => @m.by_id(e[i.line], missing=@m.refuse(no_slot)), (x, e) => {
      let to = (from, to) => {
        said__pen.apply(
          x.moves(said_.f.state, from=[from], to~, or_refuse=slot_closed),
        )
      }
      @m.when(e[i.hide], to(Shown, Hidden)).otherwise(to(Hidden, Shown))
    }),
  ]
}

///|
let talks : @m.Module = @m.module_(
  "talks",
  [talk.part(), said_.part(), open_talk.part(), say.part(), turn.part()],
  wires=w => {
    w.when_asked(turn, turn_rules)
    let shown = (x : @m.Raw[Said, @m.Plain]) => x[said_.f.state].among([Shown])
    let order = (x : @m.Raw[Said, @m.Plain]) => x[said_.f.at]
    w.compute(
      talk.f.last_body,
      @m.latest(
        said_,
        by=said_.f.talk,
        value=x => x[said_.f.body],
        order~,
        where_=shown,
      ),
    )
    w.compute(
      talk.f.last_at,
      @m.latest(
        said_,
        by=said_.f.talk,
        value=x => x[said_.f.at],
        order~,
        where_=shown,
      ),
    )
    w.compute(
      talk.f.first_body,
      @m.earliest(
        said_,
        by=said_.f.talk,
        value=x => x[said_.f.body],
        order~,
        where_=shown,
      ),
    )
  },
)

///|
async test "postgres: many say something in one talk, at the same moments, and hide and show it again" {
  for seed in 1..<7 {
    @bench.on_postgres("talks_rush", async fn(url) {
      let t = @trial.Trial::open(
        [talks],
        store=@app.postgres(url),
        starts_at=start,
      )
      let app = t.app()
      let system = t.door().system("the talk")
      let all = []
      for _ in 0..<2 {
        all.push(app.dispatch(open_talk, by=system, []).born(talk)[0])
      }
      let lines : Array[@m.Id[Said]] = []
      let said : Map[String, Int32] = Map([])
      let tell = (what : String) => said[what] = said.get(what).unwrap_or(0) + 1
      @async.with_task_group(fn(group) {
        for who in 0..<16 {
          group.spawn_bg(async fn() {
            let mut x = (seed * 7919 + who * 104729 + 1).reinterpret_as_uint()
            let next = (n : Int32) => {
              x = x * 1664525U + 1013904223U
              ((x >> 16) % n.reinterpret_as_uint()).reinterpret_as_int()
            }
            for k in 0..<12 {
              try {
                if next(5) < 2 || lines.is_empty() {
                  let line = app
                    .dispatch(say, by=system, [
                      say.f.talk.to(all[next(2)]),
                      say.f.at.to(next(6).to_int64()),
                      say.f.body.to((who * 100 + k).to_int64()),
                    ])
                    .born(said_)[0]
                  lines.push(line)
                  tell("said")
                } else {
                  let hide = next(3) != 0
                  // Mostly one of the last ones: they are what the talk goes by.
                  let back = next(
                    if lines.length() < 6 {
                      lines.length()
                    } else {
                      6
                    },
                  )
                  let line = lines[lines.length() - 1 - back]
                  ignore(
                    app.dispatch(turn, by=system, [
                      turn.f.line.to(line),
                      turn.f.hide.to(hide),
                    ]),
                  )
                  tell(if hide { "hidden" } else { "shown again" })
                }
              } catch {
                error => tell(told_of(error))
              }
            }
          })
        }
      })
      let wrong = t.under().env.driver.query(
        (
          #|SELECT t."id" FROM "Talk" t
          #|LEFT JOIN LATERAL (SELECT s."body", s."at" FROM "Said" s WHERE s."talk_id" = t."id" AND s."state" = 'shown'
          #|  ORDER BY s."at" DESC, s."id" COLLATE "C" DESC LIMIT 1) l ON true
          #|LEFT JOIN LATERAL (SELECT s."body" FROM "Said" s WHERE s."talk_id" = t."id" AND s."state" = 'shown'
          #|  ORDER BY s."at", s."id" COLLATE "C" LIMIT 1) f ON true
          #|WHERE t."last_body" IS DISTINCT FROM l."body" OR t."last_at" IS DISTINCT FROM l."at"
          #|  OR t."first_body" IS DISTINCT FROM f."body"
        ),
        [],
      )
      println(
        "RUSH \{seed} \{said.to_array().map(x => "\{x.0}=\{x.1}").join(" ")} wrong=\{wrong.length()}",
      )
      t.close()
      assert_eq(wrong.length(), 0)
    })
  }
}
