///|
/// PostgreSQL 18 test for `M-02-S1` (`D-05`, `REQ-05`):
/// verifies `Engine::executed_op_tag_counts()` deterministic ordering, exact execution
/// counting across single and repeated SQL plan op executions, parity with
/// `Engine::executed_op_tags()`, and synchronized clearing via `reset_executed_op_tags()`.

///|
priv enum M02S1CntTask {
  Witness
}

///|
fn m02s1_tag_count(
  counts : ReadOnlyArray[(@sql_compiler.PlanOpTag, Int32)],
  tag : @sql_compiler.PlanOpTag,
) -> Int32 {
  for pair in counts {
    if pair.0 == tag {
      return pair.1
    }
  }
  0
}

///|
async test "m02_s1_03_executed_op_tag_counts_and_reset: deterministic counts, accumulation, parity with executed_op_tags, and reset" {
  @driver.with_isolated_pg_db("m02_s1_03_op_tag_counts", async fn(pg) {
    let (auth_t, _, (t_note, t_tok)) = @ontology.define_entity(
      M02S1CntTask::Witness,
      "m02s1_cnt_task",
      fn(m) {
        let note = m.registered_string("note")
        let tok = m.registered_string("tag_val")
        (note, tok)
      },
    )
    let b_task = auth_t.export_birth(
      "b_cnt",
      body=@ontology.patch_stmt([
        @ontology.birth_set(auth_t, t_note, @ontology.Expr::Param("note")),
        @ontology.birth_set(auth_t, t_tok, @ontology.Expr::Param("tag_val")),
      ]),
    )
    let tr_upd = auth_t.export_transition(
      "tr_upd",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_t, t_note, @ontology.Expr::Param("note")),
      ]),
    )
    let plan = @plan.compile_modules([
      @ontology.SchemaModule::new(
        "m_m02s1_counts",
        entities=[auth_t.build_spec()],
        interactions=[
          @ontology.InteractionDecl::new(
            "create_task",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "tag_val",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_birth_action(
                "bc",
                b_task,
                id_expr=@ontology.Expr::Param("id"),
              ),
            ],
          ),
          @ontology.InteractionDecl::new(
            "update_task",
            params=[
              {
                name: "id",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
              {
                name: "note",
                value_type: @ontology.ColumnValueType::Text,
                required: true,
              },
            ],
            actions=[
              @ontology.bind_action(
                "uc",
                tr_upd,
                match_spec=@ontology.MatchSpec::MatchByColEq(
                  target_col="id",
                  scalar=@ontology.ScalarRef::ParamScalar("id"),
                  extra_filter=None,
                ),
              ),
            ],
          ),
        ],
        queries=[
          @ontology.QuerySpec::new(name="q_tasks", entity="m02s1_cnt_task", projections=[
            @ontology.project_field(t_note),
          ]),
        ],
      ),
    ])

    let eng = @engine.Engine::open(pg, plan)
    // Initially empty
    assert_eq(eng.executed_op_tag_counts().length(), 0)
    assert_eq(eng.executed_op_tags().length(), 0)

    // 1 birth + 1 update + 2 queries
    let _ = eng.dispatch(
      "create_task",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("note", @driver.SqlValue::Text("n0")),
          ("tag_val", @driver.SqlValue::Text("v0")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "update_task",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("note", @driver.SqlValue::Text("n1")),
        ]),
      ),
    )
    let _ = eng.query("q_tasks")
    let _ = eng.query("q_tasks")

    let counts1 = eng.executed_op_tag_counts()
    let tags1 = eng.executed_op_tags()
    assert_eq(counts1.length(), tags1.length())
    for i = 0; i < counts1.length(); i = i + 1 {
      assert_eq(counts1[i].0, tags1[i])
      assert_true(counts1[i].1 > 0)
      if i > 0 {
        assert_true(Compare::compare(counts1[i - 1].0, counts1[i].0) < 0)
      }
    }
    assert_eq(
      m02s1_tag_count(counts1, @sql_compiler.PlanOpTag::SetBirthWithChangeTag),
      1,
    )
    assert_eq(
      m02s1_tag_count(counts1, @sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
      1,
    )
    assert_eq(
      m02s1_tag_count(counts1, @sql_compiler.PlanOpTag::ReadQuerySelectTag),
      2,
    )

    // Accumulate 2 more updates + 1 more query
    let _ = eng.dispatch(
      "update_task",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("note", @driver.SqlValue::Text("n2")),
        ]),
      ),
    )
    let _ = eng.dispatch(
      "update_task",
      input=@engine.DispatchInput::new(
        params=Map([
          ("id", @driver.SqlValue::Text("k1")),
          ("note", @driver.SqlValue::Text("n3")),
        ]),
      ),
    )
    let _ = eng.query("q_tasks")

    let counts2 = eng.executed_op_tag_counts()
    assert_eq(
      m02s1_tag_count(counts2, @sql_compiler.PlanOpTag::SetBirthWithChangeTag),
      1,
    )
    assert_eq(
      m02s1_tag_count(counts2, @sql_compiler.PlanOpTag::SetUpdateWithChangeTag),
      3,
    )
    assert_eq(
      m02s1_tag_count(counts2, @sql_compiler.PlanOpTag::ReadQuerySelectTag),
      3,
    )

    // Reset clears both executed_op_tags() and executed_op_tag_counts()
    eng.reset_executed_op_tags()
    assert_eq(eng.executed_op_tag_counts().length(), 0)
    assert_eq(eng.executed_op_tags().length(), 0)

    // Post-reset single query records exact count 1
    let _ = eng.query("q_tasks")
    let counts3 = eng.executed_op_tag_counts()
    assert_eq(counts3.length(), 1)
    assert_eq(counts3[0].0, @sql_compiler.PlanOpTag::ReadQuerySelectTag)
    assert_eq(counts3[0].1, 1)
  })
}
