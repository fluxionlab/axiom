// What `land` writes beside the rows of the application: the event, whose data it had, what is to be
// sent, and what became of something received.

///|
async fn Writer::record(
  self : Writer,
  landing : Landing,
  rows : Array[Turned],
  holds : Holds,
) -> Unit raise @run.Stop {
  let event = landing.event
  self.erase(landing.erased, event.id)
  let (cause, name) = cause_words(event.cause)
  let (entity, id, state) = match event.result {
    Some((row, state)) => (Some(row.entity), Some(row.id), state)
    None => (None, None, None)
  }
  let born = rows
    .iter()
    .filter(r => r.was is None)
    .map(r => Json::array([Json::string(r.key.entity), Json::string(r.key.id)]))
    .collect()
  let _ = self.add(Event, [
    ("id", Text(event.id)),
    ("cause", Text(cause)),
    ("name", Text(name)),
    ("layers", text_of(layers_json(event.layers))),
    ("from", maybe(event.from)),
    ("received_at", Int(event.received_at)),
    ("done_at", Int(event.done_at)),
    ("payload", text_of(kept_cells(event.payload))),
    ("received", maybe(event.received)),
    ("result_entity", maybe(entity)),
    ("result_id", maybe(id)),
    ("result_state", maybe(state)),
    ("settings", text_of(kept_cells(event.settings))),
    ("fingerprint", Text(self.tables.program.fingerprint)),
    ("born", text_of(Json::array(born))),
    ("once_key", maybe(event.once_key)),
    ("payload_digest", maybe(event.payload_digest)),
  ])
  self.personal(landing, holds)
  self.request(landing.requests, event)
  if landing.concludes is Some((id, conclusion)) {
    self.concluded(id, conclusion, event.done_at)
  }
  for t in landing.troubles {
    self.note(t, event.done_at, Some(event.id))
  }
}

///|
/// Those of each kind, by their ids.
fn by_kind(owners : Array[Owner]) -> Map[String, Array[String]] {
  let out : Map[String, Array[String]] = Map([])
  for owner in owners {
    let ids = out.get_or_init(owner.kind, () => [])
    if !ids.contains(owner.id) {
      ids.push(owner.id)
    }
  }
  out
}

///|
/// Every item that is of one of them goes, also where it is somebody else's too, and nothing of theirs is
/// kept from now on.
async fn Writer::erase(
  self : Writer,
  owners : Array[Owner],
  event : String,
) -> Unit raise @run.Stop {
  for kind, ids in by_kind(owners) {
    if !self.tables.tables.iter().any(t => t.name == kind) {
      raise Broken("there is no \{kind} that could be erased")
    }
    for part in self.parts(ids, 2) {
      self.erase_part(kind, part.0, part.1)
    }
    let _ = self.add_all(
      Erasing,
      ids.map(id => {
        [("who", Text(kind)), ("id", Text(id)), ("event", Text(event))]
      }),
      or_else=" ON CONFLICT (\"who\", \"id\") DO NOTHING",
    )
  }
}

///|
/// `listed`: the ids of some of one kind, as parameters from the second on.
async fn Writer::erase_part(
  self : Writer,
  kind : String,
  listed : String,
  ids : Array[@driver.SqlValue],
) -> Unit raise @run.Stop {
  let theirs = "his.\"who\" = \{self.word(1)} AND his.\"id\" IN (\{listed})"
  let sent : Array[@driver.SqlValue] = [Text(kind), ..ids]
  let personal = @names.kernel_table(Personal)
  let told = self.query(
    "SELECT e.\"id\", e.\"received\", e.\"name\", his.\"item\" FROM \{personal} his JOIN \{@names.kernel_table(Event)} e ON (his.\"of\" = 'Event' AND e.\"id\" = his.\"of_id\") OR (his.\"of\" = 'Received' AND e.\"received\" = his.\"of_id\") WHERE \{theirs} ORDER BY e.\"id\"",
    sent,
  )
  let items : Map[(String, String?, String), Array[String]] = Map([])
  for row in told {
    let event = (
      text_in(row.get_at(0)),
      maybe_in(row.get_at(1)),
      text_in(row.get_at(2)),
    )
    let item = text_in(row.get_at(3))
    match items.get(event) {
      Some(all) => all.push(item)
      None => items[event] = [item]
    }
  }
  self.forget_once(items.iter().map(e => (e.0.0, e.0.1, e.0.2, e.1)).collect())
  // Not all that came was done and has an event.
  let received = self.query(
    "SELECT r.\"id\", r.\"name\", his.\"item\" FROM \{personal} his JOIN \{@names.kernel_table(Received)} r ON r.\"id\" = his.\"of_id\" WHERE his.\"of\" = 'Received' AND r.\"cause\" = 'Asked' AND \{theirs} ORDER BY r.\"id\", his.\"item\"",
    sent,
  )
  let reports = []
  for row in received {
    let name = text_in(row.get_at(1))
    if self.tables.in_once_key(name, [text_in(row.get_at(2))]) {
      reports.push((text_in(row.get_at(0)), name))
    }
  }
  self.forget_their_keys(reports)
  let _ = self.execute(
    "DELETE FROM \{personal} AS p WHERE EXISTS (SELECT 1 FROM \{personal} AS his WHERE \{theirs} AND his.\"of\" = p.\"of\" AND his.\"of_id\" = p.\"of_id\" AND his.\"item\" = p.\"item\")",
    sent,
  )
}

