// What rules may do is told before any of them is done, and it is gone through again until nothing is added.
// That has to come to an end whatever the rules are: a row whose key cannot be told may be the one that another
// rule looks for, which makes one more out of it, and that one may again be the one that the first looks for.

///|
struct Booklet {
  nr : @m.Field[Booklet, Int64, @m.Mutable]
}

///|
let booklet_pen : @m.Pen[Booklet] = @m.pen(@m.name("Booklet"), c => {
  nr: c.mutable("nr", @m.int),
})

///|
let booklet : @m.Entity[Booklet] = booklet_pen.entity()

///|
struct Coupon {
  booklet : @m.Field[Coupon, @m.Id[Booklet], @m.Link]
  code : @m.Field[Coupon, Int64, @m.Mutable]
  next : @m.Field[Coupon, Int64, @m.Mutable]
}

///|
let coupon_pen : @m.Pen[Coupon] = @m.pen(
  @m.name("Coupon"),
  c => {
    booklet: c.refers("booklet_id", booklet.name, on_remove=@m.RemoveToo),
    code: c.mutable("code", @m.int),
    next: c.mutable("next", @m.int),
  },
  keys=c => [@m.key([c.code.col()], or_refuse=no)],
)

///|
let coupon : @m.Entity[Coupon] = coupon_pen.entity()

///|
struct Redeem {
  booklet : @m.Field[Redeem, @m.Id[Booklet], @m.Told]
  code : @m.Field[Redeem, Int64, @m.Told]
}

///|
let redeem : @m.Interaction[Redeem, Unit, @m.System] = @m.interaction(
  "Redeem",
  who=@m.system,
  outcome=@m.done(),
  i => {
    booklet: i.arg_id("booklet_id", booklet.name, @m.anyones()),
    code: i.arg("code", @m.int),
  },
)

///|
/// How the coupon with a code is found.
priv enum WayToFind {
  /// Where none has the code there is one now.
  BornIfNot
  IfThere
  /// As a set: for all that can be told before, there may be several.
  AllOfThem
}

///|
/// The coupon that has this code gets another, and there is a new one with the code that comes next. Which one
/// that is, is told only once it is done.
fn redeemed(
  new_code : Int64,
  finds : WayToFind,
  place : Int32?,
) -> @m.Step[Redeem] {
  let f = coupon.f
  let i = redeem.f
  let then = (x : @m.Host[Coupon, Redeem]) => {
    @m.always(
      coupon_pen.apply(x.set(f.code, @m.lit(new_code)), more=[
        coupon_pen.born(after => {
          [
            f.booklet.from(after[f.booklet]),
            f.code.from(after[f.next]),
            f.next.from(@m.lit(0L)),
          ]
        }),
      ]),
    )
  }
  match finds {
    BornIfNot =>
      @m.at(
        coupon,
        e => {
          coupon_pen.or_born([f.code.matches(e[i.code])], [
            f.booklet.from(e[i.booklet]),
            f.next.from(@m.lit(1L)),
          ])
        },
        (x, _) => in_its_turn(coupon_pen, place, then(x)),
      )
    IfThere =>
      @m.at(
        coupon,
        e => {
          @m.by_key(
            [f.code.matches(e[i.code])],
            missing=@m.skip(why="there is none"),
          )
        },
        (x, _) => in_its_turn(coupon_pen, place, then(x)),
      )
    AllOfThem =>
      @m.each(
        coupon,
        of=e => e[i.booklet],
        within=f.booklet,
        where_=(x, e) => x[f.code].equals(e[i.code]),
        through=if place is Some(_) {
          coupon_pen.rows_in_turn(by=[f.next.rising()])
        } else {
          @m.any_order(why="there is one")
        },
        (x, _) => in_its_turn(coupon_pen, place, then(x)),
      )
  }
}

///|
/// So many rules redeem the coupon with the code 1, which is followed by itself: whoever is second finds the one
/// that the first has made.
async fn all_redeemed(
  name : String,
  many : Int32,
  finds : WayToFind,
  said~ : Bool,
  expect : String,
) -> Unit {
  let m = @m.module_(
    "coupons",
    [booklet.part(), coupon.part(), redeem.part()],
    wires=w => {
      w.when_asked(redeem, (_, _) => {
        Array::makei(many, i => {
          redeemed(
            100L + i.to_int64(),
            finds,
            if said {
              Some(i)
            } else {
              None
            },
          )
        })
      })
    },
  )
  came(name, expect, m, [("Coupon", "\"code\", \"next\"")], async fn(t) {
    let on = t.seed(booklet, [@trial.holds(booklet.f.nr, 1L)])
    ignore(
      t.seed(coupon, [
        @trial.holds(coupon.f.booklet, on),
        @trial.holds(coupon.f.code, 1L),
        @trial.holds(coupon.f.next, 1L),
      ]),
    )
    ignore(
      t
      .app()
      .dispatch(redeem, by=t.door().system("c"), [
        redeem.f.booklet.to(on),
        redeem.f.code.to(1L),
      ]),
    )
  })
}

///|
async test "each of two may find what the other makes out of what it has made itself" {
  for how in [("or born", BornIfNot), ("if there", IfThere), ("all", AllOfThem)] {
    all_redeemed(
      "\{how.0}, nothing is said",
      2,
      how.1,
      said=false,
      "needs an order",
    )
    all_redeemed(
      "\{how.0}, one after the other",
      2,
      how.1,
      said=true,
      "0 0, 100 1, 101 0",
    )
  }
}

///|
/// Each may find what any of those before it has made, and makes one more out of it: told apart, they would be
/// twice as many with every rule.
async test "twenty in turn, each of which may find what those before it have made" {
  for how in [("if there", IfThere), ("all", AllOfThem)] {
    all_redeemed("twenty, \{how.0}", 20, how.1, said=true, "0 0, 100 1, 101 0")
  }
}
