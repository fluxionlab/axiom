///|
/// Tells those who wait in this process that rows have changed, so that they look again at once.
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
/// Hung before the first look, so that nothing committed after that look goes unheard.
priv struct Bell {
  entities : Array[String]
  mut rung : Bool
  cond : @cond_var.Cond
}

///|
pub fn Bells::new() -> Bells {
  { hung: [], }
}

///|
/// Rows of these entities have changed. It is rung after the commit has succeeded, where the
/// application has a transaction of its own after the whole of it; for what was rolled back it is
/// not rung. Before the commit nobody would see the change, and he would wait on.
pub fn Bells::ring(self : Bells, entities : Array[String]) -> Unit {
  for bell in self.hung {
    if bell.entities.iter().any(e => entities.contains(e)) {
      bell.rung = true
      bell.cond.broadcast()
    }
  }
}

///|
/// How many are waiting.
pub fn Bells::waiting(self : Bells) -> Int32 {
  self.hung.length()
}

///|
fn Bells::hang(self : Bells, entities : Array[String]) -> Bell {
  let bell : Bell = { entities, rung: false, cond: @cond_var.Cond(), }
  self.hung.push(bell)
  bell
}

///|
fn Bells::take_down(self : Bells, bell : Bell) -> Unit {
  self.hung.retain(b => !physical_equal(b, bell))
}

///|
/// Returns when it has rung since `quiet`, be that before this was called, or when so long has
/// passed on the clock. Whether it has rung.
async fn Bell::heard(self : Bell, clock : &@run.Clock, within~ : Int64) -> Bool {
  if self.rung {
    return true
  }
  let mut over = false
  @async.with_task_group(group => {
    group.spawn_bg(no_wait=true, () => {
      clock.sleep(within)
      over = true
      self.cond.broadcast()
    })
    while !self.rung && !over {
      self.cond.wait()
    }
  })
  self.rung
}

///|
fn Bell::quiet(self : Bell) -> Unit {
  self.rung = false
}
