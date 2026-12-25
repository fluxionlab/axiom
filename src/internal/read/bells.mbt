///|
/// Tells those who wait in this process that rows have changed, so that they look again at once. One
/// of them for an engine.
///
/// It says when to look and never what is so: whoever waits asks the database again each time. A
/// ring that is lost makes him later, not wrong.
///
/// Only this process is told. What another one commits is seen when he looks again by himself, two
/// seconds later at most.
pub struct Bells {
  priv hung : Array[Bell]
}

///|
/// What one waiter has hung up. A ring between hanging it and waiting is not lost: the next wait
/// returns at once.
pub struct Bell {
  priv entities : Array[String]
  priv mut rung : Bool
  priv cond : @cond_var.Cond
}

///|
pub fn Bells::new() -> Bells {
  { hung: [], }
}

///|
/// Called by the outer layer of the engine once the database has committed, for a transaction of the
/// application once and for all of it. Never for one that was rolled back; and not before the
/// commit, when nobody would see the change and he would wait on.
pub fn Bells::ring(self : Bells, changed : Array[String]) -> Unit {
  for bell in self.hung {
    if bell.entities.iter().any(e => changed.contains(e)) {
      bell.rung = true
      bell.cond.broadcast()
    }
  }
}

///|
/// Hangs a bell for these entities. It is hung before the first look, so that nothing committed
/// after that look goes unheard.
pub fn Bells::hang(self : Bells, entities : Array[String]) -> Bell {
  let bell = { entities, rung: false, cond: @cond_var.Cond(), }
  self.hung.push(bell)
  bell
}

///|
pub fn Bells::take_down(self : Bells, bell : Bell) -> Unit {
  self.hung.retain(b => !physical_equal(b, bell))
}

///|
/// Returns when it has rung since the last time, or when so many milliseconds have passed: what
/// another process has committed is heard by nobody here.
pub async fn Bell::wait(self : Bell, within~ : Int64) -> Unit {
  self.heard(Pause::real(), within~) |> ignore
}

///|
/// The same, and whether it has rung.
async fn Bell::heard(self : Bell, pause : Pause, within~ : Int64) -> Bool {
  let mut over = false
  if !self.rung {
    @async.with_task_group(group => {
      group.spawn_bg(no_wait=true, () => {
        (pause.sleep)(within)
        over = true
        self.cond.broadcast()
      })
      while !self.rung && !over {
        self.cond.wait()
      }
    })
  }
  let rung = self.rung
  self.rung = false
  rung
}

///|
/// Between two looks time really passes, whatever the clock of the application says: that one stands
/// still in a test, and whoever waits would wait for good.
priv struct Pause {
  now : () -> Int64
  sleep : async (Int64) -> Unit
}

///|
fn Pause::real() -> Pause {
  { now: @async.now, sleep: ms => @async.sleep(ms.to_int()), }
}
