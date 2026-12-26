// The other side tells of several things at once. However the calls of a test meet, nobody answers what he
// was not sent: each has gone out before anything is told of it.

///|
async test "what is answered at once was sent, every one of it" {
  on_carriers("answered_at_once", async fn(t) {
    for _ in 0..<10 {
      let before = t.sent().length()
      let ids = []
      for _ in 0..<8 {
        ids.push(posted(t))
      }
      @async.with_task_group(group => {
        for id in ids {
          group.spawn_bg(() => t.answers(carry, id, carried()))
        }
      })
      assert_eq(t.sent().length() - before, 8)
      for id in ids {
        assert_eq(stands(t, id), ("sent", 5L, "ok"))
      }
    }
  })
}
