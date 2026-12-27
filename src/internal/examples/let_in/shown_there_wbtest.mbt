// What a policy shows of another row, that a reference leads to: it is shown whatever the policies over there say, and
// the listing of the application tells of it where they may not show it.

///|
priv struct Hut {
  key_at : @m.Field[Hut, String, @m.Fixed]
  shut : @m.Field[Hut, Bool, @m.Fixed]
}

///|
priv struct Stay {
  hut : @m.Field[Stay, @m.Id[Hut], @m.Link]
}

///|
let hut_pen : @m.Pen[Hut] = @m.pen(@m.name("Hut"), c => {
  key_at: c.col("key_at", plain(40)),
  shut: c.col("shut", @m.bool),
})

///|
let hut : @m.Entity[Hut] = hut_pen.entity()

///|
let stay_pen : @m.Pen[Stay] = @m.pen(@m.name("Stay"), c => {
  hut: c.refers("hut_id", hut.name),
})

///|
let stay : @m.Entity[Stay] = stay_pen.entity()

///|
/// Whoever has booked a stay is told where the key is, of whatever hut it is.
let stays_all : @m.Grant[Stay] = @m.grant(
  "stays_all",
  of=stay,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=s => [s.hut.then(hut.f.key_at).see()],
)

///|
/// `shut`: of one that is shut nobody sees the row. None: of each he sees it. `shows`: what of it.
fn huts_seen(
  shut : Bool?,
  shows : (Hut) -> Array[@m.See[Hut]],
) -> @m.Grant[Hut] {
  @m.grant(
    "huts_seen",
    of=hut,
    to=@m.anyone,
    allows=(h, _) => {
      match shut {
        Some(b) => h[hut.f.shut].equals(@m.lit(b))
        None => @m.lit(true)
      }
    },
    shows~,
  )
}

///|
priv struct Builds {
  shut : @m.Field[Builds, Bool, @m.Told]
  huts : @m.Appends[Builds, Hut]
  stays : @m.Appends[Builds, Stay]
}

///|
let builds : @m.Interaction[Builds, Unit, @m.System] = @m.interaction(
  "Builds",
  who=@m.system,
  outcome=@m.done(),
  i => {
    shut: i.arg("shut", @m.bool),
    huts: i.appends(hut),
    stays: i.appends(stay),
  },
  decide=(ctx, a, i) => {
    let new = hut_pen.numbered(ctx, i.huts, [
      hut.f.key_at.to("under the stone"),
      hut.f.shut.to(a[i.shut]),
    ])
    [new.row(), stay_pen.row(i.stays, [stay.f.hut.to(new.id())])]
  },
)

///|
priv struct KeyOf {
  key_at : @m.Field[KeyOf, String, @m.Shown]
}

///|
let keys_of_stays : @m.Query[KeyOf] = @m.query(
  "keys_of_stays",
  of=stay,
  under=[stays_all],
  at_most=10,
  q => { key_at: q.shows("key_at", stay.f.hut.then(hut.f.key_at)), },
)

///|
priv struct HutId {
  id : @m.Field[HutId, @m.Id[Hut], @m.Shown]
}

///|
fn huts(under : @m.Grant[Hut]) -> @m.Query[HutId] {
  @m.query("huts", of=hut, under=[under], at_most=10, q => { id: q.id(), })
}

///|
fn mountain(huts : @m.Query[HutId]?) -> Array[@m.Module] {
  let parts = [hut.part(), stay.part(), builds.part(), keys_of_stays.part()]
  huts.iter().each(q => parts.push(q.part()))
  [@m.module_("mountain", parts)]
}

///|
/// The lines of the listing under this heading.
fn told_under(heading : String, modules : Array[@m.Module]) -> Array[String] {
  let lines = @app.listing(modules).split("\n").map(l => l.to_owned()).collect()
  guard lines.search("== \{heading}") is Some(at) else { return [] }
  lines[at + 1:]
  .iter()
  .take_while(l => l != "" && !l.has_prefix("== "))
  .collect()
}

///|
fn told_there(modules : Array[@m.Module]) -> Array[String] {
  told_under(
    "shown of another row, whatever the policies over there say", modules,
  )
}

///|
let of_keys : Array[String] = [
  "stays_all: hut_id.key_at, also of a Hut that no policy of Hut shows him",
]

///|
async test "what is shown of a row that he may not see is shown all the same, and the listing tells of it" {
  let open_ones = huts(huts_seen(Some(false), h => [h.key_at.see()]))
  let modules = mountain(Some(open_ones))
  stores("let_in_shown_there", async fn(store) {
    let (app, door) = @app.App::open(modules, store~)
    let build = async fn(shut) {
      ignore(
        app.dispatch(builds, by=door.system("the builder"), [
          builds.f.shut.to(shut),
        ]),
      )
    }
    build(true)
    // The only hut there is he does not see, and where its key is he is told.
    assert_eq(app.ask(open_ones, by=@m.not_signed_in, []).rows.length(), 0)
    let keys = app.ask(keys_of_stays, by=@m.not_signed_in, []).rows
    assert_eq(keys.map(r => r[keys_of_stays.f.key_at]), ["under the stone"])
    app.close()
  })
  assert_eq(told_there(modules), of_keys)
}

///|
test "of what the policies over there are sure to show him, or where there is none, the listing says nothing" {
  // Nobody has said of any hut that it is hidden from somebody.
  assert_eq(told_there(mountain(None)), [])
  let all = (h : Hut) => [h.key_at.see()]
  assert_eq(told_there(mountain(Some(huts(huts_seen(None, all))))), [])
  // Each row is seen, and this column of it is not.
  let others = (h : Hut) => [h.shut.see()]
  assert_eq(told_there(mountain(Some(huts(huts_seen(None, others))))), of_keys)
}
