// What is asked of it.

///|
struct Book {
  slot : @m.Field[Book, @m.Id[Slot], @m.Told]
  note : @m.Field[Book, @m.Personal[String], @m.Told]
}

///|
let book : @m.Interaction[Book, Unit, User] = @m.interaction(
  "Book",
  who=me,
  outcome=@m.done(),
  i => {
    slot: i.arg_id("slot_id", slot.name, @m.anyones()),
    note: i.arg("note", @m.personal(@m.text(least=1, most=200))),
  },
)

///|
struct OfSlot {
  slot : @m.Field[OfSlot, @m.Id[Slot], @m.Told]
}

///|
let close_slot : @m.Interaction[OfSlot, Unit, User] = @m.interaction(
  "CloseSlot",
  who=me,
  outcome=@m.done(),
  i => { slot: i.arg_id("slot_id", slot.name, @m.anyones()), },
)

///|
struct Post {
  thread : @m.Field[Post, @m.Id[Thread], @m.Told]
  body : @m.Field[Post, String, @m.Told]
}

///|
let post : @m.Interaction[Post, Unit, User] = @m.interaction(
  "Post",
  who=me,
  outcome=@m.done(),
  i => {
    thread: i.arg_id("thread_id", thread.name, @m.anyones()),
    body: i.arg("body", plain(1, 2000)),
  },
)

///|
struct OpenTickets {
  desk : @m.Field[OpenTickets, @m.Id[Desk], @m.Told]
  many : @m.Field[OpenTickets, Int64, @m.Told]
  key : @m.Field[OpenTickets, String, @m.Told]
  tickets : @m.Appends[OpenTickets, Ticket]
}

///|
/// `once`: whoever asks with the same key again is told what came of it the first time.
fn opens_tickets(
  name : String,
  once? : @m.OnceFor[OpenTickets],
) -> @m.Interaction[OpenTickets, Unit, User] {
  @m.interaction(
    name,
    who=me,
    outcome=@m.done(),
    i => {
      desk: i.arg_id("desk_id", desk.name, @m.anyones()),
      many: i.arg("many", @m.int),
      key: i.arg("key", plain(1, 200)),
      tickets: i.appends(ticket),
    },
    once?,
    decide=(_, args, i) => {
      Array::makei(args[i.many].to_int(), n => {
        ticket_pen.row(i.tickets, [
          ticket.f.desk.to(args[i.desk]),
          ticket.f.about.to("the \{n + 1}. of them"),
        ])
      })
    },
  )
}

///|
let open_tickets : @m.Interaction[OpenTickets, Unit, User] = opens_tickets(
  "OpenTickets",
)

///|
let open_tickets_once : @m.Interaction[OpenTickets, Unit, User] = opens_tickets(
  "OpenTicketsOnce",
  once=@m.once_per(i => [i.key.col()]),
)

///|
struct PaidIn {
  fee : @m.Field[PaidIn, @m.Id[Fee], @m.Told]
}

///|
let paid_in : @m.Interaction[PaidIn, Unit, @m.System] = @m.interaction(
  "PaidIn",
  who=@m.system,
  outcome=@m.done(),
  i => { fee: i.arg_id("fee_id", fee.name, @m.anyones()), },
)

///|
struct Leave {
  why : @m.Field[Leave, String, @m.Told]
}

///|
let leave : @m.Interaction[Leave, Unit, User] = @m.interaction(
  "Leave",
  who=me,
  outcome=@m.done(),
  i => { why: i.arg("why", plain(0, 200), only_noted=true), },
)

///|
struct ShutOut {
  user : @m.Field[ShutOut, @m.Id[User], @m.Told]
}

///|
let shuts_out : @m.Interaction[ShutOut, Unit, @m.System] = @m.interaction(
  "ShutOut",
  who=@m.system,
  outcome=@m.done(),
  i => { user: i.arg_id("user_id", user.name, @m.anyones()), },
)

///|
struct AskPrints {
  many : @m.Field[AskPrints, Int64, @m.Told]
  prints : @m.Appends[AskPrints, Print]
}

///|
let ask_prints : @m.Interaction[AskPrints, Unit, User] = @m.interaction(
  "AskPrints",
  who=me,
  outcome=@m.done(),
  i => { many: i.arg("many", @m.int), prints: i.appends(print), },
  decide=(_, args, i) => {
    Array::makei(args[i.many].to_int(), n => {
      print_pen.row(i.prints, [
        print.f.title.to("page \{n + 1}"),
        print.f.state.born(Asked),
      ])
    })
  },
)

