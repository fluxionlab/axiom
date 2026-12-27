// The ten things, each done to rows of its own.

///|
/// Large objects, in memory.
priv struct Shelf(Map[String, Bytes])

///|
impl @run.BlobStore for Shelf with fn put(self, key, body) {
  self.0[key] = body
}

///|
impl @run.BlobStore for Shelf with fn get(self, key) {
  self.0.get(key)
}

///|
impl @run.BlobStore for Shelf with fn delete(self, key) {
  self.0.remove(key)
}

///|
priv struct Yard {
  engine : @engine.Engine
  watched : Watched
  cap : @kernel.Cap
  door : @m.Door
  worker : @outside.Worker
  /// Whoever asks where it does not matter who.
  mut ann : String
  mut keys : Int32
  /// The time it is there. It goes on whenever somebody asks.
  now : Ref[Int64]
}

///|
async fn Yard::open(
  under : &@driver.DatabaseDriver,
  module_ : @m.Module,
  handlers : Array[@m.Handler],
  digest_keys~ : Map[String, Bytes] = Map([]),
  now~ : Ref[Int64] = Ref(1_750_000_000_000L),
  in_test~ : Bool = false,
) -> Yard {
  let cap = @kernel.Cap::mint()
  let watched = Watched::over(under)
  let program = @check.program([module_.plan(cap)])
  let judged = @meet.judged(program)
  // Nobody opens an application of which it is asked which of two rules is first.
  @debug.assert_eq(judged.asked.map(one => "\{one.who()}: \{one.text()}"), [])
  let env = @run.Env::new(
    cap,
    watched,
    program,
    clock=() => {
      now.val += 1L
      now.val
    },
    blobs=Some(Shelf(Map([]))),
    settings=Map([]),
    digest_keys~,
    in_test~,
  )
  let engine = @engine.Engine::open(
    env,
    module_.codes(cap),
    post_commit=[],
    take_back=false,
    // Only the statements are looked at. A machine with much to do may take long to give a connection.
    connection_within=120_000,
    table=judged.table,
  )
  let worker = @outside.Worker::new(
    engine,
    name="the worker",
    handlers.map(h => h.code(cap)),
  )
  {
    engine,
    watched,
    cap,
    door: @m.Door::new(cap),
    worker,
    ann: "",
    keys: 0,
    now,
  }
}

///|
/// Does at once what it is asked for.
fn[E] at_once(process : @m.Process[E, Receipt]) -> @m.Handler {
  process.handled_by(
    fn(_) { Completed([printer.f.link.to("at the counter")]) },
    look_up=fn(_) { Accepted },
  )
}

///|
/// The yard in which the ten things are done.
async fn Yard::of_acts(
  under : &@driver.DatabaseDriver,
  now? : Ref[Int64],
) -> Yard {
  let yard = Yard::open(under, counted, [at_once(printer)], now?)
  yard.ann = yard.starts(start_users, 1)[0]
  yard
}

///|
async fn[I, S, U] Yard::does(
  self : Yard,
  what : @m.Interaction[I, S, U],
  by : @m.By[U],
  cells : Array[@m.Cell[@m.Plain, @m.Plain, I]],
) -> @run.Outcome {
  @engine.dispatch(
    self.engine,
    Asked(
      interaction=what.name,
      by=by.plan(self.cap),
      cells=what.payload(cells, self.cap),
      seen=Map([]),
    ),
  )
}

///|
fn Yard::one(self : Yard, id : String) -> @m.By[User] {
  self.door.signed_in(me, @m.Id::parse(id), until=@m.at_ms(4_000_000_000_000L))
}

///|
/// The ids of the rows it begins with, in the order they were made.
async fn Yard::starts(
  self : Yard,
  what : @m.Interaction[Start, Unit, @m.System],
  many : Int32,
  whose? : String,
) -> Array[String] {
  self.does(what, self.door.system("the yard"), [
    what.f.many.to(many.to_int64()),
    what.f.whose.to(whose.map(id => @m.Id::parse(id))),
  ]).born.map(row => row.id)
}

///|
async fn Yard::tickets(
  self : Yard,
  what : @m.Interaction[OpenTickets, Unit, User],
  at : String,
  many : Int32,
  key : String,
) -> @run.Outcome {
  self.does(what, self.one(self.ann), [
    what.f.desk.to(@m.Id::parse(at)),
    what.f.many.to(many.to_int64()),
    what.f.key.to(key),
  ])
}

///|
async fn Yard::says(self : Yard, act : Act, id : String) -> String {
  let personal = "(SELECT count(*) FROM (SELECT \"name\" AS p FROM \"User\" WHERE \"id\" = '\{id}' UNION ALL SELECT \"note\" FROM \"Booking\" WHERE \"guest_id\" = '\{id}') x WHERE p IS NOT NULL)"
  let rows = self.watched.under.query(came_to(act, id, personal), [])
  if rows is [row] && row.get_at(0) is Some(Text(says)) {
    says
  } else {
    "nothing"
  }
}

