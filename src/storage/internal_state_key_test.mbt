// The key of a piece of computation state names the kind of state, its owner
// and its sub-key, and gives them back; no access by key takes state stored
// under the older key format for absent.

///|
/// Text that meets the separators, the lengths and the escapes of the format,
/// names used as ids, and what a database or a driver may alter.
fn isk_texts() -> Array[String] {
  let half = fn(unit : Int32) {
    let out = StringBuilder()
    out.write_char(unit.unsafe_to_char())
    out.to_string()
  }
  let texts = [
    "",
    ":",
    "::",
    "0",
    "1",
    "1:",
    "1:a",
    "1:a:",
    "b",
    "h",
    "b:h",
    "avg",
    "AVG",
    "avg:b",
    "av_",
    "av%",
    "global",
    "global:dict_c",
    "dict_c:__global__",
    "__global__",
    "last",
    "h:last",
    "gen",
    "\\",
    "\\\\",
    "\\0",
    "\\ud800",
    "\u{0}",
    "a\u{0}b",
    "é",
    "😀",
    "😀:h",
    half(0xD800),
    half(0xDC00),
    "a" + half(0xDBFF),
    half(0xDFFF) + "a",
    "[[\"tag\",\"string\",\"x\"]]",
    "__axiom_state__:avg:3:avg:0:",
    "__axiom_avg__:avg:h",
  ]
  // Every text of up to four of these characters, sampled evenly.
  let alphabet = [":", "0", "1", "\\", "u", "a", "\u{0}"]
  let mut seed = 7
  for _ in 0..<60 {
    let out = StringBuilder()
    for _ in 0..<(seed % 4 + 1) {
      seed = (seed * 1103 + 12345) % 65536
      out.write_string(alphabet[seed / 7 % alphabet.length()])
    }
    texts.push(out.to_string())
  }
  texts
}

///|
let isk_families : Array[@storage.InternalStateFamily] = [
  JoinItem,
  Sum,
  Average,
  BooleanCounters,
  Extremum,
  StateMachine,
  RealTime,
  ProjectionKey,
  ProjectionSource,
  TransformSource,
  TransformIndex,
  SequenceCounter,
  Application,
]

///|
/// The slots of a family whose sub-key is made of `a` and `b`.
fn isk_slots(
  family : @storage.InternalStateFamily,
  a : String,
  b : String,
) -> Array[@storage.InternalStateSlot] {
  match family {
    JoinItem => [JoinItem(host_id=a, link_id=b)]
    Sum => [Sum(host_id=None), Sum(host_id=Some(a))]
    Average => [Average(host_id=None), Average(host_id=Some(a))]
    BooleanCounters =>
      [BooleanCounters(host_id=None), BooleanCounters(host_id=Some(a))]
    Extremum => [Extremum(host_id=None), Extremum(host_id=Some(a))]
    StateMachine => [StateMachine(host_id=None), StateMachine(host_id=Some(a))]
    RealTime => {
      let slots : Array[@storage.InternalStateSlot] = []
      for
        part in ([LastTime, NextTime, Generation] : Array[@storage.RealTimePart]) {
        slots.push(RealTime(part~, host_id=None))
        slots.push(RealTime(part~, host_id=Some(a)))
      }
      slots
    }
    ProjectionKey => [ProjectionKey(canonical_key=a)]
    ProjectionSource => [ProjectionSource(source_alias=a, source_id=b)]
    TransformSource => [TransformSource(source_id=a)]
    TransformIndex => [TransformIndex]
    SequenceCounter => [SequenceCounter(scope_json=a)]
    Application => [Application(name=a)]
  }
}

///|
test "a key gives back the kind, the owner and the sub-key it was built from" {
  let texts = isk_texts()
  let mut keys = 0
  for owner in texts {
    for i, a in texts {
      // Each pair of texts meets as the two parts of a sub-key.
      let b = texts[(i * 31 + owner.length() * 7 + keys) % texts.length()]
      for family in isk_families {
        let prefix = @storage.internal_state_namespace(family, owner)
        for slot in isk_slots(family, a, b) {
          let key = @storage.internal_state_key(owner, slot)
          assert_eq(
            @storage.decode_internal_state_key(key),
            Some((owner, slot)),
          )
          assert_true(key.has_prefix(prefix))
          // Both databases keep the key as it is.
          assert_true(isk_storable(key))
          keys = keys + 1
        }
      }
    }
  }
  assert_true(keys > 100_000)
}

