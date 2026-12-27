///|
struct Offer {
  seller : @m.Field[Offer, @m.Id[User], @m.Stamped]
  title : @m.Field[Offer, String, @m.Mutable]
  price : @m.Field[Offer, @m.Decimal, @m.Mutable]
  hold : @m.Field[Offer, @m.Span, @m.Mutable]
}

///|
let money : @m.Type[@m.Decimal] = @m.decimal(18, 2)

///|
let offer_pen : @m.Pen[Offer] = @m.pen(@m.name("Offer"), c => {
  seller: c.caller("seller", user.name),
  title: c.mutable("title", public_(@m.text(least=1, most=200))),
  price: c.mutable("price", money),
  hold: c.mutable("hold", @m.span),
})

///|
let offer : @m.Entity[Offer] = offer_pen.entity()

///|
enum OrderState {
  Unpaid
  Paid
  Lapsed
}

///|
impl @m.Choice for OrderState with fn text(self) {
  match self {
    Unpaid => "unpaid"
    Paid => "paid"
    Lapsed => "lapsed"
  }
}

///|
impl @m.State for OrderState with fn next(self) {
  match self {
    Unpaid => [Paid, Lapsed]
    Paid | Lapsed => []
  }
}

///|
struct Order {
  offer : @m.Field[Order, @m.Id[Offer], @m.Link]
  buyer : @m.Field[Order, @m.Id[User], @m.Stamped]
  amount : @m.Field[Order, @m.Decimal, @m.Fixed]
  pay_by : @m.Field[Order, @m.Time, @m.Fixed]
  received : @m.Field[Order, @m.Decimal, @m.Derived]
  state : @m.Field[Order, OrderState, @m.Staged]
}

///|
let order_pen : @m.Pen[Order] = @m.pen(@m.name("Order"), c => {
  offer: c.refers("offer_id", offer.name),
  buyer: c.caller("buyer", user.name),
  amount: c.col("amount", money),
  pay_by: c.col("pay_by", @m.time),
  received: c.derived("received", money),
  state: c.state("state", all=[Unpaid, Paid, Lapsed], born=[Unpaid]),
})

///|
let order : @m.Entity[Order] = order_pen.entity()

///|
enum ReceiptState {
  Counted
  Late
}

///|
impl @m.Choice for ReceiptState with fn text(self) {
  match self {
    Counted => "counted"
    Late => "late"
  }
}

///|
impl @m.State for ReceiptState with fn next(_self) {
  []
}

///|
struct Receipt {
  order : @m.Field[Receipt, @m.Id[Order], @m.Link]
  amount : @m.Field[Receipt, @m.Decimal, @m.Fixed]
  state : @m.Field[Receipt, ReceiptState, @m.Staged]
}

///|
let receipt_pen : @m.Pen[Receipt] = @m.pen(@m.name("Receipt"), c => {
  order: c.refers("order_id", order.name),
  amount: c.col("amount", money),
  state: c.state("state", all=[Counted, Late], born=[Counted, Late]),
})

///|
let receipt : @m.Entity[Receipt] = receipt_pen.entity()

///|
enum RefundState {
  Asking
  Unclear
  Sent
  Refused
}

///|
impl @m.Choice for RefundState with fn text(self) {
  match self {
    Asking => "asking"
    Unclear => "unclear"
    Sent => "sent"
    Refused => "refused"
  }
}

///|
impl @m.State for RefundState with fn next(self) {
  match self {
    Asking => [Unclear, Sent, Refused]
    Unclear => [Sent, Refused]
    Sent | Refused => []
  }
}

///|
struct Refund {
  receipt : @m.Field[Refund, @m.Id[Receipt], @m.Link]
  amount : @m.Field[Refund, @m.Decimal, @m.Fixed]
  reference : @m.Field[Refund, String?, @m.Kept]
  state : @m.Field[Refund, RefundState, @m.Staged]
}

///|
let refund_pen : @m.Pen[Refund] = @m.pen(@m.name("Refund"), c => {
  receipt: c.refers("receipt_id", receipt.name),
  amount: c.col("amount", money),
  reference: c.kept(
    "reference",
    public_(@m.opt(@m.text(least=1, most=200))),
    starts=None,
  ),
  state: c.state("state", all=[Asking, Unclear, Sent, Refused], born=[Asking]),
})