///|
/// Of each event, by its id, what it was received as, and its name, these items are to be known no more. The
/// digest of the payload is one of them too, and so is the key by which the same request is found again,
/// where one of them is part of it: whoever has a digest of a telephone number has the number. A key without
/// them stays, or the same request would be done a second time.
async fn Writer::forget_once(
  self : Writer,
  events : Array[(String, String?, String, Array[String])],
) -> Unit raise @run.Stop {
  let reports = []
  let with_key = []
  let without = []
  for one in events {
    let (id, received, name, items) = one
    if self.tables.in_once_key(name, items) {
      with_key.push(id)
      // The key a report is found by is made of the same items. Others that came with it were not done,
      // and have no event to tell whom they are about.
      if received is Some(received) {
        reports.push((received, name))
      }
    } else {
      without.push(id)
    }
  }
  self.forget_their_keys(reports)
  self.change_kernel(
    Event,
    "\"once_key\" = NULL, \"payload_digest\" = NULL",
    [],
    "id",
    with_key,
  )
  self.change_kernel(Event, "\"payload_digest\" = NULL", [], "id", without)
}

///|
/// The key of each of these reports, by its id and its name, and of all others that came with it.
async fn Writer::forget_their_keys(
  self : Writer,
  reports : Array[(String, String)],
) -> Unit raise @run.Stop {
  let by_name : Map[String, Array[String]] = Map([])
  for one in reports {
    by_name.get_or_init(one.1, () => []).push(one.0)
  }
  let received = @names.kernel_table(Received)
  let in_turn = match self.tables.dialect {
    Postgres => " ORDER BY \"id\" FOR NO KEY UPDATE"
    Sqlite => ""
  }
  for name, ids in by_name {
    for part in self.parts(ids, 2) {
      let _ = self.execute(
        "UPDATE \{received} SET \"their_key\" = NULL WHERE \"id\" IN (SELECT \"id\" FROM \{received} WHERE \"cause\" = 'Asked' AND \"name\" = \{self.word(1)} AND \"their_key\" IN (SELECT \"their_key\" FROM \{received} WHERE \"id\" IN (\{part.0}) AND \"cause\" = 'Asked')\{in_turn})",
        [Text(name), ..part.1],
      )
    }
  }
}

///|
/// Changes these rows of a table of the kernel. PostgreSQL locks them in one order, whoever does it, so that
/// two never wait for each other crosswise. `sent`: the values that stand in `sets`.
async fn Writer::change_kernel(
  self : Writer,
  table : @names.KernelTable,
  sets : String,
  sent : Array[@driver.SqlValue],
  key : String,
  ids : Array[String],
) -> Unit raise @run.Stop {
  let name = @names.kernel_table(table)
  for part in self.parts(ids, sent.length() + 1) {
    let which = match self.tables.dialect {
      Postgres =>
        "SELECT \"\{key}\" FROM \{name} WHERE \"\{key}\" IN (\{part.0}) ORDER BY \"\{key}\" FOR NO KEY UPDATE"
      Sqlite => part.0
    }
    let _ = self.execute(
      "UPDATE \{name} SET \{sets} WHERE \"\{key}\" IN (\{which})",
      [..sent, ..part.1],
    )
  }
}

