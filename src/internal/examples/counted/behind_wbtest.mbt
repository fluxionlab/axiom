// Much was received, asked for or left over before, and one more thing is done. How many statements it takes must
// not go by how much there is already.

///|
/// What there is so many of.
#derive(Eq, @debug.Debug)
priv enum Heap {
  /// Reports that were done.
  Done
  /// Reports that were told again, and each otherwise.
  Contradicted
  /// One report that was told otherwise again and again.
  OverAndOver
  /// Reports that were refused, or that somebody has closed.
  Refused
  Closed
  /// Requests nobody has sent, or that wait for an answer, or that are not sent any more.
  Unsent
  Accepted
  Left
  /// Answers to one request, all in other words.
  Answers
  /// Timers whose moment is still to come, or that have gone off.
  Coming
  Lapsed
  /// What somebody has to look at, or has looked at.
  Troubles
  Settled
}

///|
let heaps : Array[Heap] = [
  Done,
  Contradicted,
  OverAndOver,
  Refused,
  Closed,
  Unsent,
  Accepted,
  Left,
  Answers,
  Coming,
  Lapsed,
  Troubles,
  Settled,
]

///|
/// What is done then.
#derive(Eq, @debug.Debug)
priv enum Next {
  /// A report comes, or comes once more, or once more and otherwise.
  Reports
  ReportsAgain
  ReportsOtherwise
  /// An answer comes, or comes once more, or in other words, or says the opposite.
  Answers
  AnswersAgain
  AnswersOtherwise
  AnswersOpposite
  /// A timer goes off.
  Lapses
  /// Somebody asks what is left over, has one of it done after all, or closes it.
  AsksWhatIsLeft
  TriesAgain
  Closes
  /// Somebody leaves of whom something was told.
  Leaves
  /// There is nothing to do.
  NothingReceived
  NothingDue
}

///|
let nexts : Array[Next] = [
  Reports,
  ReportsAgain,
  ReportsOtherwise,
  Answers,
  AnswersAgain,
  AnswersOtherwise,
  AnswersOpposite,
  Lapses,
  AsksWhatIsLeft,
  TriesAgain,
  Closes,
  Leaves,
  NothingReceived,
  NothingDue,
]

///|
/// An errand somebody has asked for: which it is.
async fn Yard::errand(self : Yard) -> String {
  let room = self.filled(1).0[0].id
  self.turns(turns_at_once, room, Sends)
  let rows = self.watched.under.query(
    "SELECT e.\"id\" FROM \"Errand\" e JOIN \"Item\" i ON i.\"card_id\" = e.\"card_id\" WHERE i.\"room_id\" = '\{room}'",
    [],
  )
  guard rows is [row] && row.get_at(0) is Some(Text(id)) else {
    fail("there is no errand")
  }
  id
}

///|
async fn Yard::answers(
  self : Yard,
  errand : String,
  reply : @code.Reply,
) -> @outside.Heard {
  @outside.receive(
    self.engine,
    Answered(
      process="Runner",
      by=self.door.system("another system").plan(self.cap),
      key=@outside.request_key("Runner", { entity: "Errand", id: errand, }),
      reply,
    ),
  )
}

///|
fn linked(link : String) -> @code.Reply {
  Completed({ "link": Text(link) })
}

///|
/// What all of the heap is about, where it is about one thing: a report by its number, or an errand.
priv enum About {
  Many
  Number(Int64)
  Errand(String)
}

///|
/// So many more of these come about. What is made here so that it stands as it would after long is written into
/// the tables of the kernel.
async fn Yard::heaps_up(self : Yard, heap : Heap, many : Int32) -> About {
  let run = async fn(sql : String) {
    ignore(self.watched.under.execute(sql, []))
  }
  let contradicted = async fn() {
    let number = self.filled(1).1
    for i in 0..<many {
      let nr = number + i.to_int64()
      self.hears(nr, number, 1)
      ignore(self.reports(nr, number, 1, word="other"))
    }
  }
  match heap {
    Done => {
      let number = self.filled(1).1
      for i in 0..<many {
        self.hears(number + i.to_int64(), number, 1)
      }
    }
    Contradicted => contradicted()
    OverAndOver => {
      let number = self.filled(1).1
      self.hears(number, number, 1)
      for i in 0..<many {
        ignore(self.reports(number, number, 1, word="other \{i}"))
      }
      return Number(number)
    }
    Refused | Closed => {
      contradicted()
      let ended = if heap is Closed { "closed" } else { "refused" }
      run(
        "UPDATE \"_Received_\" SET \"conclusion\" = '\{ended}', \"reason\" = 'over' WHERE \"conclusion\" = 'differs'",
      )
    }
    Unsent | Accepted | Left => {
      ignore(self.goes_way(turns_at_once, Sends, many))
      match heap {
        Accepted =>
          run(
            "UPDATE \"_Request_\" SET \"step\" = 'accepted', \"tries\" = 1, \"first_at\" = \"next_at\", \"next_at\" = \{far_off}",
          )
        Left => run("UPDATE \"_Request_\" SET \"step\" = 'left'")
        _ => ()
      }
    }
    Answers => {
      let errand = self.errand()
      for i in 0..<(many + 1) {
        ignore(self.answers(errand, linked("link \{i}")))
      }
      return Errand(errand)
    }
    Coming => ignore(self.filled(many))
    Lapsed => ignore(self.lapses(many))
    Troubles | Settled => {
      self.keys += 1
      let closed = if heap is Settled { "1" } else { "NULL" }
      for i in 0..<many {
        run(
          "INSERT INTO \"_Trouble_\" (\"kind\", \"at\", \"row_entity\", \"row_id\", \"due\", \"since\", \"closed_at\") VALUES ('content_missing', 'Runner', 'Errand', '\{self.keys}-\{i}', '', 1, \{closed})",
        )
      }
    }
  }
  Many
}

