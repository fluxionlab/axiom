///|
async test "postgres: every pooled connection initializes jit=off and configured hnsw.ef_search" {
  @driver.with_isolated_pg_db("pg_session_init", max_connections=2, async fn(
    anchor,
  ) {
    // 1. Default open sets jit = off on every connection in the pool.
    let seen_default : Map[String, String] = Map([])
    let default_drv = @driver.PostgresDriver::open(
      anchor.url(),
      max_connections=3,
    )
    assert_eq(default_drv.hnsw_ef_search(), None)
    @async.with_task_group(group => {
      for _ in 0..<3 {
        group.spawn_bg(() => {
          let rows = @driver.DatabaseDriver::query(
            default_drv,
            "SELECT pg_backend_pid()::text, current_setting('jit'), pg_sleep(0.2)::text",
            [],
          )
          if rows is [row] &&
            row.get_at(0) is Some(Text(pid)) &&
            row.get_at(1) is Some(Text(jit)) {
            seen_default[pid] = jit
          }
        })
      }
    })
    assert_eq(seen_default.values().collect(), ["off", "off", "off"])
    @driver.DatabaseDriver::close(default_drv)

    // 2. Opening with hnsw_ef_search configures every connection once without SET LOCAL.
    let seen_hnsw : Map[String, (String, String)] = Map([])
    let hnsw_drv = @driver.PostgresDriver::open(
      anchor.url(),
      max_connections=3,
      hnsw_ef_search=Some(120),
    )
    assert_eq(hnsw_drv.hnsw_ef_search(), Some(120))
    @async.with_task_group(group => {
      for _ in 0..<3 {
        group.spawn_bg(() => {
          let rows = @driver.DatabaseDriver::query(
            hnsw_drv,
            "SELECT pg_backend_pid()::text, current_setting('jit'), current_setting('hnsw.ef_search'), pg_sleep(0.2)::text",
            [],
          )
          if rows is [row] &&
            row.get_at(0) is Some(Text(pid)) &&
            row.get_at(1) is Some(Text(jit)) &&
            row.get_at(2) is Some(Text(ef)) {
            seen_hnsw[pid] = (jit, ef)
          }
        })
      }
    })
    assert_eq(seen_hnsw.values().collect(), [
      ("off", "120"),
      ("off", "120"),
      ("off", "120"),
    ])
    @driver.DatabaseDriver::close(hnsw_drv)

    // 3. Invalid hnsw_ef_search values are rejected fail-closed at open time.
    for bad in [0, -1, 1001] {
      let rejected = try {
        let d = @driver.PostgresDriver::open(
          anchor.url(),
          max_connections=1,
          hnsw_ef_search=Some(bad),
        )
        @driver.DatabaseDriver::close(d)
        false
      } catch {
        @driver.DriverError::ConnectionFailed(_) => true
        _ => false
      }
      assert_true(rejected)
    }
  })
}
