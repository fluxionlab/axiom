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
let offer : @m.Entity[Offer] = @m.entity(@m.name("Offer"), c => {
  seller: c.caller("seller", user.name),
  title: c.mutable("title", public_(@m.text(least=1, most=200))),
  price: c.mutable("price", money),
  hold: c.mutable("hold", @m.span),
})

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
let order : @m.Entity[Order] = @m.entity(@m.name("Order"), c => {
  offer: c.refers("offer_id", offer.name),
  buyer: c.caller("buyer", user.name),
  amount: c.col("amount", money),
  pay_by: c.col("pay_by", @m.time),
  received: c.derived("received", money),
  state: c.state("state", all=[Unpaid, Paid, Lapsed], born=[Unpaid]),
})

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
let receipt : @m.Entity[Receipt] = @m.entity(@m.name("Receipt"), c => {
  order: c.refers("order_id", order.name),
  amount: c.col("amount", money),
  state: c.state("state", all=[Counted, Late], born=[Counted, Late]),
})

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
let refund : @m.Entity[Refund] = @m.entity(@m.name("Refund"), c => {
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
      i.offers.row([
        offer.f.title.to(args[i.title]),
        offer.f.price.to(args[i.price]),
        offer.f.hold.to(@m.hours(24)),
      ]),
    ]
  },
  does=(_, _) => [],
)

///|
struct EditOffer {
  offer : @m.Field[EditOffer, @m.Id[Offer], @m.Told]
  title : @m.Field[EditOffer, @m.Edit[String], @m.Told]
  price : @m.Field[EditOffer, @m.Edit[@m.Decimal], @m.Told]
  terms : @m.Rewrites[EditOffer, Offer]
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
    terms: i.rewrites(offer, o => [o.title.col(), o.price.col()]),
    bad_offer: i.refuses(bad_offer),
    no_offer: i.refuses(no_offer),
  },
  decide=(ctx, args, i) => {
    guard ctx.old(i.terms, args[i.offer]) is Some(old) else {
      raise ctx.refuse(i.no_offer)
    }
    let title = merged(args[i.title], old[offer.f.title])
    if title.trim().is_empty() {
      raise ctx.refuse(i.bad_offer)
    }
    [
      i.terms.version(old, [
        offer.f.title.to(title),
        offer.f.price.to(merged(args[i.price], old[offer.f.price])),
      ]),
    ]
  },
  does=(i, _) => {
    [
      @m.at(offer, e => @m.by_id(e[i.offer], missing=@m.refuse(no_offer)), (
        o,
        _,
      ) => @m.always(@m.apply(o.rewrite(i.terms)))),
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
  does=(i, _) => {
    [
      @m.at(offer, e => @m.by_id(e[i.offer], missing=@m.refuse(no_offer)), (
        o,
        e,
      ) => {
        @m.when(e[i.count].less(@m.lit(1)), @m.refuse(bad_offer)).otherwise(
          @m.apply(
            @m.born(order, _ => {
              [
                order.f.offer.from(o.id()),
                order.f.amount.from(o[offer.f.price].times(e[i.count])),
                order.f.pay_by.from(e.now().plus(o[offer.f.hold])),
                order.f.state.born(Unpaid),
              ]
            }),
          ),
        )
      }),
    ]
  },
)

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
  does=(i, _) => {
    [
      @m.at(order, e => @m.by_id(e[i.order], missing=@m.refuse(no_order)), (
        o,
        e,
      ) => {
        let got = (as_ : ReceiptState) => {
          @m.born(receipt, _ => {
            [
              receipt.f.order.from(o.id()),
              receipt.f.amount.from(e[i.amount]),
              receipt.f.state.born(as_),
            ]
          })
        }
        @m.when(o[order.f.state].among([Unpaid]).negate(), @m.apply(got(Late)))
        .when(
          (o[order.f.received] + e[i.amount]).less(o[order.f.amount]),
          @m.apply(got(Counted)),
        )
        .otherwise(
          @m.apply(got(Counted), more=[
            o.moves(order.f.state, from=[Unpaid], to=Paid, or_refuse=moved_on),
          ]),
        )
      }),
    ]
  },
)