///|
/// Whether one of these is part of what makes a request the same as another. Of an interaction that
/// is not declared any more nobody can tell, so it is.
fn Tables::in_once_key(
  self : Tables,
  name : String,
  items : Array[String],
) -> Bool {
  guard self.program.asks.iter().find_first(a => a.name == name) is Some(ask) else {
    return true
  }
  let by = match ask.once {
    Some(PerCaller(by)) | Some(Reported(by, ..)) => by
    None => return false
  }
  items.iter().any(i => by.iter().any(b => i == b || i.has_prefix("\{b}.")))
}

///|
async fn Writer::erased(self : Writer, owner : Owner) -> Bool raise @run.Stop {
  !self
  .query(
    "SELECT 1 FROM \{@names.kernel_table(Erasing)} WHERE \"who\" = \{self.word(1)} AND \"id\" = \{self.word(2)}",
    [Text(owner.kind), Text(owner.id)],
  )
  .is_empty()
}

///|
/// The personal data of the payload, apart from it. What was received is kept already, without
/// anybody it is of: it is kept anew with him, and what is not told to be anybody's is dropped.
/// What is of somebody who has been erased, in this dispatch or before, is not kept at all, nor what is
/// of one who is not there.
async fn Writer::personal(
  self : Writer,
  landing : Landing,
  holds : Holds,
) -> Unit raise @run.Stop {
  let personal = [..landing.personal, ..self.found_by_key(landing.event)]
  let (of, of_id) = match landing.event.received {
    Some(id) => {
      let _ = self.execute(
        "DELETE FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)}",
        [Text(id)],
      )
      ("Received", id)
    }
    None => ("Event", landing.event.id)
  }
  let gone : Map[Owner, Bool] = Map([])
  let nobody : Map[Owner, Unit] = Map([])
  for p in personal {
    if !gone.contains(p.owner) {
      if !self.is_there(p.owner, holds) {
        nobody[p.owner] = ()
      }
      gone[p.owner] = self.erased(p.owner)
    }
  }
  let dropped : Map[String, Unit] = Map([])
  for p in personal {
    if gone[p.owner] {
      dropped[p.item] = ()
    }
  }
  if !dropped.is_empty() {
    let (_, name) = cause_words(landing.event.cause)
    self.forget_once([
      (landing.event.id, landing.event.received, name, dropped.keys().collect()),
    ])
  }
  let kept_once : Map[(String, Owner), Unit] = Map([])
  let rows = []
  for p in personal {
    if dropped.contains(p.item) ||
      nobody.contains(p.owner) ||
      kept_once.contains((p.item, p.owner)) {
      continue
    }
    kept_once[(p.item, p.owner)] = ()
    rows.push([
      ("of", @driver.SqlValue::Text(of)),
      ("of_id", Text(of_id)),
      ("item", Text(p.item)),
      ("value", text_of(kept(p.value))),
      ("who", Text(p.owner.kind)),
      ("id", Text(p.owner.id)),
    ])
  }
  let _ = self.add_all(Personal, rows)
}

///|
/// What a report has brought with it of somebody who is found by a key, now that all is written: he may
/// have come with it.
async fn Writer::found_by_key(
  self : Writer,
  event : EventRow,
) -> Array[PersonalItem] raise @run.Stop {
  guard event is { cause: Asked(name), received: Some(id), .. } &&
    self.tables.program.ask(name) is Some(ask) &&
    ask.holders() is ([_, ..] as holders) &&
    self.received(id) is Some(told) else {
    return []
  }
  let out = []
  for one in holders {
    let (name, holder) = one
    guard ask.items.iter().find_first(i => i.name == name) is Some(item) &&
      told.cells.get(name) is Some(value) &&
      self.with_his_key(holder, told.cells) is Some(owner) else {
      continue
    }
    let parts = []
    ignore(without_personal(item.ty, value, name, parts, secrets=[]))
    for part in parts {
      out.push(PersonalItem::{ item: part.0, value: part.1, owner, })
    }
  }
  out
}

