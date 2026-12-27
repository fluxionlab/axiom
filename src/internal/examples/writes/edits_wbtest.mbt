// What a payload says a column shall become: it leaves it as it is, changes it or empties it.

///|
struct Page {
  size : @m.Field[Page, Int64, @m.Kept]
  price : @m.Field[Page, Int64?, @m.Kept]
}

///|
let page_pen : @m.Pen[Page] = @m.pen(@m.name("Page"), c => {
  size: c.kept("size", @m.int, starts=1L),
  price: c.kept("price", @m.opt(@m.int), starts=Some(1L)),
})

///|
let page : @m.Entity[Page] = page_pen.entity()

///|
struct NewPage {
  pages : @m.Appends[NewPage, Page]
}

///|
let new_page : @m.Interaction[NewPage, Unit, @m.System] = @m.interaction(
  "NewPage",
  who=@m.system,
  outcome=@m.done(),
  i => { pages: i.appends(page), },
  decide=(ctx, _, i) => [page_pen.numbered(ctx, i.pages, []).row()],
)

///|
struct EditPage {
  page : @m.Field[EditPage, @m.Id[Page], @m.Told]
  size : @m.Field[EditPage, @m.Edit[Int64], @m.Told]
  price : @m.Field[EditPage, @m.Edit[Int64?], @m.Told]
}

///|
let edit_page : @m.Interaction[EditPage, Unit, @m.System] = @m.interaction(
  "EditPage",
  who=@m.system,
  outcome=@m.done(),
  i => {
    page: i.arg_id("page_id", page.name, @m.anyones()),
    size: i.arg("size", @m.edit(@m.int)),
    price: i.arg("price", @m.edit(@m.opt(@m.int))),
  },
)

///|
fn edit_page_rules(
  i : EditPage,
  _ : @m.Me[EditPage, @m.System],
) -> Array[@m.Step[EditPage]] {
  [
    @m.at(page, e => @m.by_id(e[i.page], missing=@m.refuse(no_page)), (p, e) => {
      @m.always(
        page_pen.apply(p.set_if_given(page.f.size, e[i.size]), more=[
          p.set_if_given(page.f.price, e[i.price]),
        ]),
      )
    }),
  ]
}

///|
let no_page : @m.Refusal = @m.refusal("no_page", status=404)

///|
let pages : @m.Module = @m.module_(
  "pages",
  [page.part(), new_page.part(), edit_page.part()],
  wires=w => w.when_asked(edit_page, edit_page_rules),
)

///|
async test "a change that is not given leaves the column as it is" {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open([pages], store~, starts_at=start)
    let system = trial.door().system("the clock")
    let one = trial.app().dispatch(new_page, by=system, []).born(page)[0]
    let { page: which, size, price, } = edit_page.f
    let after = async fn(size_ : @m.Edit[Int64], price_ : @m.Edit[Int64?]) {
      ignore(
        trial
        .app()
        .dispatch(edit_page, by=system, [
          which.to(one),
          size.to(size_),
          price.to(price_),
        ]),
      ) catch {
        error => fail(told_of(error))
      }
      let engine = trial.under()
      engine.env.driver
      .query("SELECT \"size\", \"price\" FROM \{@names.table("Page")}", [])
      .map(r => (r.get_at(0), r.get_at(1)))
    }
    assert_eq(after(Keep, Keep), [(Some(Int(1L)), Some(Int(1L)))])
    assert_eq(after(To(2L), Keep), [(Some(Int(2L)), Some(Int(1L)))])
    assert_eq(after(Keep, To(Some(3L))), [(Some(Int(2L)), Some(Int(3L)))])
    assert_eq(after(Keep, To(None)), [(Some(Int(2L)), Some(Null))])
    trial.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("pages", async fn(url) { on(@app.postgres(url)) })
}