///|
let refund : @m.Entity[Refund] = refund_pen.entity()

///|
let no_offer : @m.Refusal = @m.refusal("offer_not_found", status=404)

///|
let bad_amount : @m.Refusal = @m.refusal("bad_amount", status=422)

///|
let no_order : @m.Refusal = @m.refusal("order_not_found", status=404)

///|
let bad_offer : @m.Refusal = @m.refusal("bad_offer", status=422)

///|
let moved_on : @m.Refusal = @m.refusal("moved_on", status=409)

///|
struct MakeOffer {
  title : @m.Field[MakeOffer, String, @m.Told]
  price : @m.Field[MakeOffer, @m.Decimal, @m.Told]
  offers : @m.Appends[MakeOffer, Offer]
}

///|
let make_offer : @m.Interaction[MakeOffer, Unit, User] = @m.interaction(
  "MakeOffer",
  who=me,
  outcome=@m.done(),
  i => {
    title: i.arg("title", @m.text(least=1, most=200)),
    price: i.arg("price", money),
    offers: i.appends(offer),
  },
  decide=(_, args, i) => {
    [
      offer_pen.row(i.offers, [
        offer.f.title.to(args[i.title]),
        offer.f.price.to(args[i.price]),
        offer.f.hold.to(@m.hours(24)),
      ]),
    ]
  },
)

///|
/// What an edit has come to. The offer changes itself by it.
struct Edited {
  offer : @m.Field[Edited, @m.Id[Offer], @m.Link]
  title : @m.Field[Edited, String, @m.Fixed]
  price : @m.Field[Edited, @m.Decimal, @m.Fixed]
}

///|
let edited_pen : @m.Pen[Edited] = @m.pen(@m.name("Edited"), c => {
  offer: c.refers("offer_id", offer.name),
  title: c.col("title", public_(@m.text(least=1, most=200))),
  price: c.col("price", money),
})

///|
let edited : @m.Entity[Edited] = edited_pen.entity()

///|
fn[V] becomes(
  o : @m.Host[Offer, V],
  title : @m.Expr[Offer, V, String],
  price : @m.Expr[Offer, V, @m.Decimal],
) -> @m.Cases[Offer, V] {
  let over = @m.over_what_came_between(why="whoever edits has seen the version")
  offer_pen.in_turn(
    place=0,
    @m.always(
      offer_pen.apply(o.set(offer.f.title, title, over~), more=[
        o.set(offer.f.price, price, over~),
      ]),
    ),
  )
}

///|
struct EditOffer {
  offer : @m.Field[EditOffer, @m.Id[Offer], @m.Told]
  title : @m.Field[EditOffer, @m.Edit[String], @m.Told]
  price : @m.Field[EditOffer, @m.Edit[@m.Decimal], @m.Told]
  old : @m.Protects[EditOffer, Offer]
  edits : @m.Appends[EditOffer, Edited]
  bad_offer : @m.Refuses[EditOffer]
  no_offer : @m.Refuses[EditOffer]
}

///|
fn[T] merged(asked : @m.Edit[T], old : T) -> T {
  match asked {
    Keep => old
    To(x) => x
  }
}

///|
let edit_offer : @m.Interaction[EditOffer, Unit, User] = @m.interaction(
  "EditOffer",
  who=me,
  outcome=@m.done(),
  i => {
    offer: i.arg_id(
      "offer_id",
      offer.name,
      seen=true,
      @m.mine((o, me) => o[offer.f.seller].equals(me.id())),
    ),
    title: i.arg("title", @m.edit(@m.text(least=1, most=200))),
    price: i.arg("price", @m.edit(money)),
    old: i.protects(offer, o => [o.title.col(), o.price.col()]),
    edits: i.appends(edited),
    bad_offer: i.refuses(bad_offer),
    no_offer: i.refuses(no_offer),
  },
  decide=(ctx, args, i) => {
    guard ctx.one(i.old, args[i.offer]) is Some(old) else {
      raise ctx.refuse(i.no_offer)
    }
    let title = merged(args[i.title], old[offer.f.title])
    if title.trim().is_empty() {
      raise ctx.refuse(i.bad_offer)
    }
    [
      edited_pen.row(i.edits, [
        edited.f.offer.to(args[i.offer]),
        edited.f.title.to(title),
        edited.f.price.to(merged(args[i.price], old[offer.f.price])),
      ]),
    ]
  },
)

