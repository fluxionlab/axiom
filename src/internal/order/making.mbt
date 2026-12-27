// What the turns of a layer may make and which keys they may change, so that each finds what concerns it. A thousand of
// them may all have made the one row that has a key: then this is one row, with a thousand ways to come about, and it is
// neither listed nor looked at for each of them.

///|
/// The rows that the turns of a layer may make, and the keys they may change, as far as it has been told what each may
/// do. Whoever does neither is nothing to the others here.
pub struct Making {
  /// In the order in which they are listed.
  priv who : Array[Int32]
  priv makes : Array[Makes?]
  /// By what is asked for. Where names do not tell rows apart there is nothing to go by, and it is left out.
  priv sorted : Sorted_by?
}

///|
/// What one of them may make, and the keys it may change.
priv struct Makes {
  came : Array[Coming]
  /// The same once it is found.
  found : Array[Coming]
  keys : Array[(Place, Taker)]
  /// Where these are, once they are sorted.
  among : Array[By]
}

///|
/// Who makes something, in the order in which they are listed, each with the place it has among all that he makes.
priv struct By {
  all : Array[(Int32, Int32)]
}

///|
fn By::find(self : By, one : (Int32, Int32)) -> Result[Int32, Int32] {
  self.all.binary_search_by(x => {
    let c = x.0.compare(one.0)
    if c == 0 {
      x.1.compare(one.1)
    } else {
      c
    }
  })
}

///|
/// The rows of which all is the same but who makes them.
priv struct Same {
  one : Coming
  by : By
}

///|
/// The same key given to the same row, or taken from it.
priv struct Taken {
  at : Place
  to : Taker
  by : By
}

///|
/// By what is asked for. Whoever makes something else than before is taken out again; that nobody is left is no harm.
priv struct Sorted_by {
  rows : Map[What, Same]
  of_entity : Map[String, Array[Same]]
  of_row : Map[@plan.RowKey, Array[Same]]
  /// By a key they are born with, and those of which that is not told.
  with_key : Map[Place, Array[Same]]
  /// By the row a column points at, as far as somebody has asked for that column, and those of which that is not told.
  leading : Map[(String, String), Map[String, Array[Same]]]
  taken : Map[Place, Array[Taken]]
}

///|
/// What is known of a row that is made.
#derive(Eq)
priv struct What {
  row : @plan.RowKey
  cells : Map[String, Holding]
  keys : Array[Place]
}

///|
impl Hash for What with fn hash_combine(self, hasher) {
  hasher.combine(self.row)
  hasher.combine(@plan.mark_of(self.cells, x => x.value))
}

///|
/// `mays`: what each may do. `apart`: whether names tell rows apart, see `Ground::told_apart`.
pub fn Making::of(mays : Array[May], apart~ : Bool = false) -> Making {
  let out : Making = {
    who: [],
    makes: Array::make(mays.length(), None),
    sorted: if apart {
      Some({
        rows: Map([]),
        of_entity: Map([]),
        of_row: Map([]),
        with_key: Map([]),
        leading: Map([]),
        taken: Map([]),
      })
    } else {
      None
    },
  }
  for i, may in mays {
    out.tell(i, may)
  }
  out
}

///|
/// From now on this is what it may do.
pub fn Making::tell(self : Making, i : Int32, may : May) -> Unit {
  let keys : Array[(Place, Taker)] = []
  for at, all in may.does {
    guard at is Key(_, _, _) else { continue }
    for d in all {
      if d.act is Rekeys {
        keys.push((at, d.takes_it()))
      }
    }
  }
  let made = may.came is [_, ..] || keys is [_, ..]
  if made != (self.makes[i] is Some(_)) {
    let at = match self.who.binary_search(i) {
      Ok(at) | Err(at) => at
    }
    if made {
      self.who.insert(at, i)
    } else {
      ignore(self.who.remove(at))
    }
  }
  if self.makes[i] is Some(before) {
    for by in before.among {
      while by.find((i, 0)) is (Ok(at) | Err(at)) &&
            at < by.all.length() &&
            by.all[at].0 == i {
        ignore(by.all.remove(at))
      }
    }
  }
  self.makes[i] = if made {
    let found = may.came.map(one => { ..one, said: true, })
    let among = match self.sorted {
      Some(sorted) => sorted.put(i, found, keys)
      None => []
    }
    Some({ came: may.came, found, keys, among, })
  } else {
    None
  }
}

