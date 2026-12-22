// The key of a computation's timer gives back the computation, the name and the
// host, so no two timers share one, whatever characters the three contain.

///|
fn ctk_options(texts : Array[String]) -> Array[String?] {
  let out : Array[String?] = [None]
  for text in texts {
    out.push(Some(text))
  }
  out
}

///|
test "a timer key gives back the computation, the name and the host it was built from" {
  let texts = isk_texts()
  let some = ctk_options(texts)
  let mut keys = 0
  for computation_id in texts {
    for i, name in some {
      let hosts : Array[String?] = [
        None,
        name,
        some[(i * 31 + computation_id.length() * 7 + keys) % some.length()],
      ]
      for host_id in hosts {
        let timer = @storage.ComputationTimer::{
          computation_id,
          name,
          host_id,
        }
        let key = timer.key()
        assert_eq(@storage.ComputationTimer::from_key(key), Some(timer))
        // Both databases keep the key as it is.
        assert_true(isk_storable(key))
        keys = keys + 1
      }
    }
  }
  assert_true(keys > 25_000)
}

///|
test "no name is not the empty name, and no host not the host `__global__`" {
  let key = fn(name : String?, host_id : String?) {
    @storage.ComputationTimer::{ computation_id: "c", name, host_id, }.key()
  }
  let keys = [
    key(None, None),
    key(Some(""), None),
    key(None, Some("")),
    key(None, Some("__global__")),
    key(Some("__global__"), None),
  ]
  for i, a in keys {
    for j, b in keys {
      assert_eq((i, j, a == b), (i, j, i == j))
    }
  }
}

///|
test "text no timer key is written as is not read as one" {
  let key = @storage.ComputationTimer::{
    computation_id: "c",
    name: Some("n"),
    host_id: Some("h"),
  }.key()
  assert_eq(key, "computation_timer:1:c:1:1:n:1:h")
  for
    text in [
      "",
      "computation_timer",
      "computation_timer:",
      "computation_timer:1:c",
      "computation_timer:1:c:",
      "computation_timer:1:c:0:",
      "computation_timer:1:c:0:0:h",
      "computation_timer:1:c:0:2:h",
      "computation_timer:1:c:2:1:n:0:",
      "computation_timer:01:c:0:0:",
      "computation_timer:1:c:1:1:n:01:h",
      "computation_timer:2:c:0:0:",
      "computation_timer:1:\\:0:0:",
      "realtime:c:h",
      "trigger:c:h",
      "extproc:p:h",
      " " + key,
    ] {
    assert_eq((text, @storage.ComputationTimer::from_key(text)), (text, None))
  }
}

///|
async test "the SQL that tells other triggers from timers of computations agrees with the key" {
  isk_on_both("ctk_sql", async fn(driver) {
    let column = match driver.dialect() {
      Postgres => "CAST($1 AS TEXT)"
      Sqlite => "?1"
    }
    let is_timer = async fn(key : String) raise Error {
      driver
      .query("SELECT 1 WHERE " + @storage.not_computation_timer_sql(column), [
        Text(key),
      ])
      .is_empty()
    }
    for computation_id in isk_texts() {
      let key = @storage.ComputationTimer::{
        computation_id,
        name: None,
        host_id: None,
      }.key()
      assert_true(is_timer(key))
    }
    for key in ["", "realtime:c:h", "computation_timer", "COMPUTATION_TIMER:"] {
      assert_true(!is_timer(key))
    }
  })
}
