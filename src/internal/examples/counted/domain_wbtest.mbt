// The application whose statements are counted. Every rule is told by the entity whose rows it writes, and
// bound to what causes it where the module is put together.

///|
fn plain(least : Int32, most : Int32) -> @m.Type[String] {
  @m.not_personal(@m.text(least~, most~), why="nothing about people")
}

///|
/// What two or three words are enough for: a state, and those that can come after it.
enum Phase {
  /// It can still come to something.
  Open
  /// It has come to what it was for.
  Done
  /// Something else has ended it.
  Ended
}

///|
impl @m.Choice for Phase with fn text(self) {
  match self {
    Open => "open"
    Done => "done"
    Ended => "ended"
  }
}

///|
impl @m.State for Phase with fn next(self) {
  match self {
    Open => [Done, Ended]
    Done | Ended => []
  }
}

///|
let not_found : @m.Refusal = @m.refusal("not_found", status=404)

///|
let over : @m.Refusal = @m.refusal("over", status=409)

///|
let full : @m.Refusal = @m.refusal("full", status=409)

///|
let shut_out : @m.Refusal = @m.refusal("shut_out", status=403)

///|
/// Its row goes from open to this.
fn[E, V] goes(
  pen : @m.Pen[E],
  row : @m.Host[E, V],
  state : @m.Field[E, Phase, @m.Staged],
  to : Phase,
) -> @m.Cases[E, V] {
  @m.always(pen.apply(row.moves(state, from=[Open], to~, or_refuse=over)))
}

///|
struct User {
  name : @m.Field[User, @m.Personal[String], @m.Fixed]
  /// Ended: he was shut out. Done: he has left, and what is his is erased.
  state : @m.Field[User, Phase, @m.Staged]
}

///|
let user_pen : @m.Pen[User] = @m.pen(@m.name("User"), c => {
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=200)))),
  state: c.erases(c.state("state", all=[Open, Done, Ended], born=[Open]), on=[
    Done,
  ]),
})

///|
let user : @m.Entity[User] = user_pen.entity()

///|
let me : @m.Who[User] = @m.callers("member", of=user, live=u => {
  [(u[user.f.state].among([Open]), shut_out)]
})

///|
struct Slot {
  capacity : @m.Field[Slot, Int64, @m.Fixed]
  taken : @m.Field[Slot, Int64, @m.Derived]
  state : @m.Field[Slot, Phase, @m.Staged]
}