///|
test "the namespace of one kind and owner is no prefix of another" {
  let spaces : Array[(Int32, String, String)] = []
  for i, family in isk_families {
    for owner in isk_texts() {
      spaces.push((i, owner, @storage.internal_state_namespace(family, owner)))
    }
  }
  for a in spaces {
    for b in spaces {
      if b.2.has_prefix(a.2) && (a.0 != b.0 || a.1 != b.1) {
        fail(a.2 + " is a prefix of " + b.2)
      }
    }
  }
}

///|
test "text no key is written as is not read as a key" {
  for
    text in [
      "", "__axiom_state__", "__axiom_state__:", "__axiom_state__:avg", "__axiom_state__:avg:",
      "__axiom_state__:avg:1:a", "__axiom_state__:avg:1:a:", "__axiom_state__:avg:1:a:0",
      "__axiom_state__:avg:01:a:0:", "__axiom_state__:avg:+1:a:0:", "__axiom_state__:avg::a:0:",
      "__axiom_state__:avg:2:a:0:", "__axiom_state__:avg:99999999999:a:0:", "__axiom_state__:avg:1:a:0:h",
      "__axiom_state__:avg:1:a:2:1:h:i", "__axiom_state__:avg:1:\\:0:", "__axiom_state__:avg:1:a:1:\\",
      "__axiom_state__:avg:1:a:1:\\x", "__axiom_state__:avg:1:a:1:\\u0061", "__axiom_state__:avg:1:a:1:\\uD800",
      "__axiom_state__:avg:1:a:1:\u{0}", "__axiom_state__:other:1:a:0:", "__axiom_state__:rt:1:a:0:",
      "__axiom_state__:rt:1:a:1:other", "__axiom_state__:tf_idx:1:a:1:h", "__axiom_state__:tf:1:a:0:",
      "__axiom_avg__:a:h",
    ] {
    assert_eq((text, @storage.decode_internal_state_key(text)), (text, None))
  }
}

///|
async fn isk_storage(
  driver : &@driver.DatabaseDriver,
) -> @storage.ERStorage raise Error {
  let storage = @storage.ERStorage::new(
    build_atomic_test_schema(),
    driver.dialect(),
  )
  storage.setup(driver)
  storage
}

///|
async fn isk_on_both(
  name : String,
  body : async (&@driver.DatabaseDriver) -> Unit raise Error,
) -> Unit raise Error {
  let sqlite = @driver.SqliteDriver::open_memory()
  let sq : &@driver.DatabaseDriver = sqlite
  body(sq)
  sq.close()
  let _ : Unit = @driver.with_isolated_pg_db(name, async fn(pg) { body(pg) })
}

///|
/// Text without a NUL, which only SQLite stores and no SQL replaces, and
/// without half a surrogate pair, which neither database stores.
fn isk_storable(text : String) -> Bool {
  !text.contains("\u{0}") &&
  !text.iter().any(c => c.to_int() >= 0xD800 && c.to_int() < 0xE000)
}

///|
async test "the key SQL builds for a host is the key of the host" {
  isk_on_both("isk_sql", async fn(driver) {
    let d = driver.dialect()
    let (prefix, id) = match d {
      Postgres => ("CAST($1 AS TEXT)", "CAST($2 AS TEXT)")
      Sqlite => ("?", "?")
    }
    let mut compared = 0
    for text in isk_texts() {
      if isk_storable(text) {
        let rows = driver.query(
          "SELECT " + @storage.internal_state_key_sql(prefix, id),
          [
            Text(
              @storage.internal_state_key(
                "a:b\\",
                BooleanCounters(host_id=Some("")),
              ),
            ),
            Text(text),
          ],
        )
        assert_eq(
          rows[0].get_at(0),
          Some(
            Text(
              @storage.internal_state_key(
                "a:b\\",
                BooleanCounters(host_id=Some(text)),
              ),
            ),
          ),
        )
        compared = compared + 1
      }
    }
    assert_true(compared > 50)
  })
}