///|
/// Whether there is such a row. From here on nobody erases him before this is committed: who has him in
/// hand to do so is not waited for, as he might wait for this one.
async fn Writer::is_there(
  self : Writer,
  owner : Owner,
  holds : Holds,
) -> Bool raise @run.Stop {
  if (holds.row)({ entity: owner.kind, id: owner.id, }) is Some(_) {
    return true
  }
  let one = "SELECT 1 FROM \{@names.table(owner.kind)} WHERE \"id\" = \{self.word(1)}"
  guard self.tables.dialect is Postgres else {
    return !self.query(one, [Text(owner.id)]).is_empty()
  }
  if !self
    .query("\{one} FOR KEY SHARE SKIP LOCKED", [Text(owner.id)])
    .is_empty() {
    return true
  }
  if self.query(one, [Text(owner.id)]).is_empty() {
    return false
  }
  raise Again("\{owner.kind} \{owner.id} is held by another")
}

///|
/// Each row comes into the state anew, so what was sent for an earlier time is past.
async fn Writer::request(
  self : Writer,
  requests : Array[Request],
  event : EventRow,
) -> Unit raise @run.Stop {
  // Nobody would find it here when he is erased. Whoever sends reads it from the row.
  for request in requests {
    guard self.tables.program.processes
      .iter()
      .find_first(p => p.name == request.process)
      is Some(process) else {
      continue
    }
    for sent in process.sends {
      if request.content.contains(sent.name) && self.tables.hidden.sent(sent) {
        raise Broken(
          "a request of \{process.name} would keep \{sent.name}, which is personal data or a secret",
        )
      }
    }
  }
  let _ = self.add_all(
    Request,
    requests.map(request => {
      [
        ("process", Text(request.process)),
        ("host_entity", Text(request.host.entity)),
        ("host_id", Text(request.host.id)),
        ("entry", Int(request.entry.to_int64())),
        ("event", Text(event.id)),
        ("content", text_of(kept_cells(request.content))),
        ("shape", text_of(shape_of(self.tables.sent_items(request.process)))),
        ("step", Text("to_send")),
        ("tries", Int(0L)),
        ("next_at", Int(event.done_at)),
        ("fence", Int(0L)),
      ]
    }),
    or_else=" ON CONFLICT (\"process\", \"host_entity\", \"host_id\") DO UPDATE SET \"entry\" = excluded.\"entry\", \"event\" = excluded.\"event\", \"content\" = excluded.\"content\", \"shape\" = excluded.\"shape\", \"step\" = excluded.\"step\", \"tries\" = 0, \"first_at\" = NULL, \"next_at\" = excluded.\"next_at\", \"holder\" = NULL, \"until\" = NULL, \"fence\" = \{@names.kernel_table(Request)}.\"fence\" + 1, \"fault\" = NULL",
  )
}

///|
/// The word for it, what is said with it, and the status of a refusal.
fn Conclusion::words(self : Conclusion) -> (String, String?, @driver.SqlValue) {
  match self {
    Done => ("done", None, Null)
    Refused(why) => ("refused", Some(why.code), Int(why.status.to_int64()))
    GaveUp => ("gave_up", None, Null)
    Differs => ("differs", None, Null)
    Closed(why) => ("closed", Some(why), Null)
  }
}

///|
/// The three columns of a conclusion.
fn conclusion_in(
  word : @driver.SqlValue?,
  reason : @driver.SqlValue?,
  status : @driver.SqlValue?,
) -> Conclusion? raise @run.Stop {
  match (word, reason, status) {
    (Some(Null), _, _) => None
    (Some(Text("done")), _, _) => Some(Done)
    (Some(Text("refused")), Some(Text(code)), Some(Int(status))) =>
      Some(Refused({ code, status: status.to_int(), }))
    (Some(Text("gave_up")), _, _) => Some(GaveUp)
    (Some(Text("differs")), _, _) => Some(Differs)
    (Some(Text("closed")), Some(Text(why)), _) => Some(Closed(why))
    _ => raise not_as_kept()
  }
}

