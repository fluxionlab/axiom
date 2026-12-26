// The keys digests are made with: the application is opened with those it needs, wherever they are needed.

///|
struct Coupon {
  uses : @m.Field[Coupon, Int64, @m.Mutable]
}

///|
let coupon : @m.Entity[Coupon] = @m.entity(@m.name("Coupon"), c => {
  uses: c.mutable("uses", @m.int),
})

///|
struct Redeemed {
  coupon : @m.Field[Redeemed, @m.Id[Coupon], @m.Told]
  word : @m.Field[Redeemed, @m.Secret[String], @m.Told]
}

///|
let words_key : @m.DigestKey = @m.digest_key("words")

///|
/// Nothing but the turn its rule takes goes by a digest.
let redeem : @m.Interaction[Redeemed, Unit, @m.System] = @m.interaction(
  "Redeem",
  who=@m.system,
  outcome=@m.done(),
  i => {
    coupon: i.arg_id("coupon_id", coupon.name, @m.anyones()),
    word: i.arg("word", @m.secret(@m.text(least=1, most=9))),
  },
  does=(i, _) => {
    [
      @m.at(coupon, e => @m.by_id(e[i.coupon]), (p, _) => {
        @m.always(@m.apply(p.set(coupon.f.uses, @m.lit(1))))
      }).in_turn(by=(e : @m.Event[Unit, Redeemed]) => {
        [
          @m.choose(
            e[i.word].digest(words_key).equals(@m.lit("first")),
            @m.lit(0L),
            @m.lit(1L),
          ).first_least(),
        ]
      }),
    ]
  },
)

///|
async test "a key that is only gone by in the turn of a rule is asked for when the application is opened" {
  let all = [@m.module_("coupons", [coupon.part(), redeem.part()])]
  let on = async fn(store : @app.Store) {
    let none = try {
      @app.App::open(all, store~, digest_keys=[]).0.close()
      "opened"
    } catch {
      error => told_of(error)
    }
    assert_eq(none, "open App::open: not given: digest key words")
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("turn_key", async fn(url) { on(@app.postgres(url)) })
}

///|
/// With it the rule is done.
async test "a rule whose turn goes by a digest is done" {
  let on = async fn(store : @app.Store) {
    let t = @trial.Trial::open(
      [@m.module_("coupons", [coupon.part(), redeem.part()])],
      store~,
      starts_at=start,
    )
    let one = t.seed(coupon, [@trial.holds(coupon.f.uses, 0)])
    ignore(
      t
      .app()
      .dispatch(redeem, by=t.door().system("the till"), [
        redeem.f.coupon.to(one),
        redeem.f.word.to(@m.Secret::of("abc")),
      ]),
    )
    assert_eq(t.row(coupon, one).unwrap()[coupon.f.uses], 1)
    t.close()
  }
  on(@app.sqlite(":memory:"))
  @bench.on_postgres("turn_digest", async fn(url) { on(@app.postgres(url)) })
}

///|
struct Restock {
  coupon : @m.Field[Restock, @m.Id[Coupon], @m.Told]
  nth : @m.Field[Restock, Int64, @m.Told]
}

///|
/// Its decision takes neither of what it is given: the rule finds the coupon by the one and takes its turn
/// by the other.
let restock : @m.Interaction[Restock, Unit, @m.System] = @m.interaction(
  "Restock",
  who=@m.system,
  outcome=@m.done(),
  i => {
    coupon: i.arg_id("coupon_id", coupon.name, @m.anyones()),
    nth: i.arg("nth", @m.int),
  },
  decide=(_, _, _) => [],
  does=(i, _) => {
    [
      @m.at(coupon, e => @m.by_id(e[i.coupon]), (c, _) => {
        @m.always(@m.apply(c.set(coupon.f.uses, @m.lit(0))))
      }).in_turn(by=(e : @m.Event[Unit, Restock]) => [e[i.nth].first_least()]),
    ]
  },
)

///|
async test "what is asked for only to tell the turn of a rule is not left over" {
  let t = @trial.Trial::open(
    [@m.module_("coupons", [coupon.part(), restock.part()])],
    store=@app.sqlite(":memory:"),
    starts_at=start,
  )
  let one = t.seed(coupon, [@trial.holds(coupon.f.uses, 3)])
  ignore(
    t
    .app()
    .dispatch(restock, by=t.door().system("the till"), [
      restock.f.coupon.to(one),
      restock.f.nth.to(1),
    ]),
  )
  assert_eq(t.row(coupon, one).unwrap()[coupon.f.uses], 0)
  assert_eq(t.loose_ends().payload, [])
  t.close()
}
