///|
/// What an application that is made of this alone is refused for. Such a one is never opened, so what comes of it
/// tells nothing of the engine.
fn found_in(module_ : @m.Module) -> Array[String] {
  @app.check_all([module_]).map(f => "\{f.check} \{f.at}")
}

///|
test "everything that is gone through here can be opened" {
  for one in [halls, ways, gates, others, courts, buoys] {
    @debug.assert_eq(found_in(one), [])
  }
}

///|
test "that there is none may not hang on another row" {
  @debug.assert_eq(
    found_in(gates_with(ways_kept_out)),
    ways_kept_out.map(w => "C30 \{w.name}.spot_id, mine"),
  )
}
