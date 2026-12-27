///|
/// Everything a dispatch may ask the tree for, as whoever does it counts: the rules a node causes, the
/// branches of each, and the effects of each branch. Tells what is not found, and the arms of which
/// nothing at all is there: those can never be done.
fn astray(program : @plan.Program) -> (Array[String], Array[String]) {
  let wrong : Array[String] = []
  let never : Array[String] = []
  for root in program.roots {
    for n, node in root.nodes {
      for place, step in program.caused_by(root.root, node) {
        for one in step.branches() {
          let (branch, then) = one
          guard then is Apply(effects) else { continue }
          let from = (effect : Int32) => {
            step.from(node=n, step=place, branch~, effect~)
          }
          let asked : Array[(@plan.FromPlan, String, @plan.HappensPlan)] = []
          if then.change() is Some(first) {
            asked.push((from(first), step.entity, Changed([])))
          }
          for i, e in effects {
            match e {
              Moves(column~, to~, ..) =>
                asked.push((from(i), step.entity, Enters(column~, state=to)))
              Born(entity~, _) => asked.push((from(i), entity, Born))
              Remove =>
                for gone in [step.entity, ..program.goes_along(step.entity)] {
                  asked.push((from(i), gone, Removed))
                }
              Set(_) | SetIfGiven(_) => ()
            }
          }
          let missing = asked.filter_map(x => {
            try root.child(x.0, x.1, x.2) catch {
              Astray(why) => Some(why)
            } noraise {
              _ => None
            }
          })
          let at = "\{root.root |> @debug.to_string} \{n}: \{step.name} \{branch |> @debug.to_string}"
          if missing.length() == asked.length() && asked is [_, ..] {
            never.push(at)
          } else {
            wrong.append(missing.map(w => "\{at}: \{w}"))
          }
        }
      }
    }
  }
  (wrong, never)
}

///|
fn told_by(ast : @plan.Ast) -> String {
  match ast {
    Cell(row, path) => "\{row |> @debug.to_string}.\{path.text()}"
    IdOf(row) => "\{row |> @debug.to_string}.id"
    Mine(path) => "me.\{path.text()}"
    MineId => "me.id"
    x => @debug.to_string(x)
  }
}

///|
/// What is held, a line each, as the tests of this file read it.
fn held(root : @plan.RootPlan) -> String {
  let out = ["\{root.root |> @debug.to_string}"]
  for i, n in root.nodes {
    let by = match n.from {
      Some(f) =>
        " <- \{f.node} \{f.rule} \{f.branch |> @debug.to_string} \{f.effect}"
      None => ""
    }
    out.push("  \{i} \{n.entity} \{n.happens |> @debug.to_string}\{by}")
  }
  let when = (w : @plan.When) => {
    match w {
      Round(n) => "round \{n}"
      Rehearsed => "rehearsed"
      Node(n) => "node \{n}"
    }
  }
  for i, l in root.rows {
    let reach = match l.reach {
      Told(node~, ast) => "\{node}: \{told_by(ast)}"
      Keyed(node~, key~, cells) =>
        "\{node}: key \{key} (\{cells.map(c => told_by(c.value)).join(", ")})"
      Along(line~, hop) => "[\{line}].\{hop.via}"
      Through(line~, hop) => "[\{line}, and all left out].\{hop.via}"
      KeyedAs(line~, key~, pairs) =>
        "key \{key} (\{pairs.map(p => "[\{line}].\{p.0}").join(", ")})"
      Within(line~, column) => "all with \{column} = [\{line}]"
      Row(node~) => "\{node}: the row"
      Hosts(node~, rule~) => "\{node}: hosts of \{rule}"
      x => @debug.to_string(x)
    }
    out.push(
      "  [\{i}] \{l.entity} \{l.strength |> @debug.to_string} \{l.why |> @debug.to_string}, \{reach}, \{when(l.when)}, \{l.at}",
    )
  }
  for k in root.keys {
    let key = match k.key {
      Of(entity~, key~, cells) =>
        "\{entity} \{key} (\{cells.map(c => told_by(c.value)).join(", ")})"
      As(entity~, key~, line~, pairs) =>
        "\{entity} \{key} (\{pairs.map(p => "[\{line}].\{p.0}").join(", ")})"
      Once => "once"
    }
    out.push(
      "  key \{key} \{k.why |> @debug.to_string}, node \{k.node}, \{when(k.when)}, \{k.at}",
    )
  }
  out.join("\n")
}