///|
struct PlaceOrder {
  offer : @m.Field[PlaceOrder, @m.Id[Offer], @m.Told]
  no : @m.Field[PlaceOrder, String, @m.Told]
  count : @m.Field[PlaceOrder, Int64, @m.Told]
}

///|
let place_order : @m.Interaction[PlaceOrder, OrderState, User] = @m.interaction(
  "PlaceOrder",
  who=me,
  outcome=order.outcome(o => o.state),
  once=@m.once_per(i => [i.no.col()]),
  i => {
    offer: i.arg_id("offer_id", offer.name, @m.anyones()),
    no: i.arg("no", @m.text(least=1, most=200)),
    count: i.arg("count", @m.int),
  },
)

///|
fn place_order_rules(
  i : PlaceOrder,
  _ : @m.Me[PlaceOrder, User],
) -> Array[@m.Step[PlaceOrder]] {
  [
    @m.at(offer, e => @m.by_id(e[i.offer], missing=@m.refuse(no_offer)), (o, e) => {
      @m.when(e[i.count].less(@m.lit(1)), @m.refuse(bad_offer)).otherwise(
        order_pen.births(_ => {
          [
            order.f.offer.from(o.id()),
            order.f.amount.from(o[offer.f.price].times(e[i.count])),
            order.f.pay_by.from(e.now().plus(o[offer.f.hold])),
            order.f.state.born(Unpaid),
          ]
        }),
      )
    }),
  ]
}

///|
struct MoneyIn {
  order : @m.Field[MoneyIn, @m.Id[Order], @m.Told]
  no : @m.Field[MoneyIn, String, @m.Told]
  amount : @m.Field[MoneyIn, @m.Decimal, @m.Told]
}

///|
let money_in : @m.Interaction[MoneyIn, ReceiptState, @m.System] = @m.interaction(
  "MoneyIn",
  who=@m.system,
  outcome=receipt.outcome(r => r.state),
  once=@m.reported(i => [i.no.col()]),
  i => {
    order: i.arg_id("order_id", order.name, @m.anyones()),
    no: i.arg("no", @m.text(least=1, most=200)),
    amount: i.arg("amount", money),
  },
  checks=i => {
    [
      @m.check(
        x => x[i.amount].more(@m.amount(@m.units(0, scale=2))),
        or_refuse=bad_amount,
      ),
    ]
  },
)

///|
fn money_in_rules(
  i : MoneyIn,
  _ : @m.Me[MoneyIn, @m.System],
) -> Array[@m.Step[MoneyIn]] {
  [
    @m.at(order, e => @m.by_id(e[i.order], missing=@m.refuse(no_order)), (o, e) => {
      let got = (as_ : ReceiptState) => {
        receipt_pen.born(_ => {
          [
            receipt.f.order.from(o.id()),
            receipt.f.amount.from(e[i.amount]),
            receipt.f.state.born(as_),
          ]
        })
      }
      @m.when(
        o[order.f.state].among([Unpaid]).negate(),
        order_pen.apply(got(Late)),
      )
      .when(
        (o[order.f.received] + e[i.amount]).less(o[order.f.amount]),
        order_pen.apply(got(Counted)),
      )
      .otherwise(
        order_pen.apply(got(Counted), more=[
          o.moves(order.f.state, from=[Unpaid], to=Paid, or_refuse=moved_on),
        ]),
      )
    }),
  ]
}

///|
struct RefundReceipt {
  reference : @m.Field[RefundReceipt, String, @m.Fixed]
}