///|
fn[K : Hash + Eq, V] among(all : Map[K, Array[V]], by : K, one : V) -> Unit {
  all.get_or_init(by, () => []).push(one)
}

///|
/// Where nothing is told of which row, key or group it is, all of these stand under one name.
fn name_or_any(name : String) -> String {
  if is_any(name) {
    ANY
  } else {
    name
  }
}

///|
/// The place where this one is to be looked for.
fn Place::or_any(self : Place) -> Place {
  match self {
    Key(entity, key, name) => Key(entity, key, name_or_any(name))
    at => at
  }
}

///|
/// Which row this column points at.
fn led_to(one : Coming, column : String) -> String {
  match one.cells.get(column).map(told => told.names()) {
    Some(Text(id)) => name_or_any(id)
    // Whoever asks sees himself what comes of that.
    _ => ANY
  }
}

///|
fn Sorted_by::put(
  self : Sorted_by,
  i : Int32,
  came : Array[Coming],
  keys : Array[(Place, Taker)],
) -> Array[By] {
  let out = []
  for n, one in came {
    let { row, cells, keys, .. } = one
    let same = self.rows.get_or_init({ row, cells, keys, }, () => {
      let same = { one, by: { all: [], }, }
      among(self.of_entity, row.entity, same)
      among(self.of_row, row, same)
      let at : Map[Place, Unit] = Map([])
      for key in keys {
        at[key.or_any()] = ()
      }
      for key, _ in at {
        among(self.with_key, key, same)
      }
      for by, all in self.leading {
        if by.0 == row.entity {
          among(all, led_to(one, by.1), same)
        }
      }
      same
    })
    same.by.put((i, n))
    out.push(same.by)
  }
  for n, one in keys {
    let (at, to) = one
    let all = self.taken.get_or_init(at.or_any(), () => [])
    let taken = match all.iter().find_first(t => t.to == to && t.at == at) {
      Some(taken) => taken
      None => {
        let taken = { at, to, by: { all: [], }, }
        all.push(taken)
        taken
      }
    }
    taken.by.put((i, n))
    out.push(taken.by)
  }
  out
}

///|
fn By::put(self : By, one : (Int32, Int32)) -> Unit {
  if self.find(one) is Err(at) {
    self.all.insert(at, one)
  }
}

///|
/// The rows that the others may make, those of whoever is found marked as said, and the keys that rows may have come to
/// have or left by the turn of `i`. `place`: where each has its turn as they are gone through.
pub fn Making::found_by(
  self : Making,
  standing : &Standing,
  place : Array[Int32],
  i : Int32,
  handed : Array[Coming],
) -> (Array[Coming], Array[(Place, Taker)]) {
  let coming = handed.copy()
  let keyed : Array[(Place, Taker)] = []
  for j in self.who {
    guard j != i && self.makes[j] is Some({ came, found, keys, .. }) else {
      continue
    }
    if standing.finds(i, j) {
      keyed.append(keys)
      coming.append(found)
    } else if standing.twins(i, j) {
      keyed.append(keys)
      if place[j] < place[i] {
        coming.append(found)
      }
    } else if !standing.comes_after(i, j) {
      coming.append(came)
    }
  }
  if self.makes[i] is Some({ keys, .. }) && standing.twins(i, i) {
    keyed.append(keys)
  }
  (coming, keyed)
}

///|
/// What the others may have made by the turn of one of them, and which keys may have come to be another's.
pub struct Near {
  priv of : Nearby
}

