///|
priv struct Yard {
  engine : @engine.Engine
  told : Told
  cap : @kernel.Cap
  by : @m.By[@m.System]
  door : @m.Door
}

///|
async fn Yard::open(
  under : &@driver.DatabaseDriver,
  module_ : @m.Module,
  in_test~ : Bool = false,
) -> Yard {
  // The program is made of anything; whether it may be opened is told by the check alone.
  let found = found_in(module_)
  if !found.is_empty() {
    fail("it is never opened: \{found.join("; ")}")
  }
  let cap = @kernel.Cap::mint()
  let told = Told::over(under)
  let now = Ref(1_750_000_000_000L)
  let env = @run.Env::new(
    cap,
    told,
    @check.program([module_.plan(cap)]),
    clock=() => {
      now.val += 1L
      now.val
    },
    blobs=None,
    settings=Map([]),
    digest_keys=Map([]),
    in_test~,
  )
  let engine = @engine.Engine::open(
    env,
    module_.codes(cap),
    post_commit=[],
    take_back=false,
    connection_within=120_000,
    table=@meet.judged(env.program).table,
  )
  let door = @m.Door::new(cap)
  { engine, told, cap, by: door.system("the clerk"), door, }
}

///|
async fn[I, S] Yard::does(
  self : Yard,
  what : @m.Interaction[I, S, @m.System],
  cells : Array[@m.Cell[@m.Plain, @m.Plain, I]],
) -> @run.Outcome {
  self.does_as(self.by, what, cells)
}

///|
async fn[I, S, U] Yard::does_as(
  self : Yard,
  by : @m.By[U],
  what : @m.Interaction[I, S, U],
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
/// The ids of the rows it begins with, by their entity.
type Ids = Map[String, Array[String]]

///|
fn ids_of(outcome : @run.Outcome) -> Ids {
  let ids : Ids = Map([])
  for row in outcome.born {
    ids.get_or_init(row.entity, () => []).push(row.id)
  }
  ids
}

///|
fn[E] id(ids : Ids, of : String, n~ : Int32 = 0) -> @m.Id[E] {
  @m.Id::parse(ids[of][n])
}

///|
/// One who does something, `looks`, and two others who come in between. Each time it is about rows of its own.
priv struct Scene {
  name : String
  lays : async (Yard) -> Ids
  looks : async (Yard, Ids) -> Unit
  first : async (Yard, Ids) -> Unit
  second : async (Yard, Ids) -> Unit
  /// One text of all that has come of it.
  sees : (Ids) -> String
}

///|
/// That it is done, the code it is refused with, or why it is broken off.
async fn said_by(f : async () -> Unit) -> String {
  f() catch {
    @run.Stop::Refused(plan, ..) => return plan.code
    error => return "broken: \{error}"
  }
  "done"
}

///|
async fn Scene::after(self : Scene, yard : Yard, ids : Ids) -> String {
  guard yard.told.under.query((self.sees)(ids), []) is [row] &&
    row.get_at(0) is Some(Text(text)) else {
    fail("\{self.name}: nothing is to be seen")
  }
  text
}

///|
/// What comes of it with the three of them one after another, in every order there is.
async fn Scene::in_turn(self : Scene, yard : Yard) -> Array[String] {
  let all = []
  for
    order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
    let ids = (self.lays)(yard)
    let said = ["", "", ""]
    for who in order {
      let does = [self.looks, self.first, self.second][who]
      said[who] = said_by(() => does(yard, ids))
    }
    let one = "\{said.join(", ")}: \{self.after(yard, ids)}"
    if !all.contains(one) {
      all.push(one)
    }
  }
  all
}

///|
/// Whether somebody waits for a lock.
async fn Yard::somebody_waits(self : Yard) -> Bool {
  !self.told.under
  .query(
    "SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'",
    [],
  )
  .is_empty()
}

