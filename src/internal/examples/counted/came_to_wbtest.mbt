// What an act has come to, read off the tables themselves.

///|
/// The ten of them.
#derive(Eq, @debug.Debug)
priv enum Act {
  /// Somebody books.
  Books
  /// A slot is closed, and with it so many bookings.
  Closes
  /// A message comes to a thread, which shows the latest.
  Posts
  /// So many tickets are opened, numbered in their desk.
  Numbers
  /// A fee is paid: its task is done, its entry chosen, and the contest over; so many others are not
  /// chosen, their tasks and their fees fall away.
  Cascades
  /// Somebody leaves: so many bookings of his end, and what is his is erased.
  Leaves
  /// Somebody is shut out: so many listings of his end, and the bid on each.
  ShutsOut
  /// A page of so many tickets, with more after it.
  Lists
  /// So many prints are asked for.
  AsksPrints
  /// They are sent to the printer, which answers at once.
  Prints
  /// So many tickets are asked for with the same key once more.
  Repeats
}

///|
fn Act::name(self : Act) -> String {
  match self {
    Books => "book"
    Closes => "close"
    Posts => "post"
    Numbers => "number"
    Cascades => "cascade"
    Leaves => "leave"
    ShutsOut => "shut_out"
    Lists => "list"
    AsksPrints => "ask_prints"
    Prints => "prints"
    Repeats => "repeat"
  }
}

///|
let all_acts : Array[Act] = [
  Books,
  Closes,
  Posts,
  Numbers,
  Cascades,
  Leaves,
  ShutsOut,
  Lists,
  AsksPrints,
  Prints,
  Repeats,
]

///|
/// How many are in each state, as "open 1, ended 9".
fn states(table : String, column : String, id : String) -> String {
  let one = (state : String) => {
    "(SELECT count(*) FROM \"\{table}\" WHERE \"\{column}\" \{id} AND \"state\" = '\{state}')"
  }
  "'\{table}: open ' || \{one("open")} || ', done ' || \{one("done")} || ', ended ' || \{one("ended")}"
}

///|
/// Of the row it was about. `personal`: how much personal data of this user there still is.
fn came_to(act : Act, id : String, personal : String) -> String {
  let is_ = "= '\{id}'"
  match act {
    Books | Closes =>
      "SELECT 'taken ' || \"taken\" || ' ' || \"state\" || '; ' || \{states("Booking", "slot_id", is_)} FROM \"Slot\" WHERE \"id\" \{is_}"
    Posts =>
      "SELECT \"last\" || '; ' || (SELECT count(*) FROM \"Message\" WHERE \"thread_id\" \{is_}) FROM \"Thread\" WHERE \"id\" \{is_}"
    Numbers | Repeats | Lists =>
      "SELECT count(*) || ' tickets, ' || count(DISTINCT \"no\") || ' numbers from ' || min(\"no\") || ' to ' || max(\"no\") || ', the first is ' || min(CASE WHEN \"no\" = 1 THEN \"about\" END) FROM \"Ticket\" WHERE \"desk_id\" \{is_}"
    Cascades => {
      let entries = "IN (SELECT \"id\" FROM \"Entry\" WHERE \"contest_id\" \{is_})"
      let tasks = "IN (SELECT \"id\" FROM \"Task\" WHERE \"entry_id\" \{entries})"
      "SELECT 'chosen ' || \"chosen\" || ' ' || \"state\" || '; ' || \{states("Entry", "contest_id", is_)} || '; ' || \{states("Task", "entry_id", entries)} || '; ' || \{states("Fee", "task_id", tasks)} FROM \"Contest\" WHERE \"id\" \{is_}"
    }
    Leaves =>
      "SELECT \"state\" || '; ' || \{states("Booking", "guest_id", is_)} || '; taken ' || (SELECT sum(\"taken\") FROM \"Slot\" WHERE \"id\" IN (SELECT \"slot_id\" FROM \"Booking\" WHERE \"guest_id\" \{is_})) || '; personal ' || \{personal} FROM \"User\" WHERE \"id\" \{is_}"
    ShutsOut => {
      let listings = "IN (SELECT \"id\" FROM \"Listing\" WHERE \"owner_id\" \{is_})"
      "SELECT \"state\" || '; ' || \{states("Listing", "owner_id", is_)} || '; bids ' || (SELECT sum(\"bids\") FROM \"Listing\" WHERE \"owner_id\" \{is_}) || '; ' || \{states("Bid", "listing_id", listings)} FROM \"User\" WHERE \"id\" \{is_}"
    }
    AsksPrints | Prints =>
      "SELECT 'asked ' || count(CASE WHEN \"state\" = 'asked' THEN 1 END) || ', printed ' || count(CASE WHEN \"state\" = 'printed' THEN 1 END) || ', links ' || count(\"link\") FROM \"Print\""
  }
}