///|
priv enum Nearby {
  /// All of it.
  Listed(Array[Coming], Array[(Place, Taker)])
  /// See `Making::found_by`: what would be listed there is asked for as it is needed.
  Asked(Making, Sorted_by, &Standing, Array[Int32], Int32, Array[Coming])
}

///|
pub fn Near::listed(
  coming : Array[Coming],
  keyed : Array[(Place, Taker)],
) -> Near {
  { of: Listed(coming, keyed), }
}

///|
/// What `found_by` lists.
pub fn Making::near(
  self : Making,
  standing : &Standing,
  place : Array[Int32],
  i : Int32,
  handed : Array[Coming],
) -> Near {
  match self.sorted {
    Some(sorted) => { of: Asked(self, sorted, standing, place, i, handed), }
    None => {
      let (coming, keyed) = self.found_by(standing, place, i, handed)
      Near::listed(coming, keyed)
    }
  }
}

///|
/// Which of the rows are asked for. More may be told of than these: whoever asks holds each against what he asks for.
priv enum Which {
  Of_row(@plan.RowKey)
  With_key(Place)
  /// The entity, the column and the row it points at.
  Leading(String, String, String)
}

///|
fn Sorted_by::near(self : Sorted_by, which : Which) -> Array[Array[Same]] {
  let of = (entity : String) => [self.of_entity.get(entity).unwrap_or([])]
  match which {
    Of_row(row) => [self.of_row.get(row).unwrap_or([])]
    With_key(Key(entity, key, name) as at) =>
      if is_any(name) {
        of(entity)
      } else {
        [
          self.with_key.get(at).unwrap_or([]),
          // One of two such keys is told, and the other not: it is among the first already.
          self.with_key
          .get(Key(entity, key, ANY))
          .unwrap_or([])
          .filter(same => !same.one.keys.contains(at)),
        ]
      }
    With_key(_) => []
    Leading(entity, column, id) => {
      let all = self.leading.get_or_init((entity, column), () => {
        let out : Map[String, Array[Same]] = Map([])
        for same in self.of_entity.get(entity).unwrap_or([]) {
          among(out, led_to(same.one, column), same)
        }
        out
      })
      if is_any(id) {
        of(entity)
      } else {
        [all.get(id).unwrap_or([]), all.get(ANY).unwrap_or([])]
      }
    }
  }
}

///|
/// How one stands to another who makes something: whether it finds him, or else is made beside him. None where he is
/// nothing to it.
fn finds_made(
  standing : &Standing,
  place : Array[Int32],
  i : Int32,
  j : Int32,
) -> Bool? {
  if i == j {
    None
  } else if standing.finds(i, j) {
    Some(true)
  } else if standing.twins(i, j) {
    if place[j] < place[i] {
      Some(true)
    } else {
      None
    }
  } else if standing.comes_after(i, j) {
    None
  } else {
    Some(false)
  }
}

///|
/// Whether anybody may have made such a row whom it finds, or, with `said=false`, makes one beside it.
fn Near::any(self : Near, entity : String, said~ : Bool) -> Bool {
  match self.of {
    Listed(coming, _) =>
      coming.iter().any(c => c.said == said && c.row.entity == entity)
    Asked(_, sorted, standing, place, i, handed) =>
      handed.iter().any(c => c.said == said && c.row.entity == entity) ||
      sorted.of_entity
      .get(entity)
      .unwrap_or([])
      .iter()
      .any(same => {
        same.by.all
        .iter()
        .any(by => finds_made(standing, place, i, by.0) == Some(said))
      })
  }
}