///|
/// Does the one with the first of the others before the statement of this place, and with the second before that
/// one. Each has either done it by the time that statement is sent, or waits until this one is done.
async fn Scene::in_between(
  self : Scene,
  yard : Yard,
  other : Yard,
  first : Int32,
  second : Int32,
) -> String {
  let ids = (self.lays)(yard)
  let said = ["", "", ""]
  yard.told.sent.clear()
  @async.with_task_group(async fn(group) {
    let comes = async fn(who : Int32, does : async (Yard, Ids) -> Unit) {
      ignore(
        group.spawn(async fn() { said[who] = said_by(() => does(other, ids)) }),
      )
      while said[who] == "" && !other.somebody_waits() {
        @async.sleep(3)
      }
    }
    yard.told.before = Some(async fn(at, _) {
      if at == first {
        comes(1, self.first)
      }
      if at == second {
        comes(2, self.second)
      }
    })
    said[0] = said_by(() => (self.looks)(yard, ids))
    yard.told.before = None
    // It has sent fewer by now.
    let at = yard.told.sent.length()
    if at <= first {
      comes(1, self.first)
    }
    if at <= second {
      comes(2, self.second)
    }
  })
  "\{said.join(", ")}: \{self.after(yard, ids)}"
}

///|
/// Before which statements the second of the others comes in, where the first has come before this one and these
/// were sent then: any from there on, or, unless all are asked for (`AXIOM_BETWEEN=all`), only one that reads once
/// the first rows are locked, for by then some of what it goes by has been read.
fn seconds(sent : Array[String], first : Int32) -> Array[Int32] {
  let locks = (sql : String) => {
    sql.contains("FOR SHARE") ||
    sql.contains("FOR KEY SHARE") ||
    sql.contains("FOR NO KEY UPDATE") ||
    sql.contains("FOR UPDATE")
  }
  let all = @env.get_env_var("AXIOM_BETWEEN") is Some("all")
  let out = []
  let mut locked = false
  for at, sql in sent {
    if at >= first && (all || (locked && sql.has_prefix("SELECT"))) {
      out.push(at)
    }
    locked = locked || locks(sql)
  }
  out
}

///|
/// Goes through all of them, and tells of each that has come to something no order gives. Which statements there are
/// hangs on what the first of the others has done: one that is refused as things stand sends few, and goes on where
/// the first lets it. So the places of the second are those of a run in which the first has come in.
async fn Scene::holds(self : Scene, yard : Yard, other : Yard) -> Array[String] {
  let right = self.in_turn(yard)
  let ids = (self.lays)(yard)
  yard.told.sent.clear()
  let _ = said_by(() => (self.looks)(yard, ids))
  let alone = yard.told.sent.length()
  let wrong = []
  let come : Map[String, Int32] = Map([])
  let mut most = 0
  let mut gave_way = 0
  let tries = async fn(first : Int32, second : Int32) {
    let one = self.in_between(yard, other, first, second)
    come[one] = come.get(one).unwrap_or(0) + 1
    for yard in [yard, other] {
      for code in yard.told.gave_up {
        wrong.push(
          "\{self.name}, before \{first} and \{second}: they have waited for each other (\{code})",
        )
      }
      yard.told.gave_up.clear()
      gave_way += yard.told.gave_way
      yard.told.gave_way = 0
    }
    if !right.contains(one) {
      wrong.push("\{self.name}, before \{first} and \{second}: \{one}")
    }
  }
  for first in 0..<alone {
    // The second only after it is done.
    tries(first, 1_000_000)
    let sent = yard.told.sent.copy()
    if sent.length() > most {
      most = sent.length()
    }
    for second in seconds(sent, first) {
      tries(first, second)
    }
  }
  if @env.get_env_var("AXIOM_BETWEEN") is Some(_) {
    let tried = come.values().fold(init=0, (n, one) => n + one)
    println(
      "between: \{self.name}: \{alone} statements alone, up to \{most}; \{tried} places, \{wrong.length()} wrong, \{gave_way} times begun again; in turn: \{right.join(" | ")}; come: \{come.to_array().map(one => "\{one.1} x \{one.0}").join(" | ")}",
    )
  }
  // Where whoever looks is refused in every order, nothing he goes by has been looked at.
  if !right.iter().any(one => one.has_prefix("done")) {
    wrong.push(
      "\{self.name}: it is refused whoever is first, so this tells nothing",
    )
  }
  if wrong is [_, ..] {
    wrong.push("\{self.name}, one after another: \{right.join(" | ")}")
  }
  wrong
}