///|
struct TicketsOf {
  desk : @m.Field[TicketsOf, @m.Id[Desk], @m.Given]
  id : @m.Field[TicketsOf, @m.Id[Ticket], @m.Shown]
  no : @m.Field[TicketsOf, Int64, @m.Shown]
  about : @m.Field[TicketsOf, String, @m.Shown]
  at_desk : @m.Field[TicketsOf, String, @m.Shown]
}

///|
/// The newest first.
let tickets_of : @m.Query[TicketsOf] = @m.query(
  "tickets_of",
  of=ticket,
  under=[
    @m.grant(
      "ticket_for_members",
      of=ticket,
      to=me,
      allows=(_, _) => @m.lit(true),
      shows=t => [t.no.see(), t.about.see(), t.at_desk.see(), t.desk.see()],
    ),
  ],
  at_most=200,
  q => {
    desk: q.arg_id("desk", desk.name),
    id: q.id(),
    no: q.shows("no", ticket.f.no),
    about: q.shows("about", ticket.f.about),
    at_desk: q.shows("at_desk", ticket.f.at_desk),
  },
  where_=(t, q, f) => t[ticket.f.desk].equals(q[f.desk]),
  order=(t, _, _) => @m.sorted([t[ticket.f.no].desc()]),
)

///|
/// What there is to begin with: so many of one kind.
struct Start {
  many : @m.Field[Start, Int64, @m.Told]
  whose : @m.Field[Start, @m.Id[User]?, @m.Told]
  users : @m.Appends[Start, User]
  slots : @m.Appends[Start, Slot]
  bookings : @m.Appends[Start, Booking]
  threads : @m.Appends[Start, Thread]
  desks : @m.Appends[Start, Desk]
  contests : @m.Appends[Start, Contest]
  entries : @m.Appends[Start, Entry]
  tasks : @m.Appends[Start, Task]
  fees : @m.Appends[Start, Fee]
  listings : @m.Appends[Start, Listing]
  bids : @m.Appends[Start, Bid]
}

///|
priv enum Starts {
  Users
  /// One slot, and all the bookings in it.
  OneSlot
  /// As many slots, a booking in each.
  Slots
  Thread_
  Desk_
  /// One place, and as many entries besides the one that will be paid for; each has a task, and that a fee.
  /// The one that will be paid for is the first.
  Contest_
  /// As many listings of this one, with a bid on each.
  Listings
}

///|
fn starts(
  name : String,
  what : Starts,
) -> @m.Interaction[Start, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      many: i.arg("many", @m.int),
      whose: i.arg_id_opt("whose", user.name, @m.anyones()),
      users: i.appends(user),
      slots: i.appends(slot),
      bookings: i.appends(booking),
      threads: i.appends(thread),
      desks: i.appends(desk),
      contests: i.appends(contest),
      entries: i.appends(entry),
      tasks: i.appends(task),
      fees: i.appends(fee),
      listings: i.appends(listing),
      bids: i.appends(bid),
    },
    decide=(ctx, args, i) => {
      let many = args[i.many].to_int()
      let whose = () => args[i.whose].unwrap()
      let out : Array[@m.NewRow[Start]] = []
      let a_slot = () => {
        let one = slot_pen.numbered(ctx, i.slots, [
          slot.f.capacity.to(1_000_000L),
          slot.f.state.born(Open),
        ])
        out.push(one.row())
        one.id()
      }
      let a_booking = (at : @m.Id[Slot]) => {
        out.push(
          booking_pen.row(i.bookings, [
            booking.f.slot.to(at),
            booking.f.guest.to(whose()),
            booking.f.note.to(@m.Personal::of("at the window")),
            booking.f.state.born(Open),
          ]),
        )
      }
      match what {
        Users =>
          for _ in 0..<many {
            out.push(
              user_pen.row(i.users, [
                user.f.name.to(@m.Personal::of("Ann")),
                user.f.state.born(Open),
              ]),
            )
          }
        OneSlot => {
          let at = a_slot()
          for _ in 0..<many {
            a_booking(at)
          }
        }
        Slots =>
          for _ in 0..<many {
            a_booking(a_slot())
          }
        Thread_ => out.push(thread_pen.row(i.threads, [thread.f.title.to("a")]))
        Desk_ => out.push(desk_pen.row(i.desks, [desk.f.title.to("the desk")]))
        Contest_ => {
          let one = contest_pen.numbered(ctx, i.contests, [
            contest.f.places.to(1L),
            contest.f.state.born(Open),
          ])
          out.push(one.row())
          for _ in 0..<=many {
            let x = entry_pen.numbered(ctx, i.entries, [
              entry.f.contest.to(one.id()),
              entry.f.state.born(Open),
            ])
            let t = task_pen.numbered(ctx, i.tasks, [
              task.f.entry.to(x.id()),
              task.f.state.born(Open),
            ])
            out.push(x.row())
            out.push(t.row())
            out.push(
              fee_pen.row(i.fees, [
                fee.f.task.to(t.id()),
                fee.f.state.born(Open),
              ]),
            )
          }
        }
        Listings =>
          for _ in 0..<many {
            let l = listing_pen.numbered(ctx, i.listings, [
              listing.f.owner.to(whose()),
              listing.f.state.born(Open),
            ])
            out.push(l.row())
            out.push(
              bid_pen.row(i.bids, [
                bid.f.listing.to(l.id()),
                bid.f.bidder.to(whose()),
                bid.f.state.born(Open),
              ]),
            )
          }
      }
      out
    },
  )
}

