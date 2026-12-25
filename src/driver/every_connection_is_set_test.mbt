///|
/// Every connection of the pool, the first and those that are made later.
async test "the JIT of PostgreSQL is off on every connection" {
  @driver.with_isolated_pg_db("jit_off", max_connections=3, async fn(driver) {
    let seen : Map[String, String] = Map([])
    @async.with_task_group(group => {
      for _ in 0..<3 {
        group.spawn_bg(() => {
          let rows = @driver.DatabaseDriver::query(
            driver,
            "SELECT pg_backend_pid()::text, current_setting('jit'), pg_sleep(0.3)::text",
            [],
          )
          if rows is [row] &&
            row.get_at(0) is Some(Text(pid)) &&
            row.get_at(1) is Some(Text(jit)) {
            seen[pid] = jit
          }
        })
      }
    })
    assert_eq(seen.values().collect(), ["off", "off", "off"])
  })
}