///|
/// Everything in the dictionary, in one comparable text.
async fn isk_rows(driver : &@driver.DatabaseDriver) -> String raise Error {
  let out = StringBuilder()
  for
    row in driver.query(
      "SELECT \"key\", \"value_type\", \"value_int\", \"value_float\", \"value_text\" FROM \"_RealDictionary_\" ORDER BY \"key\"",
      [],
    ) {
    out.write_string(Debug::to_repr(row.values).to_string())
    out.write_string("\n")
  }
  out.to_string()
}

///|
async fn isk_put_raw(
  driver : &@driver.DatabaseDriver,
  key : String,
) -> Unit raise Error {
  let _ = driver.execute(
    "INSERT INTO \"_RealDictionary_\" (\"key\", \"value_type\", \"value_int\") VALUES (" +
    driver.dialect().placeholder(1) +
    ", 'int', 41)",
    [Text(key)],
  )
}

///|
/// Every way to read or write the dictionary by key, by name.
/// Text comes after the increments, which add to numbers only.
let isk_accesses : Array[
  (
    String,
    async (@storage.ERStorage, &@driver.TransactionConn, String) -> Unit raise Error,
  ),
] = [
  (
    "read in a transaction",
    async fn(s, tx, key) { let _ = s.get_global_value_in_tx(tx, key) },
  ),
  (
    "lock",
    async fn(s, tx, key) {
      let _ = s.lock_global_key_in_tx(@kernel.Cap::mint(), tx, key)
    },
  ),
  (
    "write in a transaction",
    async fn(s, tx, key) {
      s.set_global_value_in_tx(@kernel.Cap::mint(), tx, key, Int(1L))
    },
  ),
  (
    "increment",
    async fn(s, tx, key) {
      let _ = s.atomic_increment_in_tx(
        @kernel.Cap::mint(),
        tx,
        GlobalKey(key),
        Int(1L),
        [],
      )
    },
  ),
  (
    "increment by a float",
    async fn(s, tx, key) {
      let _ = s.atomic_increment_in_tx(
        @kernel.Cap::mint(),
        tx,
        GlobalKey(key),
        Float(1.5),
        [],
      )
    },
  ),
  (
    "write text in a transaction",
    async fn(s, tx, key) {
      s.set_global_value_in_tx(@kernel.Cap::mint(), tx, key, Text("x"))
    },
  ),
  (
    "compare and set",
    async fn(s, tx, key) {
      let _ = s.atomic_compare_and_set_in_tx(
        @kernel.Cap::mint(),
        tx,
        GlobalKey(key),
        Null,
        Int(1L),
        [],
      )
    },
  ),
]

///|
/// Runs `access` in a transaction that commits whatever the outcome.
async fn isk_outcome(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  access : async (@storage.ERStorage, &@driver.TransactionConn, String) -> Unit raise Error,
  key : String,
) -> String raise Error {
  @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    try {
      access(storage, tx, key)
      "accepted"
    } catch {
      @storage.StorageError::OlderInternalState(key~, message~) => {
        assert_true(message.contains("older key format"))
        assert_true(message.contains("upgrade"))
        "older " + key
      }
      @storage.StorageError::InvalidRecord(_) => "invalid"
      e => Debug::to_repr(e).to_string()
    }
  })
}