///|
/// `note`. The event is the one in which it was found, if it was in one.
async fn Writer::note(
  self : Writer,
  trouble : Trouble,
  at : Int64,
  event : String?,
) -> Unit raise @run.Stop {
  let (entity, id) = trouble.row_words()
  let _ = self.add(
    Trouble,
    [
      ("kind", Text(trouble.kind)),
      ("at", Text(trouble.at)),
      ("row_entity", Text(entity)),
      ("row_id", Text(id)),
      ("due", Text(trouble.due_words())),
      ("since", Int(at)),
      ("event", maybe(event)),
    ],
    or_else=" ON CONFLICT (\"kind\", \"at\", \"row_entity\", \"row_id\", \"due\") DO UPDATE SET \"since\" = excluded.\"since\", \"event\" = excluded.\"event\", \"closed_at\" = NULL, \"why\" = NULL WHERE \{@names.kernel_table(Trouble)}.\"closed_at\" IS NOT NULL",
  )
}

///|
fn Trouble::row_words(self : Trouble) -> (String, String) {
  match self.row {
    Some(row) => (row.entity, row.id)
    None => ("", "")
  }
}

///|
fn Trouble::due_words(self : Trouble) -> String {
  match self.due {
    Some(at) => at.to_string()
    None => ""
  }
}

///|
async fn Writer::troubles(
  self : Writer,
  kind : String,
) -> Array[Trouble] raise @run.Stop {
  let rows = self.query(
    "SELECT \"at\", \"row_entity\", \"row_id\", \"due\" FROM \{@names.kernel_table(Trouble)} WHERE \"kind\" = \{self.word(1)} AND \"closed_at\" IS NULL ORDER BY \"since\", \"at\", \"row_entity\", \"row_id\", \"due\"",
    [Text(kind)],
  )
  let out = []
  for row in rows {
    guard row.values is [Text(at), Text(entity), Text(id), Text(due)] else {
      raise not_as_kept()
    }
    out.push(Trouble::{
      kind,
      at,
      row: if entity == "" {
        None
      } else {
        Some({ entity, id, })
      },
      due: if due == "" {
        None
      } else {
        Some(@string.parse_int64(due) catch { _ => raise not_as_kept() })
      },
    })
  }
  out
}

///|
async fn Writer::settle(
  self : Writer,
  trouble : Trouble,
  why : String?,
  at : Int64,
) -> Unit raise @run.Stop {
  let (entity, id) = trouble.row_words()
  let _ = self.execute(
    "UPDATE \{@names.kernel_table(Trouble)} SET \"closed_at\" = \{self.whole(1)}, \"why\" = \{self.word(2)} WHERE \"kind\" = \{self.word(3)} AND \"at\" = \{self.word(4)} AND \"row_entity\" = \{self.word(5)} AND \"row_id\" = \{self.word(6)} AND \"due\" = \{self.word(7)} AND \"closed_at\" IS NULL",
    [
      Int(at),
      maybe(why),
      Text(trouble.kind),
      Text(trouble.at),
      Text(entity),
      Text(id),
      Text(trouble.due_words()),
    ],
  )
}

///|
/// `conclude`. Done or closed it stays so; whoever comes second has done his work for nothing.
async fn Writer::concluded(
  self : Writer,
  id : String,
  conclusion : Conclusion,
  at : Int64,
) -> Unit raise @run.Stop {
  let (word, reason, status) = conclusion.words()
  let done = self.execute(
    "UPDATE \{@names.kernel_table(Received)} SET \"conclusion\" = \{self.word(1)}, \"reason\" = \{self.word(2)}, \"status\" = \{self.whole(3)}, \"concluded_at\" = \{self.whole(4)} WHERE \"id\" = \{self.word(5)} AND (\"conclusion\" IS NULL OR \"conclusion\" NOT IN ('done', 'closed'))",
    [Text(word), maybe(reason), status, Int(at), Text(id)],
  )
  if done != 1L {
    raise Again("what was received is concluded already")
  }
  let personal = @names.kernel_table(Personal)
  match conclusion {
    Done => {
      let _ = self.execute(
        "DELETE FROM \{personal} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)} AND \"who\" = ''",
        [Text(id)],
      )
    }
    // Nothing came of it, so nobody needs what is in it, whosever it is. Whose it was stays: the key it
    // came with may be made of the same, and goes when he is erased.
    GaveUp | Closed(_) => {
      self.tell_given_up(id)
      let _ = self.execute(
        "DELETE FROM \{personal} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)} AND \"who\" = ''",
        [Text(id)],
      )
      let _ = self.execute(
        "UPDATE \{personal} SET \"value\" = \{self.word(1)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(2)}",
        [text_of(kept(Gone)), Text(id)],
      )
    }
    Refused(_) | Differs => ()
  }
}