///|
struct RefundReceipt {
  reference : @m.Field[RefundReceipt, String, @m.Fixed]
}

///|
let send_refund : @m.Process[Refund, RefundReceipt] = @m.process(
  "SendRefund",
  of=refund,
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
  completed=p => {
    [
      @m.at(refund, _ => @m.own_row(), (r, e) => {
        @m.always(
          @m.apply(
            r.moves(
              refund.f.state,
              from=[Asking, Unclear],
              to=Sent,
              or_refuse=moved_on,
            ),
            more=[r.set(refund.f.reference, @m.some(e.answer(p.reference)))],
          ),
        )
      }),
    ]
  },
  failed=[
    @m.at(refund, _ => @m.own_row(), (r, _) => {
      @m.always(
        @m.apply(
          r.moves(
            refund.f.state,
            from=[Asking, Unclear],
            to=Refused,
            or_refuse=moved_on,
          ),
        ),
      )
    }),
  ],
  unknown=Unclear,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_only_recorded(why="the clerks settle it with the bank"),
)

///|
let order_lapses : @m.Timer = @m.timer(
  "OrderLapses",
  of=order,
  at=o => o.pay_by,
  while_=o => o[order.f.state].among([Unpaid]),
  does=[
    @m.at(order, _ => @m.own_row(), (o, _) => {
      @m.always(
        @m.apply(
          o.moves(order.f.state, from=[Unpaid], to=Lapsed, or_refuse=moved_on),
        ),
      )
    }),
  ],
)

///|
struct Clerk {
  name : @m.Field[Clerk, @m.Personal[String], @m.Fixed]
}

///|
let clerk : @m.Entity[Clerk] = @m.entity(@m.name("Clerk"), c => {
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=200)))),
})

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
  decide=(_, args, i) => [i.clerks.row([clerk.f.name.to(args[i.name])])],
  does=(_, _) => [],
)

///|
struct Audit {
  who : @m.Field[Audit, String, @m.Fixed]
  what : @m.Field[Audit, String, @m.Fixed]
  before : @m.Field[Audit, String, @m.Fixed]
  after : @m.Field[Audit, String, @m.Fixed]
}

///|
let audit : @m.Entity[Audit] = @m.entity(@m.name("Audit"), c => {
  who: c.col("who", public_(@m.text(least=1, most=200))),
  what: c.col("what", public_(@m.text(least=1, most=200))),
  before: c.col("before", public_(@m.text(least=0, most=20000))),
  after: c.col("after", public_(@m.text(least=0, most=20000))),
})

///|
fn told(
  changes : Array[@m.Change],
  side : (@m.Change) -> Map[String, Json],
) -> String {
  let out : Array[String] = []
  for c in changes {
    for col, v in side(c) {
      out.push("\{c.entity} \{c.row} \{col}=\{@text.json_text(v)}")
    }
  }
  out.join("\n")
}

///|
let orders : @m.Module = @m.module_(
  "orders",
  [
    offer.part(),
    order.part(),
    receipt.part(),
    refund.part(),
    audit.part(),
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
    let refund_it : @m.Step[Receipt] = @m.at(
      receipt,
      e => @m.by_id(e.id(), missing=@m.refuse(no_order)),
      (r, _) => {
        @m.always(
          @m.apply(
            @m.born(refund, _ => {
              [
                refund.f.receipt.from(r.id()),
                refund.f.amount.from(r[receipt.f.amount]),
                refund.f.state.born(Asking),
              ]
            }),
          ),
        )
      },
    )
    w.compute(
      order.f.received,
      @m.sum(receipt, by=receipt.f.order, value=receipt.f.amount, where_=r => {
        r[receipt.f.state].among([Counted])
      }),
    )
    w.on(receipt.f.state.enters(Late), [refund_it])
    w.each_dispatch(audit, d => {
      [
        [
          audit.f.who.to(d.who),
          audit.f.what.to(d.what),
          audit.f.before.to(told(d.changes, c => c.before)),
          audit.f.after.to(told(d.changes, c => c.after)),
        ],
      ]
    })
  },
)