///|
/// One slot of every shape, and the key the older version stored it under.
let isk_older_keys : Array[(String, @storage.InternalStateSlot, String)] = [
  ("c:1", JoinItem(host_id="h", link_id="l"), "__axiom_agg_item__:c:1:h:l"),
  ("c:1", Sum(host_id=None), "__axiom_sum__:c:1:__global__"),
  ("c:1", Sum(host_id=Some("h")), "__axiom_sum__:c:1:h"),
  ("c:1", Average(host_id=None), "__axiom_avg__:c:1:__global__"),
  ("c:1", Average(host_id=Some("h")), "__axiom_avg__:c:1:h"),
  ("c:1", BooleanCounters(host_id=None), "__axiom_bool__:c:1:__global__"),
  ("c:1", BooleanCounters(host_id=Some("h")), "__axiom_bool__:c:1:h"),
  ("c:1", Extremum(host_id=None), "__axiom_ext__:c:1:__global__"),
  ("c:1", Extremum(host_id=Some("h")), "__axiom_ext__:c:1:h"),
  ("c:1", StateMachine(host_id=None), "__axiom_sm__:c:1:__global__"),
  ("c:1", StateMachine(host_id=Some("h")), "__axiom_sm__:c:1:h"),
  (
    "c:1",
    RealTime(part=LastTime, host_id=None),
    "__axiom_rt__:c:1:__global__:last",
  ),
  ("c:1", RealTime(part=NextTime, host_id=Some("h")), "__axiom_rt__:c:1:h:next"),
  (
    "c:1",
    RealTime(part=Generation, host_id=Some("h")),
    "__axiom_rt__:c:1:h:gen",
  ),
  ("c:1", ProjectionKey(canonical_key="k"), "__axiom_kp_key__:c:1:k"),
  (
    "c:1",
    ProjectionSource(source_alias="a", source_id="s"),
    "__axiom_kp_src__:c:1:a:s",
  ),
  ("c:1", TransformSource(source_id="s"), "__axiom_tf__:c:1:s"),
  ("c:1", TransformIndex, "__axiom_tf_idx__:c:1"),
  (
    "inv",
    SequenceCounter(scope_json="[[\"k\",\"string\",\"x\"]]"),
    "__axiom_seq__:inv:[[\"k\",\"string\",\"x\"]]",
  ),
]

///|
async test "no access takes state under the older key format for absent, nor reads or writes it" {
  isk_on_both("isk_access", async fn(driver) {
    let storage = isk_storage(driver)
    for entry in isk_older_keys {
      let (owner, slot, older) = entry
      let key = @storage.internal_state_key(owner, slot)
      for with_current in [false, true] {
        let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
        isk_put_raw(driver, older)
        if with_current {
          isk_put_raw(driver, key)
        }
        let before = isk_rows(driver)
        for access in isk_accesses {
          for asked in [key, older] {
            assert_eq(
              (access.0, asked, isk_outcome(storage, driver, access.1, asked)),
              (access.0, asked, "older " + older),
            )
          }
        }
        for asked in [key, older] {
          let read = try {
            let _ = storage.get_global_value(driver, asked)
            "accepted"
          } catch {
            @storage.StorageError::OlderInternalState(..) => "older"
            _ => "another error"
          }
          let written = try {
            storage.set_global_value(
              @kernel.Cap::mint(),
              driver,
              asked,
              Int(1L),
            )
            "accepted"
          } catch {
            @storage.StorageError::OlderInternalState(..) => "older"
            _ => "another error"
          }
          assert_eq((asked, read, written), (asked, "older", "older"))
        }
        assert_eq(isk_rows(driver), before)
      }
    }
  })
}

///|
/// Rows under the older key format that no key of these tests names: of
/// computations that are gone or had another id, and under keys an application
/// chose.
let isk_unclaimed_rows : Array[String] = [
  "__axiom_avg__:c:other", "__axiom_avg__:c", "__axiom_sum__:c:h", "__axiom_seq_pa__:x",
  "__axiom_custom:c", "__axiom_app__:c:n", "__axiom_STATE__:x", "__axiom_state_",
  "__axiom_state__", "__axiom_ep_settled__", "__axiom_",
]

///|
/// Keys of computation state.
fn isk_state_keys() -> Array[String] {
  [
    @storage.internal_state_key("c", Average(host_id=Some("h"))),
    @storage.internal_state_key("c", SequenceCounter(scope_json="[]")),
    @storage.internal_state_key("c", Application(name="n")),
    @storage.internal_state_key("c", Application(name="\u{0}")),
  ]
}

///|
/// Keys of other uses.
let isk_other_keys : Array[String] = [
  "plain", "__axiom", "_axiom_x", "x__axiom_avg__:c:h", "__axiom_ep_settled__:p:h",
]

///|
async test "state is accessible while no row is under the older key format, and other keys always" {
  isk_on_both("isk_plain", async fn(driver) {
    let storage = isk_storage(driver)
    // Beside a settlement and a declared dictionary, which are no state.
    isk_put_raw(driver, "__axiom_ep_settled__:q:h")
    isk_put_raw(driver, "total")
    for keys in [isk_state_keys(), isk_other_keys] {
      for key in keys {
        for access in isk_accesses {
          assert_eq(
            (key, access.0, isk_outcome(storage, driver, access.1, key)),
            (key, access.0, "accepted"),
          )
        }
        storage.set_global_value(@kernel.Cap::mint(), driver, key, Int(7L))
        assert_eq(storage.get_global_value(driver, key), Some(Int(7L)))
      }
    }
  })
}

