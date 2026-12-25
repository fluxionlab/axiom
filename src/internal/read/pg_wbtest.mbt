// The same on PostgreSQL, and what takes two connections.

///|
async fn postgres(name : String, f : async (Stand) -> Unit) -> Unit {
  @driver.with_isolated_pg_db("read_\{name}", max_connections=2, driver => {
    f(stand(driver))
  })
}

///|
async test "each sees of a booking what the policies for him show, on PostgreSQL" {
  postgres("sees", who_sees_what)
  postgres("not_his", a_policy_that_is_not_for_him_adds_nothing)
}

///|
async test "who is not the one he says is refused, on PostgreSQL" {
  postgres("refused", who_is_refused)
}

///|
async test "waiting, on PostgreSQL" {
  postgres("ring", a_ring_wakes_him)
  postgres("missed", no_ring_is_missed)
  postgres("ends", how_else_it_ends)
}

///|
/// The other process has a driver and bells of its own. Nobody here is told, and he sees it when he
/// looks again; while he waits he has neither a transaction nor a connection.
async test "what another process commits is seen within two seconds" {
  @driver.with_isolated_pg_db("read_other", max_connections=2, driver => {
    let here = stand(driver)
    let there = @driver.PostgresDriver::open(driver.url(), max_connections=1)
    defer (@async.protect_from_cancel(() => @driver.DatabaseDriver::close(there)) catch {
      _ => ()
    })
    let elsewhere = Bells::new()
    here.clock.on_sleep = n => {
      assert_eq(driver.in_flight_count(), 0)
      assert_eq(driver.active_tx_count(), 0)
      if n == 7 {
        let tx = @driver.DatabaseDriver::begin_transaction(there, ReadCommitted)
        tx.execute("UPDATE \{table("Booking")} SET \{column("state")} = $1", [
          Text("held"),
        ])
        |> ignore
        // Before the commit nobody sees it, whoever is rung for.
        @debug.assert_eq(
          here.site.look(
            signed_in("ann").plan(cap),
            one_booking.plan(cap),
            booking_arg("b1"),
            until=None,
          ).rows[0].0.shows[0],
          Value(Text("paying")),
        )
        @driver.DatabaseDriver::commit(there, tx)
        elsewhere.ring(["Booking"])
      }
    }
    inspect(
      here.wait(signed_in("ann").plan(cap), "b1", 60_000L),
      content="ready held",
    )
    // It was committed while he waited for the seventh time, and that was the last.
    @debug.assert_eq(here.clock.slept, [
      100L, 200L, 400L, 800L, 1600L, 2000L, 2000L,
    ])
  })
}