///|
let send_refund : @m.Process[Refund, RefundReceipt] = refund_pen.process(
  "SendRefund",
  state=r => r.state,
  starts=[Asking],
  sends=r => {
    [
      r[refund.f.amount].sent("amount"),
      r[refund.f.receipt
      .then(receipt.f.order)
      .then(order.f.buyer)
      .then(user.f.name)].sent("to"),
    ]
  },
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { reference: c.col("reference", @m.text(least=1, most=200)), },
  completed=(p, r, e) => {
    @m.always(
      refund_pen.apply(
        r.moves(
          refund.f.state,
          from=[Asking, Unclear],
          to=Sent,
          or_refuse=moved_on,
        ),
        more=[r.set(refund.f.reference, @m.some(e.answer(p.reference)))],
      ),
    )
  },
  failed=(r, _) => {
    @m.always(
      refund_pen.apply(
        r.moves(
          refund.f.state,
          from=[Asking, Unclear],
          to=Refused,
          or_refuse=moved_on,
        ),
      ),
    )
  },
  unknown=Unclear,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_only_recorded(why="the clerks settle it with the bank"),
)

///|
let order_lapses : @m.Timer[Order] = @m.timer(
  "OrderLapses",
  of=order,
  at=o => o.pay_by,
  while_=o => o[order.f.state].among([Unpaid]),
)

///|
fn[V] lapse(o : @m.Host[Order, V]) -> @m.Cases[Order, V] {
  @m.always(
    order_pen.apply(
      o.moves(order.f.state, from=[Unpaid], to=Lapsed, or_refuse=moved_on),
    ),
  )
}

///|
struct Clerk {
  name : @m.Field[Clerk, @m.Personal[String], @m.Fixed]
}

///|
let clerk_pen : @m.Pen[Clerk] = @m.pen(@m.name("Clerk"), c => {
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=200)))),
})

///|
let clerk : @m.Entity[Clerk] = clerk_pen.entity()

///|
let staff : @m.Who[Clerk] = @m.callers(
  "staff",
  of=clerk,
  never_stops="whoever leaves is erased",
)

///|
struct Hire {
  name : @m.Field[Hire, @m.Personal[String], @m.Told]
  clerks : @m.Appends[Hire, Clerk]
}

///|
let hire : @m.Interaction[Hire, Unit, @m.System] = @m.interaction(
  "Hire",
  who=@m.system,
  outcome=@m.done(),
  i => {
    name: i.arg("name", @m.personal(@m.text(least=1, most=200))),
    clerks: i.appends(clerk),
  },
  decide=(_, args, i) => {
    [clerk_pen.row(i.clerks, [clerk.f.name.to(args[i.name])])]
  },
)

///|
let orders : @m.Module = @m.module_(
  "orders",
  [
    offer.part(),
    edited.part(),
    order.part(),
    receipt.part(),
    refund.part(),
    make_offer.part(),
    edit_offer.part(),
    place_order.part(),
    money_in.part(),
    send_refund.part(),
    order_lapses.part(),
    clerk.part(),
    hire.part(),
    @m.unfinished_goes_to(staff).part(),
  ],
  wires=w => {
    w.when_asked(money_in, money_in_rules)
    w.when_asked(place_order, place_order_rules)
    let refund_it : @m.Step[Receipt] = @m.at(receipt, _ => @m.own_row(), (r, _) => {
      @m.always(
        refund_pen.births(_ => {
          [
            refund.f.receipt.from(r.id()),
            refund.f.amount.from(r[receipt.f.amount]),
            refund.f.state.born(Asking),
          ]
        }),
      )
    })
    w.compute(
      order.f.received,
      @m.sum(receipt, by=receipt.f.order, value=receipt.f.amount, where_=r => {
        r[receipt.f.state].among([Counted])
      }),
    )
    w.on(edited.born(), [
      @m.at(offer, e => @m.by_id(e[edited.f.offer]), (o, e) => {
        becomes(o, e[edited.f.title], e[edited.f.price])
      }),
    ])
    w.on(receipt.f.state.enters(Late), [refund_it])
    w.on(order_lapses.due(), [
      @m.at(order, _ => @m.own_row(), (o, _) => lapse(o)),
    ])
  },
)