///|
async test "any row under the older key format stops every access to state, until it is gone" {
  isk_on_both("isk_unclaimed", async fn(driver) {
    let storage = isk_storage(driver)
    for older in isk_unclaimed_rows {
      for with_current in [false, true] {
        let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
        // Not remembered from the round before: that one ended refused.
        isk_put_raw(driver, older)
        for key in isk_state_keys() {
          if with_current {
            isk_put_raw(driver, key)
          }
        }
        let before = isk_rows(driver)
        for access in isk_accesses {
          for key in isk_state_keys() {
            assert_eq(
              (access.0, key, isk_outcome(storage, driver, access.1, key)),
              (access.0, key, "older " + older),
            )
          }
          // Nothing uses the older format any more, whoever asks.
          assert_eq(
            (access.0, isk_outcome(storage, driver, access.1, older)),
            (access.0, "older " + older),
          )
        }
        assert_eq(isk_rows(driver), before)
        for access in isk_accesses {
          for key in isk_other_keys {
            assert_eq(
              (access.0, key, isk_outcome(storage, driver, access.1, key)),
              (access.0, key, "accepted"),
            )
          }
        }
      }
    }
    // The storage that has refused all along accepts once the row is gone.
    let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
    for key in isk_state_keys() {
      assert_eq(
        isk_outcome(storage, driver, isk_accesses[0].1, key),
        "accepted",
      )
    }
  })
}

///|
/// A connection that counts the statements that go through it.
priv struct IskCounted {
  inner : &@driver.TransactionConn
  statements : Ref[Int32]
}

///|
impl @driver.TransactionConn for IskCounted with fn tx_id(self) {
  self.inner.tx_id()
}

///|
impl @driver.TransactionConn for IskCounted with fn isolation(self) {
  self.inner.isolation()
}

///|
impl @driver.TransactionConn for IskCounted with fn dialect(self) {
  self.inner.dialect()
}

///|
impl @driver.TransactionConn for IskCounted with fn query(self, sql, params) {
  self.statements.val = self.statements.val + 1
  self.inner.query(sql, params)
}

///|
impl @driver.TransactionConn for IskCounted with fn execute(self, sql, params) {
  self.statements.val = self.statements.val + 1
  self.inner.execute(sql, params)
}

///|
impl @driver.TransactionConn for IskCounted with fn savepoint(self, name) {
  self.inner.savepoint(name)
}

///|
impl @driver.TransactionConn for IskCounted with fn release_savepoint(
  self,
  name,
) {
  self.inner.release_savepoint(name)
}

///|
impl @driver.TransactionConn for IskCounted with fn rollback_to_savepoint(
  self,
  name,
) {
  self.inner.rollback_to_savepoint(name)
}

///|
async test "a storage looks once for rows under the older key format, on its first access to state" {
  isk_on_both("isk_once", async fn(driver) {
    let state = @storage.internal_state_key("c", Average(host_id=Some("h")))
    let count = async fn(
      storage : @storage.ERStorage,
      access : async (@storage.ERStorage, &@driver.TransactionConn, String) -> Unit raise Error,
      key : String,
    ) raise Error {
      let statements = Ref(0)
      @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
        access(storage, IskCounted::{ inner: tx, statements, }, key)
      })
      statements.val
    }
    for access in isk_accesses {
      let fresh = isk_storage(driver)
      let other = count(fresh, access.1, "plain")
      let first = count(fresh, access.1, state)
      let second = count(fresh, access.1, state)
      assert_eq((access.0, other, first), (access.0, second, second + 1))
    }
    // A row that appears later is still seen where the key tells it.
    let storage = isk_storage(driver)
    let _ = storage.get_global_value(driver, state)
    isk_put_raw(driver, "__axiom_avg__:c:h")
    assert_eq(
      isk_outcome(storage, driver, isk_accesses[0].1, state),
      "older __axiom_avg__:c:h",
    )
  })
}

