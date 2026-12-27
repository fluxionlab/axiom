// Ported from the examples both sides of the write model were settled with.

///|
pub(all) enum Standing {
  Active
  Suspended
}

///|
pub impl @m.Choice for Standing with fn text(self) {
  match self {
    Active => "active"
    Suspended => "suspended"
  }
}

///|
pub impl @m.State for Standing with fn next(self) {
  match self {
    Active => [Suspended]
    Suspended => [Active]
  }
}

///|
pub struct User {
  name : @m.Field[User, String, @m.Mutable]
  phone : @m.Field[User, @m.Personal[String], @m.Mutable]
  standing : @m.Field[User, Standing, @m.Staged]
}

///|
pub let user_name : @m.Name[User] = @m.name("User")

///|
let user_pen : @m.Pen[User] = @m.pen(user_name, c => {
  name: c.mutable(
    "name",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the name they chose to show, kept to sign what they wrote",
    ),
  ),
  phone: c.held_by_itself(
    c.mutable("phone", @m.on_record(@m.text(least=0, most=200))),
  ),
  standing: c.state("standing", all=[Standing::Active, Suspended], born=[Active]),
})

///|
pub let user : @m.Entity[User] = user_pen.entity()

///|
pub struct Staff {
  name : @m.Field[Staff, String, @m.Fixed]
  on_duty : @m.Field[Staff, Bool, @m.Mutable]
}

///|
let staff_row_pen : @m.Pen[Staff] = @m.pen(@m.name("Staff"), c => {
  name: c.col(
    "name",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the name they chose to show, kept to sign what they wrote",
    ),
  ),
  on_duty: c.mutable("on_duty", @m.bool),
})

///|
let staff_row : @m.Entity[Staff] = staff_row_pen.entity()

///|
pub(all) enum SlotState {
  Draft
  Open
  Closed
}

///|
pub impl @m.Choice for SlotState with fn text(self) {
  match self {
    Draft => "draft"
    Open => "open"
    Closed => "closed"
  }
}

///|
pub impl @m.State for SlotState with fn next(self) {
  match self {
    Draft => [Open]
    Open => [Closed]
    Closed => []
  }
}

///|
pub struct Slot {
  owner : @m.Field[Slot, @m.Id[User], @m.Stamped]
  title : @m.Field[Slot, String, @m.Mutable]
  topic : @m.Field[Slot, @m.Vector, @m.Mutable]
  price : @m.Field[Slot, Int64, @m.Fixed]
  starts : @m.Field[Slot, Int64, @m.Fixed]
  state : @m.Field[Slot, SlotState, @m.Staged]
}

///|
let slot_pen : @m.Pen[Slot] = @m.pen(@m.name("Slot"), c => {
  owner: c.caller("owner", user_name),
  title: c.mutable(
    "title",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="a title for everybody to see",
    ),
  ),
  topic: c.mutable("topic", @m.vector(3)),
  price: c.col("price", @m.int),
  starts: c.col("starts", @m.int),
  state: c.state("state", all=[SlotState::Draft, Open, Closed], born=[Draft]),
})

///|
pub let slot : @m.Entity[Slot] = slot_pen.entity()

///|
pub(all) enum BookingState {
  Paying
  Held
  Cancelled
}

///|
pub impl @m.Choice for BookingState with fn text(self) {
  match self {
    Paying => "paying"
    Held => "held"
    Cancelled => "cancelled"
  }
}

///|
pub impl @m.State for BookingState with fn next(self) {
  match self {
    Paying => [Held, Cancelled]
    Held => [Cancelled]
    Cancelled => []
  }
}

///|
pub struct Booking {
  slot : @m.Field[Booking, @m.Id[Slot], @m.Link]
  guest : @m.Field[Booking, @m.Id[User], @m.Stamped]
  price : @m.Field[Booking, Int64, @m.Fixed]
  payout : @m.Field[Booking, Int64, @m.Fixed]
  note : @m.Field[Booking, String?, @m.Fixed]
  at : @m.Field[Booking, Int64, @m.Fixed]
  door_code : @m.Field[Booking, @m.Personal[@m.Secret[String]], @m.Kept]
  helper : @m.Field[Booking, @m.Points[Staff]?, @m.Mutable]
  state : @m.Field[Booking, BookingState, @m.Staged]
}

