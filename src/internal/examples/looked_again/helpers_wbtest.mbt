///|
let start : @m.Time = @m.at_ms(1_750_000_000_000L)

///|
let no : @m.Refusal = @m.refusal("no", status=409)

///|
fn told_of(error : Error) -> String {
  match error {
    @app.Rejected(found) => found.map(f => "\{f}").join("\n")
    @app.Broken(why) => "broken: \{why}"
    @m.Refused(code~, ..) => code
    error => "\{error}"
  }
}

///|
/// What it is told: that it is done, the code it is refused with, or why it is broken off.
async fn said_by(f : async () -> Unit) -> String {
  f() catch {
    error => return told_of(error)
  }
  "done"
}

///|
/// On both databases, each time new. PostgreSQL only where the address of one is given.
async fn on_new(
  name : String,
  modules : Array[@m.Module],
  f : async (@trial.Trial, @m.By[@m.System]) -> Unit,
) -> Unit {
  let on = async fn(store : @app.Store) {
    let trial = @trial.Trial::open(modules, store~, starts_at=start)
    f(trial, trial.door().system("the clerk"))
    trial.close()
  }
  on(@app.sqlite(":memory:")) catch {
    error => fail("on SQLite: \{told_of(error)}")
  }
  @bench.on_postgres(name, async fn(url) { on(@app.postgres(url)) }) catch {
    error => fail("on PostgreSQL: \{told_of(error)}")
  }
}