///|
async test "a malformed key and a sub-key the database cannot store are refused" {
  isk_on_both("isk_invalid", async fn(driver) {
    let storage = isk_storage(driver)
    let half = StringBuilder()
    half.write_char((0xD800).unsafe_to_char())
    let keys = [
      "__axiom_state__:avg:01:a:0:",
      "__axiom_state__:app",
      @storage.internal_state_key("c", Sum(host_id=Some(half.to_string()))),
    ]
    let nul = @storage.internal_state_key("c", Sum(host_id=Some("a\u{0}b")))
    if driver.dialect() is Postgres {
      keys.push(nul)
    }
    for key in keys {
      for access in isk_accesses {
        assert_eq(
          (key, access.0, isk_outcome(storage, driver, access.1, key)),
          (key, access.0, "invalid"),
        )
      }
    }
    assert_eq(isk_rows(driver), "")
  })
}

///|
async test "clearing the state of an owner clears its kinds and nothing else" {
  isk_on_both("isk_clear", async fn(driver) {
    let storage = isk_storage(driver)
    let owners = isk_texts()[:31].to_owned().filter(t => isk_storable(t))
    let slots : Array[@storage.InternalStateSlot] = [
      Average(host_id=Some("h")),
      Average(host_id=None),
      Sum(host_id=Some("h")),
    ]
    let fill = async fn() raise Error {
      let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
      for owner in owners {
        for slot in slots {
          isk_put_raw(driver, @storage.internal_state_key(owner, slot))
        }
      }
    }
    for cleared in owners {
      fill()
      @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
        storage.clear_internal_state_in_tx(@kernel.Cap::mint(), tx, cleared, [
          Average,
          Extremum,
        ])
      })
      for owner in owners {
        for slot in slots {
          let key = @storage.internal_state_key(owner, slot)
          let rows = driver.query(
            "SELECT 1 FROM \"_RealDictionary_\" WHERE \"key\" = " +
            driver.dialect().placeholder(1),
            [Text(key)],
          )
          assert_eq(
            (cleared, key, rows.length()),
            (
              cleared,
              key,
              if owner == cleared && slot is Average(..) {
                0
              } else {
                1
              },
            ),
          )
        }
      }
    }
  })
}

///|
async test "clearing refuses while a row is of the older format, whoever it belongs to" {
  isk_on_both("isk_clear_old", async fn(driver) {
    let storage = isk_storage(driver)
    let outcome = async fn(older : String) raise Error {
      let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
      isk_put_raw(driver, older)
      let before = isk_rows(driver)
      let result = try {
        @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
          storage.clear_internal_state_in_tx(
            @kernel.Cap::mint(),
            tx,
            "avg",
            isk_families,
          )
        })
        "accepted"
      } catch {
        @storage.StorageError::OlderInternalState(key~, ..) => key
        _ => "another error"
      }
      assert_eq(isk_rows(driver), before)
      result
    }
    for
      older in [
        "__axiom_agg_item__:avg:h:l", "__axiom_sum__:avg:h", "__axiom_avg__:avg:h",
        "__axiom_avg__:avg:b:h", "__axiom_bool__:avg:h", "__axiom_ext__:avg:h", "__axiom_sm__:avg:h",
        "__axiom_rt__:avg:h:last", "__axiom_kp_key__:avg:k", "__axiom_kp_src__:avg:a:s",
        "__axiom_tf__:avg:s", "__axiom_tf_idx__:avg", "__axiom_seq__:avg:[]",
      ] {
      assert_eq(outcome(older), older)
    }
    for
      other in [
        "__axiom_avg__:avg2:h", "__axiom_avg__:AVG:h", "__axiom_tf_idx__:avg2", "__axiom_custom:avg",
      ] {
      assert_eq(outcome(other), other)
    }
    for other in ["__axiom_ep_settled__:avg:h", "avg"] {
      assert_eq((other, outcome(other)), (other, "accepted"))
    }
  })
}

///|
/// `_` stands for any character in a pattern, so these are what a search for the
/// older format by pattern finds as well.
async test "keys that only look like the older format stop nothing" {
  isk_on_both("isk_like", async fn(driver) {
    let storage = isk_storage(driver)
    let near = ["myaxiom_total", "xxaxiomxx", "__AXIOM_avg__:c:h", "--axiom-x"]
    for key in near {
      isk_put_raw(driver, key)
    }
    let key = @storage.internal_state_key("c", Average(host_id=Some("h")))
    for k in [key, ..near] {
      for access in isk_accesses {
        assert_eq(
          (k, access.0, isk_outcome(storage, driver, access.1, k)),
          (k, access.0, "accepted"),
        )
      }
    }
  })
}