///|
/// What is sent for it, once whatever it takes beforehand is there. It is done to the very thing the heap is
/// about, or where that is none, to another.
async fn Yard::goes_on(self : Yard, next : Next, about : About) -> Array[Sent] {
  let by = self.door.system("the yard").plan(self.cap)
  let halt = @run.Halt::new()
  let told = async fn() {
    match about {
      Number(number) => number
      _ => {
        let number = self.filled(1).1
        self.hears(number, number, 1)
        number
      }
    }
  }
  let reports_once_more = async fn(word : String) {
    let number = told()
    self.watched.during(() => ignore(self.reports(number, number, 1, word~)))
  }
  // The last of what was told otherwise is the one of now.
  let told_otherwise = async fn() {
    let number = told()
    ignore(self.reports(number, number, 1, word="other"))
    let rows = self.watched.under.query(
      "SELECT \"id\" FROM \"_Received_\" WHERE \"conclusion\" = 'differs' ORDER BY \"at\" DESC, \"id\" DESC LIMIT 1",
      [],
    )
    guard rows is [row] && row.get_at(0) is Some(Text(id)) else {
      fail("nothing differs")
    }
    id
  }
  let answered = async fn(again : @code.Reply) {
    let errand = match about {
      Errand(errand) => errand
      _ => {
        let errand = self.errand()
        ignore(self.answers(errand, linked("link 0")))
        errand
      }
    }
    self.watched.during(() => ignore(self.answers(errand, again)))
  }
  match next {
    Reports => {
      let number = self.filled(1).1
      self.watched.during(() => self.hears(number, number, 1))
    }
    ReportsAgain => reports_once_more("word")
    ReportsOtherwise => reports_once_more("quite another")
    Answers => {
      let errand = self.errand()
      self.watched.during(() => {
        assert_true(self.answers(errand, linked("a link")) is Done(_))
      })
    }
    AnswersAgain => answered(linked("link 0"))
    AnswersOtherwise => answered(linked("another link"))
    AnswersOpposite => answered(Failed(code="broken", message="it fell"))
    Lapses => {
      let (sent, says) = self.lapses(1)
      assert_eq(says, "1 have lapsed")
      sent
    }
    AsksWhatIsLeft =>
      self.watched.during(() => ignore(@outside.leftovers(self.engine, by~)))
    TriesAgain => {
      let id = told_otherwise()
      self.watched.during(() => ignore(@outside.try_again(self.engine, by~, id)))
    }
    Closes => {
      let id = told_otherwise()
      self.watched.during(() => {
        @outside.close(self.engine, by~, id, why="it is seen to")
      })
    }
    Leaves => {
      let (born, number) = self.filled(1)
      self.hears(number, number, 1)
      self.watched.during(() => self.turns(turns_at_once, born[0].id, Erases))
    }
    NothingReceived =>
      self.watched.during(() => ignore(self.worker.received_round(halt)))
    NothingDue => self.watched.during(() => ignore(self.worker.due_round(halt)))
  }
}

///|
async test "however much there is already, one more thing takes the same" {
  let uneven = []
  for heap in heaps {
    on_both(Yard::of_ways, async fn(yard) {
      let first : Array[Array[Sent]] = []
      for many in [1, 20] {
        let about = yard.heaps_up(heap, many)
        for i, next in nexts {
          let sent = yard.goes_on(next, about) catch {
            error => fail("\{@debug.to_string((heap, next))}: \{error}")
          }
          if first.get(i) is Some(one) {
            if told_apart([(1, one), (many, sent)]) is Some(why) {
              uneven.push("\{@debug.to_string((heap, next))} \{why}")
            }
          } else {
            first.push(sent)
          }
        }
      }
    })
  }
  assert_true(uneven.is_empty(), msg=uneven.join("\n"))
}