///|
let start_users : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartUsers",
  Users,
)

///|
let start_one_slot : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartOneSlot",
  OneSlot,
)

///|
let start_slots : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartSlots",
  Slots,
)

///|
let start_thread : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartThread",
  Thread_,
)

///|
let start_desk : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartDesk",
  Desk_,
)

///|
let start_contest : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartContest",
  Contest_,
)

///|
let start_listings : @m.Interaction[Start, Unit, @m.System] = starts(
  "StartListings",
  Listings,
)

///|
/// Which rule of which entity follows from what.
let counted : @m.Module = @m.module_(
  "counted",
  [
    user.part(),
    slot.part(),
    booking.part(),
    thread.part(),
    message.part(),
    desk.part(),
    ticket.part(),
    contest.part(),
    entry.part(),
    task.part(),
    fee.part(),
    listing.part(),
    bid.part(),
    print.part(),
    printer.part(),
    book.part(),
    close_slot.part(),
    post.part(),
    open_tickets.part(),
    open_tickets_once.part(),
    paid_in.part(),
    leave.part(),
    shuts_out.part(),
    ask_prints.part(),
    start_users.part(),
    start_one_slot.part(),
    start_slots.part(),
    start_thread.part(),
    start_desk.part(),
    start_contest.part(),
    start_listings.part(),
    tickets_of.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.compute(
      slot.f.taken,
      @m.count(booking, by=booking.f.slot, where_=b => {
        b[booking.f.state].among([Open])
      }),
    )
    w.compute(
      thread.f.last,
      @m.latest(message, by=message.f.thread, value=x => x[message.f.body], order=x => {
        x[message.f.at]
      }),
    )
    w.compute(ticket.f.at_desk, @m.lookup(ticket.f.desk.then(desk.f.title)))
    w.compute(
      contest.f.chosen,
      @m.count(entry, by=entry.f.contest, where_=x => {
        x[entry.f.state].among([Done])
      }),
    )
    w.compute(
      listing.f.bids,
      @m.count(bid, by=bid.f.listing, where_=b => b[bid.f.state].among([Open])),
    )
    w.when_asked(book, (i, me) => {
      [
        @m.at(slot, e => @m.by_id(e[i.slot], missing=@m.refuse(not_found)), (
          s,
          e,
        ) => {
          let { taken, capacity, state, } = slot.f
          @m.when(s[state].among([Ended]), @m.refuse(over))
          .when(s[taken].at_least(s[capacity]), @m.refuse(full))
          .otherwise(
            booking_pen.births(_ => {
              [
                booking.f.slot.from(s.id()),
                booking.f.guest.from(me.id()),
                booking.f.note.from(e[i.note]),
                booking.f.state.born(Open),
              ]
            }),
          )
        }),
      ]
    })
    w.when_asked(close_slot, (i, _) => {
      [
        @m.at(slot, e => @m.by_id(e[i.slot], missing=@m.refuse(not_found)), (
          s,
          _,
        ) => goes(slot_pen, s, slot.f.state, Ended)),
      ]
    })
    w.on(slot.f.state.enters(Ended), [
      @m.each(
        booking,
        within=booking.f.slot,
        of=e => e.id(),
        where_=(b, _) => b[booking.f.state].among([Open]),
        door=@m.closed((s, _) => s[slot.f.state].among([Ended]), or_refuse=over),
        (b, _) => goes(booking_pen, b, booking.f.state, Ended),
      ),
    ])
    w.when_asked(post, (i, _) => {
      [
        @m.at(
          thread,
          e => @m.by_id(e[i.thread], missing=@m.refuse(not_found)),
          (t, e) => {
            @m.always(
              message_pen.births(_ => {
                [
                  message.f.thread.from(t.id()),
                  message.f.body.from(e[i.body]),
                  message.f.at.from(e.now()),
                ]
              }),
            )
          },
        ),
      ]
    })
    w.when_asked(paid_in, (i, _) => {
      [
        @m.at(fee, e => @m.by_id(e[i.fee], missing=@m.refuse(not_found)), (f, _) => {
          goes(fee_pen, f, fee.f.state, Done)
        }),
      ]
    })
    w.on(fee.f.state.enters(Done), [
      @m.at(task, e => @m.by_id(e[fee.f.task]), (t, _) => {
        goes(task_pen, t, task.f.state, Done)
      }),
    ])
    w.on(task.f.state.enters(Done), [
      @m.at(entry, e => @m.by_id(e[task.f.entry]), (x, _) => {
        goes(entry_pen, x, entry.f.state, Done)
      }),
    ])
    w.on(entry.f.state.enters(Done), [
      @m.at(contest, e => @m.by_id(e[entry.f.contest]), (c, _) => {
        @m.when(
          c[contest.f.chosen].at_least(c[contest.f.places]),
          contest_pen.apply(
            c.moves(contest.f.state, from=[Open], to=Done, or_refuse=over),
          ),
        ).otherwise(@m.skip(why="there are places left"))
      }),
    ])
    w.on(contest.f.state.enters(Done), [
      @m.each(
        entry,
        within=entry.f.contest,
        of=e => e.id(),
        where_=(x, _) => x[entry.f.state].among([Open]),
        door=@m.closed(
          (c, _) => c[contest.f.state].among([Done]),
          or_refuse=over,
        ),
        (x, _) => goes(entry_pen, x, entry.f.state, Ended),
      ),
    ])
    w.on(entry.f.state.enters(Ended), [
      @m.each(
        task,
        within=task.f.entry,
        of=e => e.id(),
        where_=(t, _) => t[task.f.state].among([Open]),
        door=@m.still_open(why="it gets its task when it is made"),
        (t, _) => task_pen.in_turn(goes(task_pen, t, task.f.state, Ended)),
      ),
    ])
    w.on(task.f.state.enters(Ended), [
      @m.each(
        fee,
        within=fee.f.task,
        of=e => e.id(),
        where_=(f, _) => f[fee.f.state].among([Open]),
        door=@m.still_open(why="it gets its fee when it is made"),
        (f, _) => fee_pen.in_turn(goes(fee_pen, f, fee.f.state, Ended)),
      ),
    ])
    w.when_asked(leave, (_, me) => {
      [
        @m.at(user, _ => @m.by_id(me.id(), missing=@m.refuse(not_found)), (u, _) => {
          goes(user_pen, u, user.f.state, Done)
        }),
      ]
    })
    w.on(user.f.state.enters(Done), [
      @m.each(
        booking,
        within=booking.f.guest,
        of=e => e.id(),
        where_=(b, _) => b[booking.f.state].among([Open]),
        door=@m.closed(
          (u, _) => u[user.f.state].among([Done, Ended]),
          or_refuse=shut_out,
        ),
        (b, _) => goes(booking_pen, b, booking.f.state, Ended),
      ),
    ])
    w.when_asked(shuts_out, (i, _) => {
      [
        @m.at(user, e => @m.by_id(e[i.user], missing=@m.refuse(not_found)), (
          u,
          _,
        ) => goes(user_pen, u, user.f.state, Ended)),
      ]
    })
    w.on(user.f.state.enters(Ended), [
      @m.each(
        listing,
        within=listing.f.owner,
        of=e => e.id(),
        where_=(l, _) => l[listing.f.state].among([Open]),
        door=@m.closed(
          (u, _) => u[user.f.state].among([Done, Ended]),
          or_refuse=shut_out,
        ),
        (l, _) => goes(listing_pen, l, listing.f.state, Ended),
      ),
    ])
    w.on(listing.f.state.enters(Ended), [
      @m.each(
        bid,
        within=bid.f.listing,
        of=e => e.id(),
        where_=(b, _) => b[bid.f.state].among([Open]),
        door=@m.closed(
          (l, _) => l[listing.f.state].among([Ended]),
          or_refuse=over,
        ),
        (b, _) => bid_pen.in_turn(goes(bid_pen, b, bid.f.state, Ended)),
      ),
    ])
  },
)