///|
/// A version that still runs writes a row under the older key after this
/// storage has looked for one and found none.
async test "a row under the older key format that comes after the first look stops the state it holds" {
  isk_on_both("isk_late", async fn(driver) {
    let storage = isk_storage(driver)
    let _ = storage.get_global_value(
      driver,
      @storage.internal_state_key("first", Sum(host_id=None)),
    )
    let wrong : Array[String] = []
    for entry in isk_older_keys {
      let (owner, slot, older) = entry
      let key = @storage.internal_state_key(owner, slot)
      for with_current in [false, true] {
        let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
        isk_put_raw(driver, older)
        if with_current {
          isk_put_raw(driver, key)
        }
        let before = isk_rows(driver)
        for access in isk_accesses {
          let got = isk_outcome(storage, driver, access.1, key)
          if got != "older " + older || isk_rows(driver) != before {
            wrong.push("\{access.0} \{key} \{with_current}: \{got}")
            let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
            isk_put_raw(driver, older)
            if with_current {
              isk_put_raw(driver, key)
            }
          }
        }
      }
    }
    assert_eq(wrong, [])
  })
}

///|
async test "after the first look a clearing refuses for the older rows that may be of its owner, and no other" {
  isk_on_both("isk_clear_late", async fn(driver) {
    let storage = isk_storage(driver)
    let _ = storage.get_global_value(
      driver,
      @storage.internal_state_key("first", Sum(host_id=None)),
    )
    let results = []
    for
      older in [
        "__axiom_avg__:avg2:h", "__axiom_tf_idx__:avg2", "__axiom_tf_idx__:avg:b",
        "__axiom_avg__:avg:h", "__axiom_avg__:avg:b:h", "__axiom_tf_idx__:avg",
      ] {
      let _ = driver.execute("DELETE FROM \"_RealDictionary_\"", [])
      isk_put_raw(driver, older)
      let outcome = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
        tx,
      ) {
        try {
          storage.clear_internal_state_in_tx(@kernel.Cap::mint(), tx, "avg", [
            Average,
            TransformIndex,
          ])
          "accepted"
        } catch {
          @storage.StorageError::OlderInternalState(..) => "older"
          _ => "another error"
        }
      })
      results.push((older, outcome, isk_rows(driver).contains(older)))
    }
    assert_eq(results, [
      ("__axiom_avg__:avg2:h", "accepted", true),
      ("__axiom_tf_idx__:avg2", "accepted", true),
      ("__axiom_tf_idx__:avg:b", "accepted", true),
      ("__axiom_avg__:avg:h", "older", true),
      ("__axiom_avg__:avg:b:h", "older", true),
      ("__axiom_tf_idx__:avg", "older", true),
    ])
  })
}

///|
/// Each access of a key the database would store as another.
async fn isk_refused_by_all(
  storage : @storage.ERStorage,
  driver : &@driver.DatabaseDriver,
  key : String,
) -> Unit raise Error {
  for access in isk_accesses {
    assert_eq(
      (key, access.0, isk_outcome(storage, driver, access.1, key)),
      (key, access.0, "invalid"),
    )
  }
}

///|
async test "a key with a NUL is refused by every access on PostgreSQL, and is a key on SQLite" {
  isk_on_both("isk_nul_key", async fn(driver) {
    let storage = isk_storage(driver)
    let key = "plain\u{0}x"
    if driver.dialect() is Postgres {
      isk_refused_by_all(storage, driver, key)
    } else {
      storage.set_global_value(@kernel.Cap::mint(), driver, key, Int(7L))
      assert_eq(storage.get_global_value(driver, key), Some(Int(7L)))
      assert_eq(storage.get_global_value(driver, "plain"), None)
    }
  })
}

///|
/// Half a surrogate pair is no text of either database.
async test "a key with half a surrogate pair is refused by every access" {
  isk_on_both("isk_half_key", async fn(driver) {
    let half = StringBuilder()
    half.write_string("plain")
    half.write_char((0xD800).unsafe_to_char())
    isk_refused_by_all(isk_storage(driver), driver, half.to_string())
  })
}