///|
/// Puts it down in the shape which items lose their content now. If somebody has it done after all, it
/// is told that they are missing, and they are not taken for those of somebody who was erased.
async fn Writer::tell_given_up(
  self : Writer,
  id : String,
) -> Unit raise @run.Stop {
  let received = @names.kernel_table(Received)
  let items = self.ids(
    "SELECT DISTINCT \"item\" FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"of_id\" = \{self.word(1)}",
    [Text(id)],
  )
  if items.is_empty() {
    return
  }
  let rows = self.query(
    "SELECT \"shape\" FROM \{received} WHERE \"id\" = \{self.word(1)}",
    [Text(id)],
  )
  guard rows is [row] && json_in(row.get_at(0)) is Object(shape) else {
    raise not_as_kept()
  }
  for item in items {
    shape[item_of(item)] = given_up
  }
  let _ = self.execute(
    "UPDATE \{received} SET \"shape\" = \{self.word(1)} WHERE \"id\" = \{self.word(2)}",
    [text_of(Json::object(shape)), Text(id)],
  )
}

///|
/// The rows with something of one of them, in the order of rows.
async fn Writer::rows_of(
  self : Writer,
  owners : Array[Owner],
) -> Array[(@plan.RowKey, Array[String])] raise @run.Stop {
  let of_kind = by_kind(owners)
  for kind, _ in of_kind {
    let _ = self.tables.table(kind)
    if !self.tables.program.has_people(kind) {
      raise Broken("nothing is ever of a \{kind}: there is nobody to erase")
    }
  }
  let found : Map[@plan.RowKey, Array[String]] = Map([])
  for e in self.tables.program.entities {
    for c in e.columns {
      // A computed column follows from the rows it is computed from.
      if c.how is Derived {
        continue
      }
      for whose in c.owners {
        guard !whose.shared && of_kind.get(whose.to) is Some(theirs) else {
          continue
        }
        let mut from = "\{@names.table(e.name)} t0"
        for i, hop in whose.path.hops {
          from += " JOIN \{@names.table(hop.to)} t\{i + 1} ON t\{i + 1}.\"id\" = t\{i}.\{@names.column(hop.via)}"
        }
        let ids = []
        for part in self.parts(theirs, 1) {
          ids.append(
            self.ids(
              "SELECT t0.\"id\" FROM \{from} WHERE t\{whose.path.hops.length()}.\{@names.column(whose.path.column)} IN (\{part.0}) AND t0.\{@names.column(c.name)} IS NOT NULL",
              part.1,
            ),
          )
        }
        for id in ids {
          let key : @plan.RowKey = { entity: e.name, id, }
          match found.get(key) {
            Some(columns) =>
              if !columns.contains(c.name) {
                columns.push(c.name)
              }
            None => found[key] = [c.name]
          }
        }
      }
    }
  }
  let out = found.to_array()
  out.sort_by((a, b) => if a.0.before(b.0) { -1 } else { 1 })
  out
}