///|
/// Every root with what it holds, and the doors.
fn all_held(program : @plan.Program) -> String {
  let doors = program.doors.map(d => {
    "door \{d.entity}\{if d.key { " key" } else { "" }}\{if d.share { " share" } else { "" }}"
  })
  [..program.roots.map(held), ..doors].join("\n")
}

///|
test "each thing that can be done has its one node" {
  for modules in [all, [libraries]] {
    let (wrong, never) = astray(@check.program(plans(modules)))
    assert_eq(wrong, [])
    assert_eq(never, [])
  }
}

///|
test "what is held by the applications the write side was settled with" {
  inspect(
    all_held(@check.program(plans(all))),
    content=(
      #|Asked("Join")
      #|  0 Join Asked
      #|  1 User Born <- 0 Join Decided 0
      #|Asked("AddSlots")
      #|  0 AddSlots Asked
      #|  1 Slot Born <- 0 AddSlots Decided 0
      #|  2 Slot Enters(column="state", state="open") <- 0 AddSlots Decided 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, AddSlots
      #|Asked("EditSlot")
      #|  0 EditSlot Asked
      #|  1 Slot Changed(["title", "note"]) <- 0 EditSlot#1 Arm(0) 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, EditSlot
      #|  [1] Slot KeyShare Mine, Item("slot_id"), round 0, EditSlot.slot_id
      #|  [2] Slot Change Host, 0: hosts of EditSlot#1, round 0, EditSlot#1
      #|Asked("Book")
      #|  0 Book Asked
      #|  1 Booking Born <- 0 Book#1 Arm(1) 0
      #|  2 Booking Enters(column="state", state="declined") <- 0 Book#1 Arm(1) 0
      #|  3 Booking Born <- 0 Book#1 Arm(2) 0
      #|  4 Booking Enters(column="state", state="held") <- 0 Book#1 Arm(2) 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, Book
      #|  [1] Slot Share HostAsked, 0: hosts of Book#1, round 0, Book#1
      #|  [2] Slot Change Total, 1: Event.slot_id, node 1, Book#1
      #|  [3] Slot Share SweepEnter, 3: Event.slot_id, node 3, Book#1
      #|  [4] Slot Change Total, 3: Event.slot_id, node 3, Book#1
      #|  [5] Slot Share GateBirth, 4: Event.slot_id, node 4, Book#1
      #|  key Booking 0 (Event.slot_id, Event.guest) Gained, node 3, node 3, Booking (slot_id, guest)
      #|Asked("CloseSlot")
      #|  0 CloseSlot Asked
      #|  1 Slot Changed(["state"]) <- 0 CloseSlot#1 Arm(0) 0
      #|  2 Slot Enters(column="state", state="closed") <- 0 CloseSlot#1 Arm(0) 0
      #|  3 Booking Changed(["state"]) <- 0 CloseSlot#2 Arm(0) 0
      #|  4 Booking Enters(column="state", state="cancelled") <- 0 CloseSlot#2 Arm(0) 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, CloseSlot
      #|  [1] Slot KeyShare Mine, Item("slot_id"), round 0, CloseSlot.slot_id
      #|  [2] Slot Change Host, 0: hosts of CloseSlot#1, round 0, CloseSlot#1
      #|  [3] Booking Change Host, 0: hosts of CloseSlot#2, round 0, CloseSlot#2
      #|  [4] Slot Change Sweep, 0: Event.slot_id, round 0, CloseSlot#2
      #|  [5] Slot Change Total, 3: Event.slot_id, node 3, CloseSlot#2
      #|  key Booking 0 (Was.slot_id, Was.guest) GivenUp, node 3, node 3, Booking (slot_id, guest)
      #|Asked("IssuePass")
      #|  0 IssuePass Asked
      #|  1 Pass Born <- 0 IssuePass Decided 0
      #|  2 Pass Enters(column="state", state="unused") <- 0 IssuePass Decided 0
      #|  [0] Booking KeyShare PointedAt, 1: Event.booking_id, node 1, IssuePass
      #|  [1] Booking KeyShare PointedAt, Item("booking_id"), round 0, IssuePass, as is guessed
      #|Asked("ShowPass")
      #|  0 ShowPass Asked
      #|  1 Pass Changed(["state"]) <- 0 ShowPass#1 Arm(1) 1
      #|  2 CheckIn Born <- 0 ShowPass#1 Arm(1) 0
      #|  3 CheckIn Enters(column="verdict", state="accepted") <- 0 ShowPass#1 Arm(1) 0
      #|  4 Pass Enters(column="state", state="used") <- 0 ShowPass#1 Arm(1) 1
      #|  5 Pass Changed(["wrong"]) <- 0 ShowPass#1 Arm(2) 1
      #|  6 CheckIn Born <- 0 ShowPass#1 Arm(2) 0
      #|  7 CheckIn Enters(column="verdict", state="wrong_code") <- 0 ShowPass#1 Arm(2) 0
      #|  8 Pass Changed(["state", "wrong"]) <- 0 ShowPass#1 Arm(3) 1
      #|  9 CheckIn Born <- 0 ShowPass#1 Arm(3) 0
      #|  10 CheckIn Enters(column="verdict", state="wrong_code") <- 0 ShowPass#1 Arm(3) 0
      #|  11 Pass Enters(column="state", state="locked") <- 0 ShowPass#1 Arm(3) 1
      #|  [0] Pass Change Host, 0: hosts of ShowPass#1, round 0, ShowPass#1
      #|Asked("MakeOffer")
      #|  0 MakeOffer Asked
      #|  1 Offer Born <- 0 MakeOffer Decided 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, MakeOffer
      #|Asked("EditOffer")
      #|  0 EditOffer Asked
      #|  1 Edited Born <- 0 EditOffer Decided 0
      #|  2 Offer Changed(["title", "price"]) <- 1 orders: Edited born#1 Arm(0) 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, EditOffer
      #|  [1] Offer Share Seen, Item("offer_id"), round 0, EditOffer.offer_id
      #|  [2] Offer KeyShare Mine, Item("offer_id"), round 0, EditOffer.offer_id
      #|  [3] Offer Change Read, Read(0), rehearsed, EditOffer
      #|  [4] Offer Change Host, 1: hosts of orders: Edited born#1, node 1, orders: Edited born#1
      #|Asked("PlaceOrder")
      #|  0 PlaceOrder Asked
      #|  1 Order Born <- 0 PlaceOrder#1 Arm(1) 0
      #|  2 Order Enters(column="state", state="unpaid") <- 0 PlaceOrder#1 Arm(1) 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, PlaceOrder
      #|  [1] Offer Share HostAsked, 0: hosts of PlaceOrder#1, round 0, PlaceOrder#1
      #|  key once Once, node 0, round 0, PlaceOrder
      #|Asked("MoneyIn")
      #|  0 MoneyIn Asked
      #|  1 Receipt Born <- 0 MoneyIn#1 Arm(0) 0
      #|  2 Receipt Enters(column="state", state="late") <- 0 MoneyIn#1 Arm(0) 0
      #|  3 Refund Born <- 2 orders: Receipt.state enters late#1 Arm(0) 0
      #|  4 Refund Enters(column="state", state="asking") <- 2 orders: Receipt.state enters late#1 Arm(0) 0
      #|  5 Receipt Born <- 0 MoneyIn#1 Arm(1) 0
      #|  6 Receipt Enters(column="state", state="counted") <- 0 MoneyIn#1 Arm(1) 0
      #|  7 Order Changed(["state"]) <- 0 MoneyIn#1 Arm(2) 1
      #|  8 Receipt Born <- 0 MoneyIn#1 Arm(2) 0
      #|  9 Receipt Enters(column="state", state="counted") <- 0 MoneyIn#1 Arm(2) 0
      #|  10 Order Enters(column="state", state="paid") <- 0 MoneyIn#1 Arm(2) 1
      #|  [0] _Received_ Change Received, Received, round 0, MoneyIn
      #|  [1] Order Change Host, 0: hosts of MoneyIn#1, round 0, MoneyIn#1
      #|  [2] Order Change Total, 1: Event.order_id, node 1, MoneyIn#1
      #|  [3] Receipt Share SentUp, 4: Event.receipt_id, node 4, orders: Receipt.state enters late#1
      #|  [4] Order Share SentUp, [3].order_id, node 4, orders: Receipt.state enters late#1
      #|  [5] User Share SentUp, [4].buyer, node 4, orders: Receipt.state enters late#1
      #|  [6] Order Change Total, 5: Event.order_id, node 5, MoneyIn#1
      #|  [7] Order Change Total, 8: Event.order_id, node 8, MoneyIn#1
      #|  key once Reported, node 0, round 0, MoneyIn
      #|Asked("Hire")
      #|  0 Hire Asked
      #|  1 Clerk Born <- 0 Hire Decided 0
      #|Asked("Pair")
      #|  0 Pair Asked
      #|  1 Board Born <- 0 Pair#1 Newborn 0
      #|  2 Board Changed(["at"]) <- 0 Pair#1 Arm(1) 0
      #|  3 Booking Removed <- 0 Pair#2 Arm(0) 0
      #|  4 Pairing Born <- 0 Pair Decided 0
      #|  [0] User KeyShare Caller, Layer(0), round 0, Pair
      #|  [1] Slot Share Seen, Item("slot_id"), round 0, Pair.slot_id
      #|  [2] Slot Share Needs, 0: Event.slot_id, round 1, Pair
      #|  [3] Slot Change Read, Read(0), rehearsed, Pair
      #|  [4] Booking Change Read, Read(1), rehearsed, Pair
      #|  [5] Slot Change ReadAnchor, ReadAnchor(2), rehearsed, Pair
      #|  [6] Pairing Share ReadOf, Read(2), rehearsed, Pair
      #|  [7] Board Change Host, 0: hosts of Pair#1, round 0, Pair#1
      #|  [8] Booking Strong Removed, 0: hosts of Pair#2, round 0, Pair#2
      #|  [9] Board Share Again, 1: key 0 (Event.slot_id, Event.screen), node 1, Pair#1
      #|  [10] Slot Change Numbered, 1: Event.slot_id, node 1, Pair#1
      #|  [11] Slot Change RemovedParent, 3: Was.slot_id, node 3, Pair#2
      #|  [12] Pairing Share Again, 4: key 0 (Event.slot_id, Event.hint), node 4, Pair
      #|  [13] Slot Change Numbered, 4: Event.slot_id, node 4, Pair
      #|  [14] Slot Share ReadEnter, 4: Event.slot_id, node 4, Pair
      #|  key Booking 0 (Lit(NoValue), Lit(NoValue)) LookedFor, node 0, rehearsed, Pair
      #|  key Board 0 (Event.slot_id, Event.screen) LookedFor, node 0, round 0, Pair#1
      #|  key Booking 0 (Event.slot_id, me.id) LookedFor, node 0, round 0, Pair#2
      #|  key Board 0 (Event.slot_id, Event.screen) Gained, node 1, node 1, Board (slot_id, screen)
      #|  key Board 1 (Event.a, Event.b) Gained, node 1, node 1, Board (a, b)
      #|  key Booking 0 (Was.slot_id, Was.guest) GivenUp, node 3, node 3, Booking (slot_id, guest)
      #|  key Pairing 0 (Event.slot_id, Event.hint) Gained, node 4, node 4, Pairing (slot_id, hint)
      #|  key Pairing 1 (Event.a, Event.b) Gained, node 4, node 4, Pairing (a, b)
      #|Completed("SendRefund")
      #|  0 Refund Answered
      #|  1 Refund Changed(["state", "reference"]) <- 0 SendRefund completed#1 Arm(0) 0
      #|  2 Refund Enters(column="state", state="sent") <- 0 SendRefund completed#1 Arm(0) 0
      #|  [0] _Received_ Change Received, Received, round 0, SendRefund
      #|  [1] Refund Change Answered, Cause, round 0, SendRefund
      #|  [2] Refund Change Host, 0: hosts of SendRefund completed#1, round 0, SendRefund completed#1
      #|Failed("SendRefund")
      #|  0 Refund Answered
      #|  1 Refund Changed(["state"]) <- 0 SendRefund failed#1 Arm(0) 0
      #|  2 Refund Enters(column="state", state="refused") <- 0 SendRefund failed#1 Arm(0) 0
      #|  [0] _Received_ Change Received, Received, round 0, SendRefund
      #|  [1] Refund Change Answered, Cause, round 0, SendRefund
      #|  [2] Refund Change Host, 0: hosts of SendRefund failed#1, round 0, SendRefund failed#1
      #|TurnedCompleted("SendRefund")
      #|  0 Refund Answered
      #|  [0] _Received_ Change Received, Received, round 0, SendRefund
      #|  [1] Refund Change AnsweredLate, Cause, round 0, SendRefund
      #|TurnedFailed("SendRefund")
      #|  0 Refund Answered
      #|  [0] _Received_ Change Received, Received, round 0, SendRefund
      #|  [1] Refund Change AnsweredLate, Cause, round 0, SendRefund
      #|Unknown("SendRefund")
      #|  0 Refund Answered
      #|  1 Refund Changed(["state"]) <- 0 SendRefund unknown Arm(0) 0
      #|  2 Refund Enters(column="state", state="unclear") <- 0 SendRefund unknown Arm(0) 0
      #|  [0] Refund Change Answered, Cause, round 0, SendRefund
      #|  [1] Refund Change Host, 0: hosts of SendRefund unknown, round 0, SendRefund unknown
      #|Nowhere("SendRefund")
      #|  0 Refund Answered
      #|  [0] _Received_ Change Received, Received, round 0, SendRefund
      #|  [1] Refund Change AnsweredLate, Cause, round 0, SendRefund
      #|Due("OrderLapses")
      #|  0 Order Due
      #|  1 Order Changed(["state"]) <- 0 orders: OrderLapses due#1 Arm(0) 0
      #|  2 Order Enters(column="state", state="lapsed") <- 0 orders: OrderLapses due#1 Arm(0) 0
      #|  [0] Order Change Due, Cause, round 0, OrderLapses
      #|  [1] Order Change Host, 0: hosts of orders: OrderLapses due#1, round 0, orders: OrderLapses due#1
      #|door Board share
      #|door Booking key
      #|door Offer share
      #|door Order share
      #|door Slot share
    ),
  )
}

