// What a turn asks for of all that the others may make is held against the whole list of it.

///|
/// What one may make and which keys it may change: few rows, few values and few keys, so that much falls together.
fn Chance::makes(self : Chance, piece : Int32) -> May {
  let out = May::new()
  let row = () => @plan.RowKey::{
    entity: if self.below(4) == 0 {
      "Shelf"
    } else {
      "Book"
    },
    id: ["1", "2", "\{FOR_ALL}\{self.below(2)}"][self.below(3)],
  }
  let key = () => {
    Place::Key("Book", self.below(2), ["a", "b", ANY][self.below(3)])
  }
  for _ in 0..<self.below(4) {
    let cells : Map[String, Holding] = Map([])
    let to : Array[@plan.Value] = [Text("1"), Text("2"), Text(ANY), Null]
    match self.below(5) {
      4 => ()
      n => cells["shelf_id"] = written(to[n])
    }
    if self.below(3) == 0 {
      cells["n"] = {
        value: Int(self.below(2).to_int64()),
        lasts: self.below(2) == 0,
      }
    }
    out.comes({
      piece,
      said: false,
      row: row(),
      cells,
      left: [cells],
      keys: Array::makei(self.below(3), _ => key()),
      ways: Array::makei(1 + self.below(2), _ => {
        if self.below(2) == 0 {
          [piece]
        } else {
          [self.below(5), piece]
        }
      }),
      by: "\{self.below(2)}",
    })
  }
  for _ in 0..<self.below(3) {
    out.does_(key(), {
      act: Rekeys,
      row: Some(row()),
      arm: if self.below(3) == 0 {
        [Remove]
      } else {
        []
      },
    })
  }
  out
}

///|
/// Each once, in the order in which it is there first.
fn[T : Eq] once(all : Array[T]) -> Array[T] {
  let out = []
  for one in all {
    if !out.contains(one) {
      out.push(one)
    }
  }
  out
}

///|
/// What is known of these rows, each once, with all the ways told for it.
fn said_of(
  found : Array[(Coming, () -> Array[Array[Int32]])],
) -> Array[(What, Array[Array[Int32]])] {
  let out : Array[(What, Array[Array[Int32]])] = []
  for one in found {
    let { row, cells, keys, .. } = one.0
    let what : What = { row, cells, keys, }
    let ways = match out.iter().find_first(x => x.0 == what) {
      Some((_, ways)) => ways
      None => {
        out.push((what, []))
        out[out.length() - 1].1
      }
    }
    for way in (one.1)() {
      if !ways.contains(way) {
        ways.push(way)
      }
    }
  }
  for one in out {
    one.1.sort()
  }
  out
}

///|
test "what is asked for of all that is made is what the whole list has of it" {
  let chance : Chance = { now: 23UL, }
  let ground : &Ground = Named::new(Some(false))
  let mut met = 0
  for trial in 0..<3000 {
    let n = 1 + chance.below(6)
    let places = Places::of(chance.turns(n))
    let lots : Array[Array[Int32]] = Array::makei(n, _ => [])
    for i in places.with_another(Array::makei(n, i => i)) {
      if chance.below(2) == 0 {
        lots[i].push(1)
      }
    }
    let standing : Turned = { numbers: { places, lots, }, told: true, }
    let place = Array::make(n, 0)
    for at, i in places.line() {
      place[i] = at
    }
    let handed = chance.makes(-1).came
    let making = Making::of(Array::makei(n, i => chance.makes(i)), apart=true)
    // Some are told anew.
    for i in 0..<n {
      if chance.below(2) == 0 {
        making.tell(i, chance.makes(i))
      }
    }
    for i in 0..<n {
      let near = making.near(standing, place, i, handed)
      let (coming, keyed) = making.found_by(standing, place, i, handed)
      let listed = Near::listed(coming, keyed)
      let at = "\{trial}, turn \{i}"
      for entity in ["Book", "Shelf"] {
        for said in [true, false] {
          assert_eq(
            near.any(entity, said~),
            listed.any(entity, said~),
            msg="\{at}: any \{entity}",
          )
        }
      }
      let asked : Array[(Which, (Coming) -> Bool)] = []
      for id in ["1", "2", ANY] {
        asked.push(
          (
            Leading("Book", "shelf_id", id),
            one => {
              one.row.entity == "Book" &&
              !(one.cells.get("shelf_id") is Some({ value: Text(to), .. }) &&
              ground.same(to, id) == Some(false))
            },
          ),
        )
        let row : @plan.RowKey = { entity: "Book", id, }
        asked.push((Of_row(row), one => one_row(ground, one.row, row)))
      }
      for name in ["a", "b", ANY] {
        let key : Place = Key("Book", 1, name)
        asked.push(
          (
            With_key(key),
            one => {
              one.row.entity == "Book" &&
              one.keys.iter().any(k => may_be_one(ground, k, key))
            },
          ),
        )
        assert_true(
          once(near.keyed(ground, key)) == once(listed.keyed(ground, key)),
          msg="\{at}: who has the key \{name}",
        )
      }
      for one in asked {
        let (which, is_it) = one
        for without in [None, Some(i)] {
          let mine = said_of(near.found(which, is_it, without?))
          met += mine.length()
          assert_true(
            mine == said_of(listed.found(which, is_it, without?)),
            msg="\{at}: what is found",
          )
        }
        let mine = near.made(which, is_it)
        let all = listed.made(which, is_it)
        assert_true(
          mine.filter(x => !x.said) == all.filter(x => !x.said),
          msg="\{at}: what is made beside it",
        )
        let what = (one : Coming) => What::{
          row: one.row,
          cells: one.cells,
          keys: one.keys,
        }
        assert_true(
          once(mine.map(x => (what(x), x.said))) ==
          once(all.map(x => (what(x), x.said))),
          msg="\{at}: what is made",
        )
      }
    }
  }
  assert_true(met > 10000)
}