///|
async fn Writer::draw_numbers(
  self : Writer,
  of : Array[Count],
  many : Array[Int32],
) -> Array[Int64] raise @run.Stop {
  let number = @names.kernel_table(Number)
  let names = []
  for one in of {
    names.push(self.group(one.entity, one.column, one.within))
  }
  // Whoever else counts in several groups takes them in this order as well.
  let order = Array::makei(of.length(), i => i)
  order.sort_by((a, b) => {
    (of[a].entity, of[a].column, names[a]).compare(
      (of[b].entity, of[b].column, names[b]),
    )
  })
  let last : Map[(String, String, String), Int64] = Map([])
  for some in order.chunks(at_once) {
    let sent : Array[@driver.SqlValue] = []
    let rows = some.map(i => {
      sent.append([
        Text(of[i].entity),
        Text(of[i].column),
        Text(names[i]),
        Int(many[i].to_int64()),
      ])
      let n = sent.length()
      "(\{self.word(n - 3)}, \{self.word(n - 2)}, \{self.word(n - 1)}, \{self.whole(n)})"
    })
    for
      row in self.query(
        "INSERT INTO \{number} (\"entity\", \"column\", \"within\", \"last\") VALUES \{rows.join(", ")} ON CONFLICT (\"entity\", \"column\", \"within\") DO UPDATE SET \"last\" = \{number}.\"last\" + excluded.\"last\" RETURNING \"entity\", \"column\", \"within\", \"last\"",
        sent,
      ) {
      guard (row.get_at(0), row.get_at(1), row.get_at(2), row.get_at(3))
        is (Some(Text(e)), Some(Text(c)), Some(Text(w)), Some(Int(n))) else {
        raise Broken("a number that is none")
      }
      last[(e, c, w)] = n
    }
  }
  let out = []
  // These groups are counted from now on. Rows may be there from a time when they were not, or when they
  // were counted by other columns.
  let new = []
  for i, one in of {
    guard last.get((one.entity, one.column, names[i])) is Some(n) else {
      raise Broken("no number of \{one.entity}.\{one.column}")
    }
    let first = n - many[i].to_int64() + 1L
    if first == 1L {
      new.push(i)
    }
    out.push(first)
  }
  let higher = []
  for i, highest in self.highest(new.map(i => of[i])) {
    guard highest is Some(highest) else { continue }
    let at = new[i]
    if highest > 9223372036854775807L - many[at].to_int64() {
      raise Broken(
        "there is no number after the last of \{of[at].entity}.\{of[at].column}",
      )
    }
    out[at] = highest + 1L
    higher.push(at)
  }
  if higher is [_, ..] {
    self.count_from(
      higher.map(i => of[i]),
      higher.map(i => out[i] + many[i].to_int64() - 1L),
    )
  }
  out
}

///|
async fn Writer::count_from(
  self : Writer,
  of : Array[Count],
  last : Array[Int64],
) -> Unit raise @run.Stop {
  let all = []
  for i, one in of {
    all.push(
      (
        one.entity,
        one.column,
        self.group(one.entity, one.column, one.within),
        last[i],
      ),
    )
  }
  all.sort()
  for some in all.chunks(at_once) {
    let sent : Array[@driver.SqlValue] = []
    let rows = some.map(one => {
      sent.append([Text(one.0), Text(one.1), Text(one.2), Int(one.3)])
      let n = sent.length()
      "(\{self.word(n - 3)}, \{self.word(n - 2)}, \{self.word(n - 1)}, \{self.whole(n)})"
    })
    ignore(
      self.execute(
        "INSERT INTO \{@names.kernel_table(Number)} (\"entity\", \"column\", \"within\", \"last\") VALUES \{rows.join(", ")} ON CONFLICT (\"entity\", \"column\", \"within\") DO UPDATE SET \"last\" = excluded.\"last\"",
        sent,
      ),
    )
  }
}

///|
/// The highest number a row of each group has, where that is one at all.
async fn Writer::highest(
  self : Writer,
  of : Array[Count],
) -> Array[Int64?] raise @run.Stop {
  let out : Array[Int64?] = of.map(_ => None)
  // By one statement: those of one column, with a value in the same columns of the group.
  let alike : Map[(String, String, Array[Bool]), Array[Int32]] = Map([])
  for i, one in of {
    let has = []
    for name in self.counted_by(one.entity, one.column) {
      guard one.within.get(name) is Some(v) else {
        raise Broken(
          "the group of \{one.entity}.\{one.column} comes without \{name}",
        )
      }
      has.push(!(v is (Null | Gone)))
    }
    alike.get_or_init((one.entity, one.column, has), () => []).push(i)
  }
  for at, all in alike {
    let (entity, column, has) = at
    let table = self.tables.table(entity)
    let same = []
    let columns = []
    for i, name in self.counted_by(entity, column) {
      guard table.column(name) is Some(c) else {
        raise Broken("\{entity} has no column \{name}")
      }
      if has[i] {
        same.push("t.\{@names.column(name)} = k.\"c\{columns.length()}\"")
        columns.push(c)
      } else {
        same.push("t.\{@names.column(name)} IS NULL")
      }
    }
    let where_ = if same.is_empty() {
      ""
    } else {
      " WHERE \{same.join(" AND ")}"
    }
    let names = ["\"_nth\"", ..columns.mapi((i, _) => "\"c\{i}\"")]
    for some in all.chunks(at_once) {
      let sent : Array[@driver.SqlValue] = []
      let asked = []
      for i in some {
        let one = ["\{i}"]
        for c in columns {
          sent.push(self.tables.bind(c.ty, of[i].within[c.name]))
          one.push(self.tables.parameter(c.ty, sent.length()))
        }
        asked.push("(\{one.join(", ")})")
      }
      for
        row in self.query(
          "WITH k(\{names.join(", ")}) AS (VALUES \{asked.join(", ")}) SELECT k.\"_nth\", (SELECT MAX(t.\{@names.column(column)}) FROM \{@names.table(entity)} t\{where_}) AS \"highest\" FROM k",
          sent,
        ) {
        if row.get("highest") is Some(Int(n)) && n >= 1L {
          out[nth(row)] = Some(n)
        }
      }
    }
  }
  out
}