///|
test "what is held where somebody acts for another, is erased, or gives up a key" {
  assert_eq(@app.check_all([libraries]).map(f => "\{f}"), [])
  inspect(
    all_held(@check.program(plans([libraries]))),
    content=(
      #|Asked("Lend")
      #|  0 Lend Asked
      #|  1 Loan Born <- 0 Lend Decided 0
      #|  [0] Keeper KeyShare Caller, Layer(1), round 0, Lend
      #|  [1] Library Share CallerUp, [0].library_id, round 1, Lend
      #|  [2] Reader KeyShare Caller, Layer(0), round 0, Lend
      #|  [3] Library KeyShare Mine, Item("library_id"), round 0, Lend.library_id
      #|  [4] Library Share SweepEnter, 1: Event.library_id, node 1, Lend
      #|  [5] Library Change Total, 1: Event.library_id, node 1, Lend
      #|  [6] Library Share LimitUp, 1: Event.library_id, node 1, Lend
      #|  [7] Reader KeyShare PointedAt, 1: Event.reader_id, node 1, Lend
      #|  [8] Library KeyShare PointedAt, 1: Event.library_id, node 1, Lend
      #|  [9] Reader KeyShare Owner, 1: Event.reader_id, node 1, Lend
      #|  key Loan 0 (Event.library_id, Event.shelf) Gained, node 1, node 1, Loan (library_id, shelf)
      #|Asked("Leave")
      #|  0 Leave Asked
      #|  1 Reader Changed(["standing"]) <- 0 Leave#1 Arm(0) 0
      #|  2 Reader Enters(column="standing", state="left") <- 0 Leave#1 Arm(0) 0
      #|  [0] Reader KeyShare Caller, Layer(0), round 0, Leave
      #|  [1] Reader Strong Erased, 0: hosts of Leave#1, round 0, Leave#1
      #|  [2] Reader Strong Erased, 2: the row, node 2, Leave#1
      #|  [3] Loan Change ErasedOf, all with reader_id = [2], node 2, Leave#1
      #|  [4] Library Share LimitUp, [3].library_id, node 2, Leave#1
      #|  [5] Library Share DueUp, [3].library_id, node 2, Leave#1
      #|  [6] Strike Change ErasedOf, all with reader_id = [2], node 2, Leave#1
      #|Asked("GiveStrike")
      #|  0 GiveStrike Asked
      #|  1 Strike Born <- 0 GiveStrike#1 Arm(0) 0
      #|  [0] Keeper KeyShare Caller, Layer(1), round 0, GiveStrike
      #|  [1] Library Share CallerUp, [0].library_id, round 1, GiveStrike
      #|  [2] Reader KeyShare Caller, Layer(0), round 0, GiveStrike
      #|  [3] Library KeyShare Mine, Item("library_id"), round 0, GiveStrike.library_id
      #|  [4] Loan KeyShare Mine, Item("loan_id"), round 0, GiveStrike.loan_id
      #|  [5] Reader Share MineUp, [4].reader_id, round 1, GiveStrike.loan_id
      #|  [6] Reader Share NoneAnchor, [4].reader_id, round 1, GiveStrike.loan_id
      #|  [7] Loan KeyShare GoesWith, Item("loan_id"), round 0, GiveStrike.loan_id
      #|  [8] Library Share GoesWithOther, Item("library_id"), round 0, GiveStrike.loan_id
      #|  [9] Loan Share HostAsked, 0: hosts of GiveStrike#1, round 0, GiveStrike#1
      #|  [10] Reader Change NoneEnter, 1: Event.reader_id, node 1, GiveStrike#1
      #|  [11] Reader Strong Total, 1: Event.reader_id, node 1, GiveStrike#1
      #|  [12] Reader KeyShare PointedAt, 1: Event.reader_id, node 1, GiveStrike#1
      #|  [13] Reader KeyShare Owner, 1: Event.reader_id, node 1, GiveStrike#1
      #|Asked("Tidy")
      #|  0 Tidy Asked
      #|  1 Loan Changed(["shelf"]) <- 0 Tidy#1 Arm(0) 0
      #|  2 Library Changed(["most"]) <- 0 Tidy#2 Arm(0) 0
      #|  [0] Keeper KeyShare Caller, Layer(1), round 0, Tidy
      #|  [1] Library Share CallerUp, [0].library_id, round 1, Tidy
      #|  [2] Reader KeyShare Caller, Layer(0), round 0, Tidy
      #|  [3] Library KeyShare Mine, Item("library_id"), round 0, Tidy.library_id
      #|  [4] Loan Change Host, 0: hosts of Tidy#1, round 0, Tidy#1
      #|  [5] Library Change Sweep, 0: Event.library_id, round 0, Tidy#1
      #|  [6] Library Change Host, 0: hosts of Tidy#2, round 0, Tidy#2
      #|  [7] Library Share LimitUp, 1: Event.library_id, node 1, Tidy#1
      #|  [8] Library Share DueUp, 1: Event.library_id, node 1, Tidy#1
      #|  [9] Library Share LimitUp, 2: the row, node 2, Tidy#2
      #|  [10] Loan Share LimitUp, all with library_id = [9], node 2, Tidy#2
      #|  [11] Library Share DueUp, 2: the row, node 2, Tidy#2
      #|  [12] Loan Change Waits, all with library_id = [11], node 2, Tidy#2
      #|  [13] Library Share DueUp, [12].library_id, node 2, Tidy#2
      #|  [14] Reader KeyShare GivesUpKey, 1: Event.reader_id, node 1, Tidy#1
      #|  [15] Library KeyShare GivesUpKey, 1: Event.library_id, node 1, Tidy#1
      #|  key Loan 0 (Was.library_id, Was.shelf) GivenUp, node 1, node 1, Loan (library_id, shelf)
      #|  key Loan 0 (Event.library_id, Event.shelf) Gained, node 1, node 1, Loan (library_id, shelf)
      #|Asked("Close")
      #|  0 Close Asked
      #|  1 Library Removed <- 0 Close#1 Arm(0) 0
      #|  2 Loan Removed <- 0 Close#1 Arm(0) 0
      #|  [0] Keeper KeyShare Caller, Layer(1), round 0, Close
      #|  [1] Library Share CallerUp, [0].library_id, round 1, Close
      #|  [2] Reader KeyShare Caller, Layer(0), round 0, Close
      #|  [3] Library KeyShare Mine, Item("library_id"), round 0, Close.library_id
      #|  [4] Library Strong Removed, 0: hosts of Close#1, round 0, Close#1
      #|  [5] Town Change RemovedParent, 1: Was.town_id, node 1, Close#1
      #|  [6] Loan Strong RemovedToo, 2: the row, node 2, Close#1
      #|  [7] Library Change RemovedParent, 2: Was.library_id, node 2, Close#1
      #|  key Loan 0 (Was.library_id, Was.shelf) GivenUp, node 2, node 2, Loan (library_id, shelf)
      #|Asked("Browse")
      #|  0 Browse Asked
      #|  [0] Reader KeyShare Caller, Layer(0), round 0, Browse
      #|  [1] Library KeyShare Mine, Item("library_id"), round 0, Browse.library_id
      #|  [2] Keeper Share MineUp, Tied("library_id"), round 1, Browse.library_id
      #|  [3] Loan Share FoundByKey, Tied("library_id"), round 1, Browse.library_id
      #|  [4] Loan Share MineUp, Tied("library_id"), round 1, Browse.library_id
      #|Asked("Bring")
      #|  0 Bring Asked
      #|  [0] Loan KeyShare WhoKnows, Item("loan_id"), round 0, Bring.loan_id
      #|  [1] Library KeyShare Present, Item("library_id"), round 0, Bring.library_id
      #|  [2] Loan Share Needs, 0: Event.loan_id, round 1, Bring
      #|  [3] Library Share NeedsUp, [2].library_id, round 2, Bring
      #|Due("Overdue")
      #|  0 Loan Due
      #|  1 Loan Changed(["days"]) <- 0 libraries: Overdue due#1 Arm(0) 0
      #|  [0] Loan Change Due, Cause, round 0, Overdue
      #|  [1] Library Share DueUp, [0].library_id, round 1, Overdue
      #|  [2] Loan Change Host, 0: hosts of libraries: Overdue due#1, round 0, libraries: Overdue due#1
      #|  [3] Library Share Up, [2].library_id, round 1, libraries: Overdue due#1
      #|  [4] Library Share SweepEnter, 1: Event.library_id, node 1, libraries: Overdue due#1
      #|  [5] Library Share LimitUp, 1: Event.library_id, node 1, libraries: Overdue due#1
      #|  [6] Library Share DueUp, 1: Event.library_id, node 1, libraries: Overdue due#1
      #|door Library key share
      #|door Loan key share
      #|door Reader key share

    ),
  )
}

