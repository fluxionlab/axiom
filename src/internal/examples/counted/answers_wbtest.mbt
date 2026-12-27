// Many answers to one request, of which each says what the ones before it say, as far as that is still there.

///|
/// One request was answered so many times, and all of them were done. Of each of them only what is alike is
/// there any more: so they are when they told apart what was somebody's, and he has left since. One more was put
/// down before he left and is done now.
async fn Yard::answered_after(
  self : Yard,
  many : Int32,
) -> (Array[Sent], String) {
  let run = async fn(sql : String) { self.watched.under.execute(sql, []) }
  let texts = async fn(sql : String) {
    self.watched.under
    .query(sql, [])
    .map(row => {
      match row.get_at(0) {
        Some(Text(text)) => text
        _ => ""
      }
    })
  }
  // Those of the time before are all earlier.
  self.now.val += 1000L
  ignore(self.does(ask_prints, self.one(self.ann), [ask_prints.f.many.to(1L)]))
  self.all_printed()
  let last = texts(
      "SELECT \"host_id\" FROM \"_Received_\" ORDER BY \"at\" DESC, \"id\" DESC LIMIT 1",
    )[0]
  for i in 1..<(many + 1) {
    let ended = if i < many {
      "\"conclusion\", \"concluded_at\""
    } else {
      "NULL, NULL"
    }
    ignore(
      run(
        "INSERT INTO \"_Received_\" (\"id\", \"cause\", \"name\", \"host_entity\", \"host_id\", \"their_key\", \"nr\", \"at\", \"by\", \"cells\", \"shape\", \"tries\", \"conclusion\", \"concluded_at\") SELECT \"id\" || '-\{i}', \"cause\", \"name\", \"host_entity\", \"host_id\", \"their_key\", \"nr\" + \{i}, \"at\" + \{i}, \"by\", \"cells\", \"shape\", 0, \{ended} FROM \"_Received_\" WHERE \"host_id\" = '\{last}' ORDER BY \"at\" LIMIT 1",
      ),
    )
  }
  let sent = self.watched.during(() => {
    ignore(self.worker.received_round(@run.Halt::new()))
  })
  let done = texts(
    "SELECT \"id\" FROM \"_Received_\" WHERE \"host_id\" = '\{last}' AND \"conclusion\" = 'done'",
  )
  (sent, "\{done.length()} are done")
}

///|
async test "an answer that comes after so many that say the same" {
  on_both(under => Yard::of_acts(under), async fn(yard) {
    takes_the_same(
      yard,
      "an answer after others that say the same",
      many => yard.answered_after(many),
      n => ["\{n + 1} are done"],
    )
  })
}