///|
let slot_pen : @m.Pen[Slot] = @m.pen(@m.name("Slot"), c => {
  capacity: c.col("capacity", @m.int),
  taken: c.derived("taken", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let slot : @m.Entity[Slot] = slot_pen.entity()

///|
struct Booking {
  slot : @m.Field[Booking, @m.Id[Slot], @m.Link]
  guest : @m.Field[Booking, @m.Id[User], @m.Link]
  note : @m.Field[Booking, @m.Personal[String], @m.Fixed]
  state : @m.Field[Booking, Phase, @m.Staged]
}

///|
let booking_pen : @m.Pen[Booking] = @m.pen(
  @m.name("Booking"),
  c => {
    let guest = c.refers("guest_id", user.name)
    {
      slot: c.refers("slot_id", slot.name),
      guest,
      note: c.held_by(
        c.col("note", @m.personal(@m.text(least=1, most=200))),
        guest,
      ),
      state: c.state("state", all=[Open, Done, Ended], born=[Open]),
    }
  },
  gates=b => {
    [
      @m.gate(
        b.state,
        Open,
        h => {
          h[b.slot.then(slot.f.state)].among([Open]) &
          h[b.slot.then(slot.f.taken)].at_most(
            h[b.slot.then(slot.f.capacity)],
          )
        },
        or_refuse=over,
      ),
      @m.gate(
        b.state,
        Open,
        h => h[b.guest.then(user.f.state)].among([Open]),
        or_refuse=shut_out,
      ),
    ]
  },
)

///|
let booking : @m.Entity[Booking] = booking_pen.entity()

///|
struct Thread {
  title : @m.Field[Thread, String, @m.Fixed]
  last : @m.Field[Thread, String?, @m.Derived]
}

///|
let thread_pen : @m.Pen[Thread] = @m.pen(@m.name("Thread"), c => {
  title: c.col("title", plain(1, 200)),
  last: c.derived("last", @m.opt(plain(1, 2000))),
})

///|
let thread : @m.Entity[Thread] = thread_pen.entity()

///|
struct Message {
  thread : @m.Field[Message, @m.Id[Thread], @m.Link]
  body : @m.Field[Message, String, @m.Fixed]
  at : @m.Field[Message, @m.Time, @m.Fixed]
}

///|
let message_pen : @m.Pen[Message] = @m.pen(@m.name("Message"), c => {
  thread: c.refers("thread_id", thread.name),
  body: c.col("body", plain(1, 2000)),
  at: c.col("at", @m.time),
})

///|
let message : @m.Entity[Message] = message_pen.entity()

///|
struct Desk {
  title : @m.Field[Desk, String, @m.Mutable]
}

///|
let desk_pen : @m.Pen[Desk] = @m.pen(@m.name("Desk"), c => {
  title: c.mutable("title", plain(1, 200)),
})

///|
let desk : @m.Entity[Desk] = desk_pen.entity()

///|
/// Numbered within its desk, without gaps.
struct Ticket {
  desk : @m.Field[Ticket, @m.Id[Desk], @m.Link]
  no : @m.Field[Ticket, Int64, @m.Stamped]
  about : @m.Field[Ticket, String, @m.Fixed]
  at_desk : @m.Field[Ticket, String, @m.Derived]
}

///|
let ticket_pen : @m.Pen[Ticket] = @m.pen(@m.name("Ticket"), c => {
  let desk = c.refers("desk_id", desk.name)
  {
    desk,
    no: c.sequence("no", within=[desk.col()]),
    about: c.col("about", plain(1, 200)),
    at_desk: c.derived("at_desk", plain(1, 200)),
  }
})

///|
let ticket : @m.Entity[Ticket] = ticket_pen.entity()

///|
struct Contest {
  places : @m.Field[Contest, Int64, @m.Fixed]
  chosen : @m.Field[Contest, Int64, @m.Derived]
  state : @m.Field[Contest, Phase, @m.Staged]
}

///|
let contest_pen : @m.Pen[Contest] = @m.pen(@m.name("Contest"), c => {
  places: c.col("places", @m.int),
  chosen: c.derived("chosen", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let contest : @m.Entity[Contest] = contest_pen.entity()

///|
struct Entry {
  contest : @m.Field[Entry, @m.Id[Contest], @m.Link]
  state : @m.Field[Entry, Phase, @m.Staged]
}

///|
let entry_pen : @m.Pen[Entry] = @m.pen(
  @m.name("Entry"),
  c => {
    contest: c.refers("contest_id", contest.name),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  gates=x => {
    [
      @m.gate(
        x.state,
        Open,
        h => h[x.contest.then(contest.f.state)].among([Open]),
        or_refuse=over,
      ),
    ]
  },
)

///|
let entry : @m.Entity[Entry] = entry_pen.entity()

///|
/// What is to be done for an entry once it is paid.
struct Task {
  entry : @m.Field[Task, @m.Id[Entry], @m.Link]
  state : @m.Field[Task, Phase, @m.Staged]
}

///|
let task_pen : @m.Pen[Task] = @m.pen(@m.name("Task"), c => {
  entry: c.refers("entry_id", entry.name),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let task : @m.Entity[Task] = task_pen.entity()

///|
struct Fee {
  task : @m.Field[Fee, @m.Id[Task], @m.Link]
  state : @m.Field[Fee, Phase, @m.Staged]
}

///|
let fee_pen : @m.Pen[Fee] = @m.pen(@m.name("Fee"), c => {
  task: c.refers("task_id", task.name),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let fee : @m.Entity[Fee] = fee_pen.entity()

///|
struct Listing {
  owner : @m.Field[Listing, @m.Id[User], @m.Link]
  bids : @m.Field[Listing, Int64, @m.Derived]
  state : @m.Field[Listing, Phase, @m.Staged]
}

///|
let listing_pen : @m.Pen[Listing] = @m.pen(
  @m.name("Listing"),
  c => {
    owner: c.refers("owner_id", user.name),
    bids: c.derived("bids", @m.int),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  gates=l => {
    [
      @m.gate(
        l.state,
        Open,
        h => h[l.owner.then(user.f.state)].among([Open]),
        or_refuse=shut_out,
      ),
    ]
  },
)

///|
let listing : @m.Entity[Listing] = listing_pen.entity()

///|
struct Bid {
  listing : @m.Field[Bid, @m.Id[Listing], @m.Link]
  bidder : @m.Field[Bid, @m.Id[User], @m.Link]
  state : @m.Field[Bid, Phase, @m.Staged]
}

///|
let bid_pen : @m.Pen[Bid] = @m.pen(
  @m.name("Bid"),
  c => {
    listing: c.refers("listing_id", listing.name),
    bidder: c.refers("bidder_id", user.name),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  gates=b => {
    [
      @m.gate(
        b.state,
        Open,
        h => h[b.listing.then(listing.f.state)].among([Open]),
        or_refuse=over,
      ),
    ]
  },
)

///|
let bid : @m.Entity[Bid] = bid_pen.entity()

///|
struct Print {
  title : @m.Field[Print, String, @m.Fixed]
  link : @m.Field[Print, String?, @m.Kept]
  state : @m.Field[Print, PrintState, @m.Staged]
}

///|
enum PrintState {
  Asked
  Unclear
  Printed
  Failed
}

///|
impl @m.Choice for PrintState with fn text(self) {
  match self {
    Asked => "asked"
    Unclear => "unclear"
    Printed => "printed"
    Failed => "failed"
  }
}

///|
impl @m.State for PrintState with fn next(self) {
  match self {
    Asked => [Unclear, Printed, Failed]
    Unclear => [Printed, Failed]
    Printed | Failed => []
  }
}

///|
let print_pen : @m.Pen[Print] = @m.pen(@m.name("Print"), c => {
  title: c.col("title", plain(1, 200)),
  link: c.kept("link", @m.opt(plain(1, 200)), starts=None),
  state: c.state("state", all=[Asked, Unclear, Printed, Failed], born=[Asked]),
})

///|
let print : @m.Entity[Print] = print_pen.entity()

///|
struct Receipt {
  link : @m.Field[Receipt, String, @m.Fixed]
}

///|
let printer : @m.Process[Print, Receipt] = print_pen.process(
  "Printer",
  state=p => p.state,
  starts=[Asked],
  sends=p => [p[print.f.title].sent("title")],
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { link: c.col("link", @m.text(least=1, most=200)), },
  completed=r => {
    [
      @m.at(print, _ => @m.own_row(), (p, e) => {
        @m.always(
          print_pen.apply(
            p.moves(
              print.f.state,
              from=[Asked, Unclear],
              to=Printed,
              or_refuse=over,
            ),
            more=[p.set(print.f.link, @m.some(e.answer(r.link)))],
          ),
        )
      }),
    ]
  },
  failed=[
    @m.at(print, _ => @m.own_row(), (p, _) => {
      @m.always(
        print_pen.apply(
          p.moves(
            print.f.state,
            from=[Asked, Unclear],
            to=Failed,
            or_refuse=over,
          ),
        ),
      )
    }),
  ],
  unknown=Unclear,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_only_recorded(why="somebody looks after the printer"),
)