///|
priv struct Extend {
  loan : @m.Field[Extend, @m.Id[Loan], @m.Found]
}

///|
/// A row of his own is read through as anybody's is, and it is still asked for as his.
test "what is held where a row of his own is read through" {
  let longer : @m.Interaction[Extend, Unit, Reader] = @m.interaction(
    "Extend",
    who=readers,
    outcome=@m.done(),
    i => {
      loan: i.arg_row(
        "loan_id",
        loan.name,
        whose=@m.mine((l, me) => l[loan.f.reader].equals(me.id())),
      ),
    },
  )
  let modules = [
    libraries,
    @m.module_("more", [longer.part()], wires=w => {
      w.when_asked(longer, (i, _) => {
        [
          @m.at(library, e => @m.by_id(e[i.loan.then(loan.f.library)]), (l, _) => {
            @m.always(library_pen.apply(l.set(library.f.most, @m.lit(1))))
          }),
        ]
      })
    }),
  ]
  assert_eq(@app.check_all(modules).map(f => "\{f}"), [])
  let roots = @check.program(plans(modules)).roots
  inspect(
    held(roots.iter().find_first(r => r.root == Asked("Extend")).unwrap()),
    content=(
      #|Asked("Extend")
      #|  0 Extend Asked
      #|  1 Library Changed(["most"]) <- 0 Extend#1 Arm(0) 0
      #|  [0] Reader KeyShare Caller, Layer(0), round 0, Extend
      #|  [1] Loan KeyShare Mine, Item("loan_id"), round 0, Extend.loan_id
      #|  [2] Library Change Host, 0: hosts of Extend#1, round 0, Extend#1
      #|  [3] Loan Share Up, 0: Event.loan_id, round 0, Extend#1
      #|  [4] Library Share LimitUp, 1: the row, node 1, Extend#1
      #|  [5] Loan Share LimitUp, all with library_id = [4], node 1, Extend#1
      #|  [6] Library Share DueUp, 1: the row, node 1, Extend#1
      #|  [7] Loan Change Waits, all with library_id = [6], node 1, Extend#1
      #|  [8] Library Share DueUp, [7].library_id, node 1, Extend#1

    ),
  )
}

