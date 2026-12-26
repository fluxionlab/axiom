// What `land` writes beside the rows of the application: the event, whose data it had, what is to be
// sent, and what became of something received.

///|
/// The record of what has changed, a line for each row: which rules did it, the event that changed
/// the row before, and each column before and after; of a new row one value, and two where it was born
/// with another than it ended with. Of personal data and secrets only that they
/// changed. Computed columns are not in it, as they follow from the rest.
fn changes_json(
  rows : Array[Turned],
  standing : Map[@plan.RowKey, (Int64, String)],
  births : Map[@plan.RowKey, @plan.Cells],
) -> Json raise @run.Stop {
  let out = []
  for r in rows {
    if !r.own_change() && r.was is Some(_) && r.now is Some(_) {
      continue
    }
    let line : Map[String, Json] = {
      "what": Json::string(
        match (r.was, r.now) {
          (None, _) => "born"
          (_, None) => "removed"
          _ => "changed"
        },
      ),
      "entity": Json::string(r.key.entity),
      "id": Json::string(r.key.id),
      "by": Json::array(
        r.by.map(o => {
          Json::array([
            Json::string(o.rule),
            @text.json_of_int(o.arm.to_int64()),
          ])
        }),
      ),
    }
    if standing.get(r.key) is Some((_, event)) {
      line["before"] = Json::string(event)
    }
    let columns : Map[String, Json] = Map([])
    for c in r.changed {
      if c.computed {
        continue
      }
      columns[c.name] = if c.ty.personal() ||
        c.ty.personal_inside() ||
        c.ty.secret() {
        Json::boolean(true)
      } else {
        let both = []
        // Of a new row the value it was born with, where that is another.
        let was = if r.was is None &&
          r.now is Some(now) &&
          births.get(r.key) is Some(birth) &&
          birth.get(c.name) is Some(first) &&
          !same(c.ty, first, now[c.name]) {
          Some(birth)
        } else {
          r.was
        }
        for cells in [was, r.now] {
          if cells is Some(cells) {
            both.push(kept(cells[c.name]))
          }
        }
        Json::array(both)
      }
    }
    line["columns"] = Json::object(columns)
    out.push(Json::object(line))
  }
  Json::array(out)
}

///|
async fn Writer::record(
  self : Writer,
  landing : Landing,
  rows : Array[Turned],
  standing : Map[@plan.RowKey, (Int64, String)],
  holds : Holds,
) -> Unit raise @run.Stop {
  let event = landing.event
  for owner in landing.erased {
    self.erase(owner, event.id)
  }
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
    ("changes", text_of(changes_json(rows, standing, landing.births))),
    ("once_key", maybe(event.once_key)),
    ("payload_digest", maybe(event.payload_digest)),
  ])
  self.personal(landing, holds)
  for some in landing.requests.chunks(200) {
    self.request(some.to_owned(), event)
  }
  if landing.concludes is Some((id, conclusion)) {
    self.concluded(id, conclusion, event.done_at)
  }
  for t in landing.troubles {
    self.note(t, event.done_at, Some(event.id))
  }
}

