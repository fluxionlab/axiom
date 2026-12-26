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
  let opened = async fn(keys : Array[(@m.DigestKey, Bytes)]) {
    let (app, _) = @app.App::open(
      [@m.module_("passes", [coupon.part(), redeem.part()])],
      store=@app.sqlite(":memory:"),
      digest_keys=keys,
    ) catch {
      error => return told_of(error)
    }
    app.close()
    "opened"
  }
  assert_eq(opened([]), "open App::open: not given: digest key words")
  assert_eq(opened([(words_key, Bytes::make(32, b'k'))]), "opened")
}