///|
/// Two of them no declaration comes to here. A total cannot be told from another total, so `TotalUp` is
/// for plans only; `GateMove` differs from `GateBirth` in its name alone.
test "each reason a row is held for has a case above" {
  let programs = [
    @check.program(plans(all)),
    @check.program(plans([libraries])),
  ]
  let whys : Array[@plan.Why] = [
    Caller,
    CallerUp,
    Mine,
    MineUp,
    NoneAnchor,
    NoneEnter,
    GoesWith,
    GoesWithOther,
    WhoKnows,
    Seen,
    Present,
    Needs,
    NeedsUp,
    Host,
    HostAsked,
    FoundByKey,
    Up,
    Sweep,
    SweepEnter,
    Read,
    ReadOf,
    ReadAnchor,
    ReadEnter,
    Total,
    TotalUp,
    GateBirth,
    GateMove,
    LimitUp,
    Numbered,
    PointedAt,
    Owner,
    Erased,
    ErasedOf,
    Removed,
    RemovedToo,
    RemovedParent,
    GivesUpKey,
    Again,
    Answered,
    AnsweredLate,
    Due,
    DueUp,
    Waits,
    SentUp,
    Received,
  ]
  let none = whys.filter(w => programs.iter().all(p => p.rows_for(w) is []))
  inspect(
    none.map(w => @debug.to_string(w)).join(", "),
    content=(
      #|TotalUp, GateMove
    ),
  )
}
