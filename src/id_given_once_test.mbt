// An id the framework has given out is not given to another record, also when
// the record is gone and the application has been started again: what was kept
// under the id would be taken for the new record's.

///|
/// The application, as it is after a start on the database behind `driver`. The
/// event of an interaction is a record as well, with the last id of a dispatch:
/// where it is kept, it hides what became of the ids before it.
async fn igo_start(
  driver : &@driver.DatabaseDriver,
  setup~ : Bool = true,
  persistence~ : @core.EventPersistence = Ephemeral,
) -> @axiom.ManagedRuntime {
  let named = [@core.Property::string("name", nullable=true)]
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "ids",
      entities=[
        @core.Entity::new("Item", properties=named),
        @core.Entity::new("Group", properties=named),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Member"),
          source="Item",
          source_property="groups",
          target="Group",
          target_property="items",
          cardinality=ManyToMany,
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
          persistence~,
        ),
      ],
    ),
  ])
  let rt = @axiom.new_managed_controller(schema, driver)
  // An ephemeral interaction has its action before `setup`; `igo_act` puts its own in the place.
  rt.controller.register_action("Act", async fn(_w, _x) {  })
  if setup {
    rt.setup()
  }
  rt
}

///|
async fn igo_act(
  rt : @axiom.ManagedRuntime,
  act : async (@runtime.ActionWriteContext) -> Unit raise Error,
) -> Unit raise Error {
  rt.controller.register_action("Act", async fn(w, _x) { act(w) })
  ignore(rt.dispatch("Act", @runtime.InteractionContext::new()))
}

///|
/// Creates an item with an id of the framework, and gives the id.
async fn igo_item(rt : @axiom.ManagedRuntime) -> String raise Error {
  let id = Ref("")
  igo_act(rt, async fn(w) {
    id.val = w.create_fact("Item", Map([])).id().unwrap()
  })
  id.val
}

///|
async fn igo_delete_all(rt : @axiom.ManagedRuntime) -> Unit raise Error {
  igo_act(rt, async fn(w) {
    ignore(w.delete_fact("Item", All))
    ignore(w.delete_fact("Group", All))
  })
}

///|
fn igo_number(id : String) -> Int32 raise Error {
  guard id.strip_prefix("rec_") is Some(digits) &&
    @json.parse(digits) is Number(n, ..) else {
    fail("id \{id}")
  }
  n.to_int()
}

///|
async test "ids: the id of a deleted record is not given again after a restart" {
  css_on_both("igo_restart", async fn(driver) {
    let given : Array[String] = []
    let take = fn(id : String) raise Error {
      if given.contains(id) {
        fail("\{@debug.to_string(driver.dialect())}: \{id} is given again")
      }
      given.push(id)
    }
    // Every way in which a record gets an id of the framework.
    let ways : Array[
      async (@runtime.ActionWriteContext) -> Array[@storage.Record] raise Error,
    ] = [
      async fn(w) { [w.create_fact("Item", Map([]))] },
      async fn(w) { w.create_facts_batch("Item", [Map([]), Map([]), Map([])]) },
      async fn(w) {
        let item = w.create_fact("Item", Map([]))
        let group = w.create_fact("Group", Map([]))
        let link = w.create_relation(
          "Member",
          item.id().unwrap(),
          group.id().unwrap(),
        )
        [item, group, link]
      },
    ]
    for
      start in [
        ((true, Ephemeral) : (Bool, @core.EventPersistence)),
        (false, Ephemeral),
        (true, Auto),
        (false, Auto),
      ] {
      let (setup, persistence) = start
      for way in ways {
        let rt = igo_start(driver, setup~, persistence~)
        for _ in 0..<2 {
          let made : Ref[Array[@storage.Record]] = Ref([])
          igo_act(rt, async fn(w) { made.val = way(w) })
          for record in made.val {
            take(record.id().unwrap())
          }
        }
        igo_delete_all(rt)
      }
    }
  })
}

///|
async test "ids: one the application chose is passed for good" {
  css_on_both("igo_chosen", async fn(driver) {
    let rt = igo_start(driver)
    igo_act(rt, async fn(w) {
      ignore(w.create_fact("Item", Map([("id", Text("rec_500"))])))
    })
    igo_delete_all(rt)
    let after = igo_number(igo_item(igo_start(driver)))
    assert_true(after > 500 && after < 600)
  })
}

///|
async test "ids: two runtimes on one database give different ones" {
  css_on_both("igo_two", async fn(driver) {
    let first = igo_start(driver)
    let second = igo_start(driver)
    let given = [
      igo_item(first),
      igo_item(second),
      igo_item(first),
      igo_item(first),
      igo_item(second),
    ]
    assert_eq(first.controller.find_records("Item").length(), given.length())
  })
}

///|
async test "ids: what is rolled back is not in the way of the next" {
  css_on_both("igo_rollback", async fn(driver) {
    ignore(igo_item(igo_start(driver)))
    // A database of before the counter was kept.
    if driver.dialect() is Sqlite {
      ignore(driver.execute("DROP TABLE IF EXISTS \"_axiom_id_seq\"", []))
    }
    let rt = igo_start(driver, setup=false)
    let rolled_back = Ref("")
    let refused = try {
      igo_act(rt, async fn(w) {
        rolled_back.val = w.create_fact("Item", Map([])).id().unwrap()
        fail("no")
      })
      false
    } catch {
      _ => true
    }
    assert_true(refused)
    let next = igo_item(rt)
    assert_true(igo_number(next) > igo_number(rolled_back.val))
    assert_eq(rt.controller.find_records("Item").length(), 2)
  })
}