///|
/// The rows in question that whoever it finds may have made, each once for all that is known of it, and by which ways it
/// may have come about. `without`: what has come about by its own turn is left out, for each has its turn once.
fn Near::found(
  self : Near,
  which : Which,
  is_it : (Coming) -> Bool,
  without? : Int32,
) -> Array[(Coming, () -> Array[Array[Int32]])] {
  let may = (way : Array[Int32]) => {
    !(without is Some(piece) && way.contains(piece))
  }
  match self.of {
    Listed(coming, _) =>
      coming
      .iter()
      .filter(one => one.said && is_it(one) && one.ways.iter().any(may))
      .map(one => (one, () => one.ways.filter(may)))
      .collect()
    Asked(making, sorted, standing, place, i, _) => {
      let ways_by = (by : (Int32, Int32)) => {
        match making.makes[by.0] {
          Some({ found, .. }) => found[by.1].ways
          None => []
        }
      }
      let out = []
      for all in sorted.near(which) {
        for same in all {
          guard is_it(same.one) else { continue }
          let found = (by : (Int32, Int32)) => {
            finds_made(standing, place, i, by.0) == Some(true)
          }
          guard same.by.all
            .iter()
            .find_first(by => found(by) && ways_by(by).iter().any(may))
            is Some(first) else {
            continue
          }
          let ways = () => {
            let out = []
            let mut last = -1
            let mut twice = false
            for by in same.by.all {
              if found(by) {
                // By two of its effects one may make the same.
                twice = twice || by.0 == last
                last = by.0
                for way in ways_by(by) {
                  if may(way) {
                    out.push(way)
                  }
                }
              }
            }
            if twice {
              Map::from_iter(out.iter().map(way => (way, ()))).keys().collect()
            } else {
              out
            }
          }
          out.push((first, same.one, ways))
        }
      }
      out.sort_by((x, y) => x.0.compare(y.0))
      out.map(x => (x.1, x.2))
    }
  }
}

///|
/// The rows in question that others may make, whether it finds them or not, as they are listed. Of those that it finds
/// each stands there once for all that is known of it.
fn Near::made(
  self : Near,
  which : Which,
  is_it : (Coming) -> Bool,
) -> Array[Coming] {
  match self.of {
    Listed(coming, _) => coming.filter(is_it)
    Asked(making, sorted, standing, place, i, handed) => {
      let out = []
      for all in sorted.near(which) {
        for same in all {
          guard is_it(same.one) else { continue }
          let mut has = false
          for by in same.by.all {
            guard making.makes[by.0] is Some({ came, found, .. }) else {
              continue
            }
            match finds_made(standing, place, i, by.0) {
              Some(true) =>
                if !has {
                  has = true
                  out.push((by, found[by.1]))
                }
              Some(false) => out.push((by, came[by.1]))
              None => ()
            }
          }
        }
      }
      out.sort_by((x, y) => x.0.compare(y.0))
      [..handed.filter(is_it), ..out.map(x => x.1)]
    }
  }
}

///|
/// Who may have come to have this key or lost it by its turn, each once.
fn Near::keyed(self : Near, ground : &Ground, at : Place) -> Array[Taker] {
  match self.of {
    Listed(_, keyed) =>
      keyed
      .iter()
      .filter(one => may_be_one(ground, one.0, at))
      .map(x => x.1)
      .collect()
    Asked(_, sorted, standing, _, i, _) => {
      let out = []
      let from = if at.any() {
        sorted.taken.values().collect()
      } else {
        [at, any_like(at)].map(at => sorted.taken.get(at).unwrap_or([]))
      }
      for all in from {
        for one in all {
          guard may_be_one(ground, one.at, at) else { continue }
          let finds = (by : (Int32, Int32)) => {
            by.0 != i && (standing.finds(i, by.0) || standing.twins(i, by.0))
          }
          match one.by.all.iter().find_first(finds) {
            Some(first) => out.push(((0, first.0, first.1), one.to))
            // What it does itself another one like it does as well, and is listed after what the others do.
            None =>
              if standing.twins(i, i) &&
                one.by.all.iter().find_first(by => by.0 == i) is Some(first) {
                out.push(((1, first.0, first.1), one.to))
              }
          }
        }
      }
      out.sort_by((x, y) => x.0.compare(y.0))
      out.map(x => x.1)
    }
  }
}

///|
/// Any key of its kind.
fn any_like(at : Place) -> Place {
  match at {
    Key(entity, key, _) => Key(entity, key, ANY)
    at => at
  }
}