///|
/// Every item that is his goes, also where it is somebody else's too, and nothing of his is kept
/// from now on.
async fn Writer::erase(
  self : Writer,
  owner : Owner,
  event : String,
) -> Unit raise @run.Stop {
  if !self.tables.tables.iter().any(t => t.name == owner.kind) {
    raise Broken("there is no \{owner.kind} that could be erased")
  }
  let personal = @names.kernel_table(Personal)
  let told = self.query(
    "SELECT e.\"id\", e.\"received\", e.\"name\", his.\"item\" FROM \{personal} his JOIN \{@names.kernel_table(Event)} e ON (his.\"of\" = 'Event' AND e.\"id\" = his.\"of_id\") OR (his.\"of\" = 'Received' AND e.\"received\" = his.\"of_id\") WHERE his.\"who\" = \{self.word(1)} AND his.\"id\" = \{self.word(2)} ORDER BY e.\"id\"",
    [Text(owner.kind), Text(owner.id)],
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
  for event, items in items {
    self.forget_once(event.0, event.1, event.2, items)
  }
  // Not all that came was done and has an event.
  let received = self.query(
    "SELECT r.\"id\", r.\"name\", his.\"item\" FROM \{personal} his JOIN \{@names.kernel_table(Received)} r ON r.\"id\" = his.\"of_id\" WHERE his.\"of\" = 'Received' AND r.\"cause\" = 'Asked' AND his.\"who\" = \{self.word(1)} AND his.\"id\" = \{self.word(2)} ORDER BY r.\"id\", his.\"item\"",
    [Text(owner.kind), Text(owner.id)],
  )
  for row in received {
    let name = text_in(row.get_at(1))
    if self.tables.in_once_key(name, [text_in(row.get_at(2))]) {
      self.forget_their_key(text_in(row.get_at(0)), name)
    }
  }
  let _ = self.execute(
    "DELETE FROM \{personal} AS p WHERE EXISTS (SELECT 1 FROM \{personal} AS his WHERE his.\"who\" = \{self.word(1)} AND his.\"id\" = \{self.word(2)} AND his.\"of\" = p.\"of\" AND his.\"of_id\" = p.\"of_id\" AND his.\"item\" = p.\"item\")",
    [Text(owner.kind), Text(owner.id)],
  )
  let _ = self.add(
    Erasing,
    [("who", Text(owner.kind)), ("id", Text(owner.id)), ("event", Text(event))],
    or_else=" ON CONFLICT (\"who\", \"id\") DO NOTHING",
  )
}

///|
/// Of an event these items are to be known no more. The digest of the payload is one of them too, and
/// so is the key by which the same request is found again, where one of them is part of it: whoever
/// has a digest of a telephone number has the number. A key without them stays, or the same request
/// would be done a second time.
async fn Writer::forget_once(
  self : Writer,
  event : String,
  received : String?,
  name : String,
  items : Array[String],
) -> Unit raise @run.Stop {
  let in_key = self.tables.in_once_key(name, items)
  // The key a report is found by is made of the same items. Others that came with it were not done,
  // and have no event to tell whom they are about.
  if in_key && received is Some(id) {
    self.forget_their_key(id, name)
  }
  let key = if in_key { "\"once_key\" = NULL, " } else { "" }
  let _ = self.execute(
    "UPDATE \{@names.kernel_table(Event)} SET \{key}\"payload_digest\" = NULL WHERE \"id\" = \{self.word(1)}",
    [Text(event)],
  )
}

///|
/// The key of this report, and of all others that came with it.
async fn Writer::forget_their_key(
  self : Writer,
  id : String,
  name : String,
) -> Unit raise @run.Stop {
  let _ = self.execute(
    "UPDATE \{@names.kernel_table(Received)} SET \"their_key\" = NULL WHERE \"cause\" = 'Asked' AND \"name\" = \{self.word(1)} AND \"their_key\" = (SELECT \"their_key\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.word(2)} AND \"cause\" = 'Asked')",
    [Text(name), Text(id)],
  )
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
    self.forget_once(
      landing.event.id,
      landing.event.received,
      name,
      dropped.keys().collect(),
    )
  }
  let kept_once : Map[(String, Owner), Unit] = Map([])
  for p in personal {
    if dropped.contains(p.item) ||
      nobody.contains(p.owner) ||
      kept_once.contains((p.item, p.owner)) {
      continue
    }
    kept_once[(p.item, p.owner)] = ()
    let _ = self.add(Personal, [
      ("of", Text(of)),
      ("of_id", Text(of_id)),
      ("item", Text(p.item)),
      ("value", text_of(kept(p.value))),
      ("who", Text(p.owner.kind)),
      ("id", Text(p.owner.id)),
    ])
  }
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
      if request.content.contains(sent.name) &&
        (
          sent.ty.personal() ||
          sent.ty.personal_inside() ||
          sent.ty.holds_personal() ||
          sent.ty.secret()
        ) {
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
/// The rows with something of his, in the order of rows.
async fn Writer::rows_of(
  self : Writer,
  owner : Owner,
) -> Array[(@plan.RowKey, Array[String])] raise @run.Stop {
  let _ = self.tables.table(owner.kind)
  if !self.tables.program.has_people(owner.kind) {
    raise Broken("nothing is ever of a \{owner.kind}: there is nobody to erase")
  }
  let found : Map[@plan.RowKey, Array[String]] = Map([])
  for e in self.tables.program.entities {
    for c in e.columns {
      // A computed column follows from the rows it is computed from.
      if c.how is Derived {
        continue
      }
      for whose in c.owners {
        if whose.shared || whose.to != owner.kind {
          continue
        }
        let mut from = "\{@names.table(e.name)} t0"
        for i, hop in whose.path.hops {
          from += " JOIN \{@names.table(hop.to)} t\{i + 1} ON t\{i + 1}.\"id\" = t\{i}.\{@names.column(hop.via)}"
        }
        let ids = self.ids(
          "SELECT t0.\"id\" FROM \{from} WHERE t\{whose.path.hops.length()}.\{@names.column(whose.path.column)} = \{self.word(1)} AND t0.\{@names.column(c.name)} IS NOT NULL",
          [Text(owner.id)],
        )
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
async fn Writer::next_number(
  self : Writer,
  entity : String,
  column : String,
  within : @plan.Cells,
) -> Int64 raise @run.Stop {
  let number = @names.kernel_table(Number)
  let found = self.query(
    "INSERT INTO \{number} (\"entity\", \"column\", \"within\", \"last\") VALUES (\{self.word(1)}, \{self.word(2)}, \{self.word(3)}, 1) ON CONFLICT (\"entity\", \"column\", \"within\") DO UPDATE SET \"last\" = \{number}.\"last\" + 1 RETURNING \"last\"",
    [Text(entity), Text(column), Text(self.group(entity, column, within))],
  )
  guard found is [row] && row.get_at(0) is Some(Int(n)) else {
    raise Broken("no number of \{entity}.\{column}")
  }
  // The group is counted from now on. Rows may be there from a time when it was not, or when it was
  // counted by other columns.
  if n != 1L {
    return n
  }
  guard self.highest(entity, column, within) is Some(highest) else { return n }
  if highest == 9223372036854775807L {
    raise Broken("there is no number after the last of \{entity}.\{column}")
  }
  let _ = self.execute(
    "UPDATE \{number} SET \"last\" = \{self.whole(4)} WHERE \"entity\" = \{self.word(1)} AND \"column\" = \{self.word(2)} AND \"within\" = \{self.word(3)}",
    [
      Text(entity),
      Text(column),
      Text(self.group(entity, column, within)),
      Int(highest + 1L),
    ],
  )
  highest + 1L
}

///|
/// The highest number a row of this group has, where that is one at all.
async fn Writer::highest(
  self : Writer,
  entity : String,
  column : String,
  within : @plan.Cells,
) -> Int64? raise @run.Stop {
  let table = self.tables.table(entity)
  let same = []
  let sent = []
  for name in self.counted_by(entity, column) {
    guard table.column(name) is Some(c) && within.get(name) is Some(v) else {
      raise Broken("the group of \{entity}.\{column} comes without \{name}")
    }
    if v is (Null | Gone) {
      same.push("\{@names.column(name)} IS NULL")
    } else {
      sent.push(self.tables.bind(c.ty, v))
      same.push(
        "\{@names.column(name)} = \{self.tables.parameter(c.ty, sent.length())}",
      )
    }
  }
  let where_ = if same.is_empty() { "" } else { " WHERE \{same.join(" AND ")}" }
  let rows = self.query(
    "SELECT MAX(\{@names.column(column)}) FROM \{@names.table(entity)}\{where_}",
    sent,
  )
  match rows {
    [row] if row.get_at(0) is Some(Int(n)) && n >= 1L => Some(n)
    _ => None
  }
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
