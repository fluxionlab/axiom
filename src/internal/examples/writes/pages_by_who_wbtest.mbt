// Pages in an order that goes by personal data, asked of the name itself and by whether the row still counts:
// where the next page begins is told by the row alone, and nothing that was worked out of the name is in it.

///|
struct Hung {
  id : @m.Field[Hung, @m.Id[Portrait], @m.Shown]
}

///|
let anybody_looks : @m.Grant[Portrait] = @m.grant(
  "anybody_looks",
  of=portrait,
  to=me,
  allows=(p, _) => p[portrait.f.mark].equals(@m.lit(0L)),
  shows=p => [p.name.see(), p.mark.see(), p.wall.see()],
)

///|
/// `beside`: by whether she hangs on the same wall, and not by whether it is she.
fn hung(by_who : Bool, beside~ : Bool) -> @m.Query[Hung] {
  @m.query(
    "hung",
    of=portrait,
    under=[anybody_looks],
    at_most=1,
    q => { id: q.id(), },
    order=(p, _, _) => {
      let is_it = if beside {
        p.has_visible([anybody_looks], o => {
          o[portrait.f.wall].equals(p[portrait.f.wall]) &
          is_ann(by_who, o.id(), o[portrait.f.name])
        })
      } else {
        is_ann(by_who, p.id(), p[portrait.f.name])
      }
      @m.sorted([is_it.desc()])
    },
  )
}

///|
/// What the cursor goes on by, and what the next page comes to once whoever the last row was of is erased.
async fn goes_on_by(
  by_who : Bool,
  store : @app.Store,
  beside~ : Bool,
) -> String {
  let look = hung(by_who, beside~)
  let t = @trial.Trial::open(
    [..portraits(by_who), @m.module_("looks", [user.part(), look.part()])],
    store~,
    starts_at=start,
  )
  let (_, by) = a_member(t, "Cat")
  let ann = t.seed(sitter, [@trial.holds(sitter.f.standing, Welcome)])
  for _ in 0..<2 {
    ignore(hang_ann(t, ann))
  }
  guard t.app().ask(look, by~, []).next is Some(next) else {
    fail("there are two")
  }
  let what = if next.text.contains("\"row\":") {
    "the row"
  } else if next.text.contains("\"keys\":[true,") {
    "whether it is she"
  } else {
    next.text
  }
  ignore(
    t
    .app()
    .dispatch(goes_, by=t.door().system("the clerk"), [goes_.f.of.to(ann)]),
  )
  let then = code(() => ignore(t.app().ask(look, by~, [], after=next)))
  t.close()
  "\{what}, then \{then}"
}

///|
async test "where a page goes on tells nothing of a name, be it asked itself or by whether the row counts" {
  let wrong = []
  let on = async fn(
    db : String,
    by_who : Bool,
    beside : Bool,
    store : @app.Store,
  ) {
    let said = goes_on_by(by_who, store, beside~) catch {
      error => told_of(error)
    }
    let right = if beside {
      // Whether one of those was erased is not asked, so an order that goes by it is not opened.
      "open hung: a read speaks of a row it does not have"
    } else {
      "the row, then cursor_expired"
    }
    if said != right {
      wrong.push(
        "\n\{db}, \{if by_who { "asked" } else { "written out" }}, beside \{beside}: by \{said}",
      )
    }
  }
  for by_who in [false, true] {
    for beside in [false, true] {
      on("SQLite", by_who, beside, @app.sqlite(":memory:"))
      @bench.on_postgres("goes_on_by", async fn(url) {
        on("PostgreSQL", by_who, beside, @app.postgres(url))
      })
    }
  }
  assert_eq(wrong.join(""), "")
}