///|
let booking_pen : @m.Pen[Booking] = @m.pen(@m.name("Booking"), c => {
  let guest = c.caller("guest", user_name)
  {
    slot: c.refers("slot_id", slot.name),
    guest,
    price: c.col("price", @m.int),
    payout: c.col("payout", @m.int),
    note: c.col(
      "note",
      @m.not_personal(
        @m.opt(@m.text(least=0, most=200)),
        why="only the occasion; the form says to write nothing about people",
      ),
    ),
    at: c.col("at", @m.int),
    door_code: c.held_by(
      c.kept(
        "door_code",
        @m.personal(@m.secret(@m.text(least=0, most=200))),
        starts=@m.Personal::of(@m.Secret::of("")),
      ),
      guest,
    ),
    helper: c.mutable(
      "helper",
      @m.opt(
        @m.points_to(
          staff_row.name,
          why="who is on duty changes, and no trace of it is kept",
        ),
      ),
    ),
    state: c.state("state", all=[BookingState::Paying, Held, Cancelled], born=[
      Paying,
    ]),
  }
})

///|
pub let booking : @m.Entity[Booking] = booking_pen.entity()

///|
pub(all) enum Life {
  On
  Off
}

///|
pub impl @m.Choice for Life with fn text(self) {
  match self {
    On => "on"
    Off => "off"
  }
}

///|
pub impl @m.State for Life with fn next(self) {
  match self {
    On => [Off]
    Off => []
  }
}

///|
pub struct Team {
  name : @m.Field[Team, String, @m.Fixed]
  life : @m.Field[Team, Life, @m.Staged]
}

