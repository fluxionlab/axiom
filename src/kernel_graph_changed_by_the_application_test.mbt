///|
/// The graph by which the scheduler finds the computations of a change. What the application does
/// to the one it is given must not change which computations run. The schema and the application
/// are those of `kernel_map_changed_by_the_application_test.mbt`.

///|
/// The graphs a controller hands out.
fn kgc_graphs(
  ctrl : @runtime.Controller,
) -> Array[@runtime.ComputationSourceMap] raise {
  [ctrl.build_source_map(), ctrl.initialize_scheduler_only().source_map]
}

///|
fn kgc_subscribers(
  graph : @runtime.ComputationSourceMap,
) -> Array[Map[String, Array[Int32]]] {
  [
    graph.data_source_subscribers,
    graph.record_field_data_subscribers,
    graph.record_wildcard_data_subscribers,
    graph.record_lifecycle_data_subscribers,
  ]
}

///|
async test "the graph a controller hands out: changed, the computations run as they are declared" {
  let changes : Array[(String, (@runtime.ComputationSourceMap) -> Unit)] = [
    ("nothing", _ => ()),
    (
      "no subscribers",
      graph => {
        for table in kgc_subscribers(graph) {
          table.clear()
        }
      },
    ),
    ("no order", graph => graph.topo_order.clear()),
    (
      "all subscribe for another one",
      graph => {
        let made = graph.node_index.get("made").unwrap()
        for table in kgc_subscribers(graph) {
          for _, nodes in table {
            nodes.clear()
            nodes.push(made)
          }
        }
      },
    ),
  ]
  let seen : Array[String] = []
  let declared : Array[String] = []
  kmc_on_both("kgc_changed", async fn(driver, on) {
    for change in changes {
      let app = KmcApp::new(driver)
      for graph in kgc_graphs(app.ctrl) {
        (change.1)(graph)
      }
      app.go("add")
      seen.push("\{on}, \{change.0}")
      let tables = ["Note", "Copy", "ShownCopy"]
      seen.push(kmc_rows(driver, tables))
      seen.push(app.ctrl.last_routed_computation_ids().join(" "))
      declared.push("\{on}, \{change.0}")
      declared.push("Note: text=n other=o\nCopy: text=n\nShownCopy: text=n")
      declared.push("copy shown_copy")
      for table in tables {
        ignore(driver.execute("DELETE FROM \"\{table}\"", []))
      }
    }
  })
  assert_eq(seen.join("\n"), declared.join("\n"))
}
