///|
async test "an offer changes itself by what an edit has come to" {
  on_each("edited", async fn(t) {
    let app = t.app()
    let (_, ann) = a_member(t, "Ann")
    let made = app.dispatch(make_offer, by=ann, [
      make_offer.f.title.to("a lamp"),
      make_offer.f.price.to(money_of(1250L)),
    ])
    guard made.born(offer) is [lamp] else { fail("no offer") }
    guard made.version(offer, lamp) is Some(first) else { fail("no version") }
    let e = edit_offer.f
    let edit = (
      title : @m.Edit[String],
      units : Int64,
      looked : @m.Version[Offer],
    ) => {
      app.dispatch(
        edit_offer,
        by=ann,
        [e.offer.to(lamp), e.title.to(title), e.price.to(To(money_of(units)))],
        seen=[e.offer.looked_at(looked)],
      )
    }
    let done = edit(Keep, 900L, first)
    guard t.row(offer, lamp) is Some(row) else { fail("no row") }
    assert_eq(row[offer.f.title], "a lamp")
    assert_eq(row[offer.f.price], money_of(900L))
    assert_eq(t.rows(edited).length(), 1)
    guard done.version(offer, lamp) is Some(second) else { fail("no version") }
    println("moved on: \{code(() => ignore(edit(Keep, 100L, first)))}")
    guard t.row(offer, lamp) is Some(row) else { fail("no row") }
    assert_eq(row[offer.f.price], money_of(900L))
  })
}