///|
let team_pen : @m.Pen[Team] = @m.pen(@m.name("Team"), c => {
  name: c.col(
    "name",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the name they chose to show, kept to sign what they wrote",
    ),
  ),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
pub let team : @m.Entity[Team] = team_pen.entity()

///|
pub struct Membership {
  team : @m.Field[Membership, @m.Id[Team], @m.Link]
  user : @m.Field[Membership, @m.Id[User], @m.Link]
  lead : @m.Field[Membership, Bool, @m.Mutable]
  life : @m.Field[Membership, Life, @m.Staged]
}

///|
let membership_pen : @m.Pen[Membership] = @m.pen(@m.name("Membership"), c => {
  team: c.refers("team_id", team.name),
  user: c.refers("user_id", user.name),
  lead: c.mutable("lead", @m.bool),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
pub let membership : @m.Entity[Membership] = membership_pen.entity()

///|
pub struct Tag {
  label : @m.Field[Tag, String, @m.Fixed]
  internal_ : @m.Field[Tag, Bool, @m.Fixed]
}

///|
let tag_pen : @m.Pen[Tag] = @m.pen(@m.name("Tag"), c => {
  label: c.col(
    "label",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="a label for everybody to see",
    ),
  ),
  internal_: c.col("internal", @m.bool),
})

///|
pub let tag : @m.Entity[Tag] = tag_pen.entity()

///|
pub struct Offer {
  team : @m.Field[Offer, @m.Id[Team]?, @m.Link]
  author : @m.Field[Offer, @m.Id[User], @m.Stamped]
  title : @m.Field[Offer, String, @m.Mutable]
  about : @m.Field[Offer, String, @m.Mutable]
  topic : @m.Field[Offer, @m.Vector, @m.Mutable]
  price : @m.Field[Offer, Int64, @m.Mutable]
  finished : @m.Field[Offer, Int64, @m.Kept]
  photo : @m.Field[Offer, @m.Blob, @m.Mutable]
  extra : @m.Field[Offer, Json, @m.Mutable]
  at : @m.Field[Offer, Int64, @m.Fixed]
  life : @m.Field[Offer, Life, @m.Staged]
}

///|
let offer_name : @m.Name[Offer] = @m.name("Offer")

///|
let offer_pen : @m.Pen[Offer] = @m.pen(offer_name, c => {
  team: c.refers_opt("team_id", team.name),
  author: c.caller("author", user.name),
  title: c.mutable(
    "title",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="a title for everybody to see",
    ),
  ),
  about: c.mutable(
    "about",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="a description for everybody to see",
    ),
  ),
  topic: c.mutable("topic", @m.vector(3)),
  price: c.mutable("price", @m.int),
  finished: c.kept("finished", @m.int, starts=0L),
  photo: c.mutable(
    "photo",
    @m.not_personal(@m.blob, why="a picture of what is offered"),
  ),
  extra: c.mutable(
    "extra",
    @m.not_personal(@m.json, why="further details of what is offered"),
  ),
  at: c.col("at", @m.int),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
pub let offer : @m.Entity[Offer] = offer_pen.entity()

///|
pub struct OfferTag {
  offer : @m.Field[OfferTag, @m.Id[Offer], @m.Link]
  tag : @m.Field[OfferTag, @m.Id[Tag], @m.Link]
}

///|
let offer_tag_pen : @m.Pen[OfferTag] = @m.pen(@m.name("OfferTag"), c => {
  offer: c.refers("offer_id", offer_name),
  tag: c.refers("tag_id", tag.name),
})

///|
pub let offer_tag : @m.Entity[OfferTag] = offer_tag_pen.entity()

///|
pub struct Deal {
  offer : @m.Field[Deal, @m.Id[Offer], @m.Link]
  buyer : @m.Field[Deal, @m.Id[User], @m.Stamped]
  amount : @m.Field[Deal, Int64, @m.Fixed]
  due : @m.Field[Deal, Int64, @m.Fixed]
  at : @m.Field[Deal, Int64, @m.Fixed]
}

///|
let deal_pen : @m.Pen[Deal] = @m.pen(@m.name("Deal"), c => {
  offer: c.refers("offer_id", offer_name),
  buyer: c.caller("buyer", user.name),
  amount: c.col("amount", @m.int),
  due: c.col("due", @m.int),
  at: c.col("at", @m.int),
})

///|
pub let deal : @m.Entity[Deal] = deal_pen.entity()

///|
pub struct Finish {
  deal : @m.Field[Finish, @m.Id[Deal], @m.Link]
  by : @m.Field[Finish, @m.Id[User]?, @m.Stamped]
}

///|
let finish_pen : @m.Pen[Finish] = @m.pen(@m.name("Finish"), c => {
  deal: c.refers("deal_id", deal.name),
  by: c.may_caller("by", user.name),
})

///|
pub let finish : @m.Entity[Finish] = finish_pen.entity()

///|
pub struct Block {
  by : @m.Field[Block, @m.Id[User], @m.Stamped]
  of : @m.Field[Block, @m.Id[User], @m.Link]
}

///|
let block_pen : @m.Pen[Block] = @m.pen(@m.name("Block"), c => {
  by: c.caller("by", user.name),
  of: c.refers("of_id", user.name),
})

///|
pub let block : @m.Entity[Block] = block_pen.entity()

///|
pub struct Message {
  deal : @m.Field[Message, @m.Id[Deal], @m.Link]
  from : @m.Field[Message, @m.Id[User], @m.Stamped]
  text : @m.Field[Message, String, @m.Fixed]
  at : @m.Field[Message, Int64, @m.Fixed]
  life : @m.Field[Message, Life, @m.Staged]
}

///|
let message_pen : @m.Pen[Message] = @m.pen(@m.name("Message"), c => {
  deal: c.refers("deal_id", deal.name),
  from: c.caller("from", user.name),
  text: c.col(
    "text",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the words stay when their author leaves",
    ),
  ),
  at: c.col("at", @m.int),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
pub let message : @m.Entity[Message] = message_pen.entity()

///|
pub struct Appeal {
  by : @m.Field[Appeal, @m.Id[User], @m.Stamped]
  text : @m.Field[Appeal, String, @m.Fixed]
}

///|
let appeal_pen : @m.Pen[Appeal] = @m.pen(@m.name("Appeal"), c => {
  by: c.caller("by", user_name),
  text: c.col(
    "text",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the words stay when their author leaves",
    ),
  ),
})

///|
pub let appeal : @m.Entity[Appeal] = appeal_pen.entity()

///|
/// What the examples are declared next to.
pub let bookings : @m.Module = @m.module_("bookings", [
  user.part(),
  staff_row.part(),
  slot.part(),
  booking.part(),
  team.part(),
  membership.part(),
  tag.part(),
  offer.part(),
  offer_tag.part(),
  deal.part(),
  finish.part(),
  block.part(),
  message.part(),
  appeal.part(),
])