///|
/// The columns that make its group.
fn Writer::counted_by(
  self : Writer,
  entity : String,
  column : String,
) -> Array[String] raise @run.Stop {
  guard self.tables.program.limits_of(entity) is Some(l) &&
    l.sequences.iter().find_first(s => s.0 == column) is Some((_, columns)) else {
    raise Broken("\{entity}.\{column} is not counted")
  }
  columns
}

///|
/// The rows of a group are told by a digest, as there may be personal data among what makes it.
fn Writer::group(
  self : Writer,
  entity : String,
  column : String,
  within : @plan.Cells,
) -> String raise @run.Stop {
  let out = []
  for c in self.counted_by(entity, column) {
    guard within.get(c) is Some(v) else {
      raise Broken("the group of \{entity}.\{column} comes without \{c}")
    }
    out.push(kept(v))
  }
  @digest.sha256_hex(@text.json_text(Json::array(out)))
}

///|
/// Rows a test puts there have their numbers already: the count goes on after them.
async fn Writer::count_on(
  self : Writer,
  rows : Array[Turned],
) -> Unit raise @run.Stop {
  let number = @names.kernel_table(Number)
  for r in rows {
    guard r.now is Some(now) &&
      self.tables.program.limits_of(r.key.entity) is Some(l) else {
      continue
    }
    for one in l.sequences {
      guard now.get(one.0) is Some(Int(n)) else { continue }
      let _ = self.execute(
        "INSERT INTO \{number} (\"entity\", \"column\", \"within\", \"last\") VALUES (\{self.word(1)}, \{self.word(2)}, \{self.word(3)}, \{self.whole(4)}) ON CONFLICT (\"entity\", \"column\", \"within\") DO UPDATE SET \"last\" = CASE WHEN \{number}.\"last\" < excluded.\"last\" THEN excluded.\"last\" ELSE \{number}.\"last\" END",
        [
          Text(r.key.entity),
          Text(one.0),
          Text(self.group(r.key.entity, one.0, now)),
          Int(n),
        ],
      )
    }
  }
}

///|
/// Whether a row of this entity is somebody personal data can be of.
fn @plan.Program::has_people(self : @plan.Program, entity : String) -> Bool {
  let his = (owners : Array[@plan.OwnerPlan]) => {
    owners.iter().any(o => o.to == entity)
  }
  self.entities
  .iter()
  .any(e => {
    e.columns
    .iter()
    .any(c => {
      his(c.owners) ||
      (
        e.name == entity &&
        c.how is State(plan) &&
        plan.said_erases &&
        !plan.erases.is_empty()
      )
    })
  }) ||
  self.asks
  .iter()
  .any(a => {
    a.items
    .iter()
    .any(i => his(i.owners) || (i.holder is Some(h) && h.to == entity))
  }) ||
  self.processes.iter().any(p => p.receipt.iter().any(i => his(i.owners)))
}

///|
/// `of_nobody_yet`.
async fn Writer::of_nobody_yet(
  self : Writer,
) -> Map[String, Array[String]] raise @run.Stop {
  let out : Map[String, Array[String]] = Map([])
  let rows = self.query(
    "SELECT DISTINCT \"of_id\", \"item\" FROM \{@names.kernel_table(Personal)} WHERE \"of\" = 'Received' AND \"who\" = '' ORDER BY \"of_id\", \"item\"",
    [],
  )
  for row in rows {
    let id = text_in(row.get_at(0))
    let item = text_in(row.get_at(1))
    match out.get(id) {
      Some(all) => all.push(item)
      None => out[id] = [item]
    }
  }
  out
}