///|
/// Does it to so many rows. What was sent for it, and what it has come to.
async fn Yard::act(
  self : Yard,
  act : Act,
  many : Int32,
) -> (Array[Sent], String) {
  let mut about = ""
  let mut more = ""
  let sent = match act {
    Books => {
      about = self.starts(start_one_slot, many, whose=self.ann)[0]
      self.watched.during(() => {
        ignore(
          self.does(book, self.one(self.ann), [
            book.f.slot.to(@m.Id::parse(about)),
            book.f.note.to(@m.Personal::of("at the window")),
          ]),
        )
      })
    }
    Closes => {
      about = self.starts(start_one_slot, many, whose=self.ann)[0]
      self.watched.during(() => {
        ignore(
          self.does(close_slot, self.one(self.ann), [
            close_slot.f.slot.to(@m.Id::parse(about)),
          ]),
        )
      })
    }
    Posts => {
      about = self.starts(start_thread, 1)[0]
      let says = async fn(body : String) {
        ignore(
          self.does(post, self.one(self.ann), [
            post.f.thread.to(@m.Id::parse(about)),
            post.f.body.to(body),
          ]),
        )
      }
      for i in 0..<many {
        says("the \{i + 1}. word")
      }
      self.watched.during(() => says("the last word"))
    }
    Numbers => {
      about = self.starts(start_desk, 1)[0]
      ignore(self.tickets(open_tickets, about, 3, "before"))
      self.watched.during(() => {
        ignore(self.tickets(open_tickets, about, many, "now"))
      })
    }
    Repeats => {
      about = self.starts(start_desk, 1)[0]
      self.keys += 1
      let key = "key \{self.keys}"
      let first = self.tickets(open_tickets_once, about, many, key)
      self.watched.during(() => {
        let again = self.tickets(open_tickets_once, about, many, key)
        more = "; replayed \{again.replayed}, the same \{again.event == first.event && again.born.length() == many}"
      })
    }
    Cascades => {
      let rows = self.does(start_contest, self.door.system("the yard"), [
          start_contest.f.many.to(many.to_int64()),
          start_contest.f.whose.to(None),
        ]).born
      about = rows[0].id
      let paid = rows.iter().find_first(r => r.entity == "Fee").unwrap().id
      self.watched.during(() => {
        ignore(
          self.does(paid_in, self.door.system("the bank"), [
            paid_in.f.fee.to(@m.Id::parse(paid)),
          ]),
        )
      })
    }
    Leaves => {
      about = self.starts(start_users, 1)[0]
      ignore(self.starts(start_slots, many, whose=about))
      self.watched.during(() => {
        ignore(self.does(leave, self.one(about), [leave.f.why.to("tired")]))
      })
    }
    ShutsOut => {
      about = self.starts(start_users, 1)[0]
      ignore(self.starts(start_listings, many, whose=about))
      self.watched.during(() => {
        ignore(
          self.does(shuts_out, self.door.system("the guard"), [
            shuts_out.f.user.to(@m.Id::parse(about)),
          ]),
        )
      })
    }
    Lists => {
      about = self.starts(start_desk, 1)[0]
      ignore(self.tickets(open_tickets, about, 180, "all"))
      self.watched.during(() => {
        let page = @read.ask(
          self.engine.env,
          self.engine.tables,
          self.one(self.ann).plan(self.cap),
          tickets_of.plan(self.cap),
          tickets_of.args([tickets_of.f.desk.to(@m.Id::parse(about))], self.cap),
          after=None,
          at_most=many,
        )
        let shown = (row : @read.Seen) => {
          row.shows
          .iter()
          .drop(1)
          .map(x => {
            match x {
              Value(Int(n)) => n.to_string()
              Value(Text(s)) => s
              _ => "?"
            }
          })
          .join(" ")
        }
        more = "; \{page.rows.length()} rows, from \{shown(page.rows[0])} to \{shown(page.rows[page.rows.length() - 1])}, more \{page.next is Some(_)}"
      })
    }
    AsksPrints => {
      let sent = self.watched.during(() => {
        ignore(
          self.does(ask_prints, self.one(self.ann), [
            ask_prints.f.many.to(many.to_int64()),
          ]),
        )
      })
      more = self.says(act, "")
      self.all_printed()
      sent
    }
    Prints => {
      ignore(
        self.does(ask_prints, self.one(self.ann), [
          ask_prints.f.many.to(many.to_int64()),
        ]),
      )
      self.watched.during(() => self.all_printed())
    }
  }
  match act {
    AsksPrints => (sent, more)
    _ => (sent, self.says(act, about) + more)
  }
}

///|
async fn Yard::all_printed(self : Yard) -> Unit {
  let halt = @run.Halt::new()
  while self.worker.deliver_round(halt).did > 0 {

  }
}
