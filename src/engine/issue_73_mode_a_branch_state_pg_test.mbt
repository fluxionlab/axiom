///|
/// Regression & differential parity tests for GitHub issue #73:
/// Mode A `CrossTableWarSiblingCte` MUST enforce `valid_from_states` ONLY when the taken
/// `Branch` arm actually writes a `StateRole` column (matching Mode D `fold.mbt` semantics),
/// across:
/// - `cond` = FALSE / NULL (3VL) taking a non-state-writing `else` arm on a row whose state
///   is NOT in `valid_from_states` (MUST commit cleanly under Mode A);
/// - `cond` = TRUE taking a state-writing `then` arm on an invalid source state (MUST raise
///   `SafetyViolation(kind="VALID_FROM_STATES_VIOLATION")` and roll back BOTH sibling tables);
/// - `cond` = TRUE on a valid source state (MUST commit cleanly under Mode A);
/// - nested `Branch`es writing different target states in different arms;
/// - `cond` reading a target column that is ALSO mutated in the `then` arm (guards against
///   evaluating `t.<col>` post-UPDATE instead of `OLD.<col>` in PG 18 `RETURNING`);
/// - `cond` reading the sibling WAR table (`EntityCol`) while the sibling CTE mutates that
///   column in the same `WITH` statement (`s0` MVCC snapshot parity);
/// - same-state write (`draft -> draft` when `valid_from_states = ["open"]`, guarding against
///   naive `OLD.status IS DISTINCT FROM NEW.status` workarounds);
/// - `else`-only state write (`cond = FALSE` / `NULL` violates; `cond = TRUE` commits);
/// - combined `from_states` + `valid_from_states`;
/// - full Mode A vs Mode D differential parity on PostgreSQL 18.7 (`native` + `js`).

///|
priv enum I73WarA {
  Witness
}

///|
priv enum I73WarB {
  Witness
}

///|
fn i73_param(
  name : String,
  value_type : @ontology.ColumnValueType,
  required~ : Bool = true,
) -> @ontology.ParamDecl {
  { name, value_type, required, }
}

///|
async fn i73_run_expect_vf_violation(
  eng : @engine.Engine,
  interaction : String,
  input : @engine.DispatchInput,
) -> Bool {
  try {
    let _ = eng.dispatch(interaction, input~)
    false
  } catch {
    @engine.EngineError::SafetyViolation(kind~, ..) =>
      kind == "VALID_FROM_STATES_VIOLATION"
    _ => false
  }
}

///|
async test "issue_73_mode_a_branch_state_param_cond_pg: Branch non-state arm commits in Mode A and matches Mode D" {
  @driver.with_isolated_pg_db("i73_mode_a_param", async fn(pg) {
    let (auth_a, _, (a_status, a_note)) = @ontology.define_entity(
      I73WarA::Witness,
      "i73_war_a",
      fn(m) {
        let status = m.state_col(
          "status",
          states=["draft", "open", "closed", "archived"],
          initial_states=["draft", "open"],
        )
        let note = m.registered_string("note")
        (status, note)
      },
    )
    let (auth_b, _, b_note) = @ontology.define_entity(
      I73WarB::Witness,
      "i73_war_b",
      fn(m) { m.registered_string("note") },
    )
    let spec_a = auth_a.build_spec()
    let spec_b = auth_b.build_spec()

    let b_create_a_draft = auth_a.export_birth(
      "create_a_draft",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "draft"),
        @ontology.patch_set(auth_a, a_note, @ontology.Expr::Param("a_note")),
      ]),
    )
    let b_create_a_open = auth_a.export_birth(
      "create_a_open",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "open"),
        @ontology.patch_set(auth_a, a_note, @ontology.Expr::Param("a_note")),
      ]),
    )
    let b_create_b = auth_b.export_birth(
      "create_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b, b_note, @ontology.Expr::Param("b_note")),
      ]),
    )

    // True cross-table WAR cycle:
    // A reads B.note & writes A.note (and conditionally A.status = "closed" with valid_from_states=["open"]);
    // B reads A.note & writes B.note.
    let tr_a_cond = auth_a.export_transition(
      "war_a_cond",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("do_close"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "closed"),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_war_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="note",
            ),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_a, a_note, @ontology.Expr::Param("note")),
        ]),
      ),
    )
    let tr_b_swap = auth_b.export_transition(
      "war_b_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="i73_war_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="note",
          ),
        ),
      ]),
    )
    // Mode D counterpart (unreachable Refuse branch prevents Mode A CTE pushdown while keeping exact runtime semantics)
    let tr_b_swap_mode_d = auth_b.export_transition(
      "war_b_swap_mode_d",
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::LitBool(false),
        then_branch=@ontology.TransitionStmt::Refuse(
          code="UNREACHABLE",
          branch_ordinal=0,
        ),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_b,
            b_note,
            @ontology.Expr::EntityCol(
              entity="i73_war_a",
              row_id_expr=@ontology.Expr::LitString("a2"),
              col="note",
            ),
          ),
        ]),
      ),
    )
    let tr_a_cond_mode_d = auth_a.export_transition(
      "war_a_cond_mode_d",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("do_close"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "closed"),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_war_b",
              row_id_expr=@ontology.Expr::LitString("b2"),
              col="note",
            ),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_a, a_note, @ontology.Expr::Param("note")),
        ]),
      ),
    )

    let inter_seed = @ontology.InteractionDecl::new(
      "seed",
      params=[
        i73_param("a_note", @ontology.ColumnValueType::Text),
        i73_param("b_note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "seed_a1",
          b_create_a_draft,
          id_expr=@ontology.Expr::LitString("a1"),
        ),
        @ontology.bind_birth_action(
          "seed_b1",
          b_create_b,
          id_expr=@ontology.Expr::LitString("b1"),
        ),
        @ontology.bind_birth_action(
          "seed_a2",
          b_create_a_draft,
          id_expr=@ontology.Expr::LitString("a2"),
        ),
        @ontology.bind_birth_action(
          "seed_b2",
          b_create_b,
          id_expr=@ontology.Expr::LitString("b2"),
        ),
      ],
    )
    let inter_seed_open = @ontology.InteractionDecl::new(
      "seed_open",
      params=[
        i73_param("a_note", @ontology.ColumnValueType::Text),
        i73_param("b_note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_birth_action(
          "seed_a_open",
          b_create_a_open,
          id_expr=@ontology.Expr::LitString("a_open"),
        ),
        @ontology.bind_birth_action(
          "seed_b_open",
          b_create_b,
          id_expr=@ontology.Expr::LitString("b_open"),
        ),
      ],
    )
    let tr_a_open_cond = auth_a.export_transition(
      "war_a_open_cond",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("do_close"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "closed"),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_war_b",
              row_id_expr=@ontology.Expr::LitString("b_open"),
              col="note",
            ),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_a, a_note, @ontology.Expr::Param("note")),
        ]),
      ),
    )
    let tr_b_open_swap = auth_b.export_transition(
      "war_b_open_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="i73_war_a",
            row_id_expr=@ontology.Expr::LitString("a_open"),
            col="note",
          ),
        ),
      ]),
    )

    let inter_mode_a = @ontology.InteractionDecl::new(
      "war_mode_a",
      params=[
        i73_param("do_close", @ontology.ColumnValueType::Bool, required=false),
        i73_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "act_a",
          tr_a_cond,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
        ),
        @ontology.bind_action(
          "act_b",
          tr_b_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
        ),
      ],
    )
    let inter_mode_d = @ontology.InteractionDecl::new(
      "war_mode_d",
      params=[
        i73_param("do_close", @ontology.ColumnValueType::Bool, required=false),
        i73_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "act_a_d",
          tr_a_cond_mode_d,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a2"),
        ),
        @ontology.bind_action(
          "act_b_d",
          tr_b_swap_mode_d,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b2"),
        ),
      ],
    )
    let inter_open_mode_a = @ontology.InteractionDecl::new(
      "war_open_mode_a",
      params=[
        i73_param("do_close", @ontology.ColumnValueType::Bool, required=false),
        i73_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "act_ao",
          tr_a_open_cond,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a_open"),
        ),
        @ontology.bind_action(
          "act_bo",
          tr_b_open_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b_open"),
        ),
      ],
    )

    let mod_s : @ontology.SchemaModule = {
      name: "i73_param_mod",
      entities: ReadOnlyArray::from_array([spec_a, spec_b]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        inter_seed, inter_seed_open, inter_mode_a, inter_mode_d, inter_open_mode_a,
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    }
    let plan = @plan.compile_modules([mod_s])
    let eng = @engine.Engine::open(pg, plan)

    let _ = eng.dispatch(
      "seed",
      input=@engine.DispatchInput::new(
        params=Map([
          ("a_note", @driver.SqlValue::Text("a_init")),
          ("b_note", @driver.SqlValue::Text("b_init")),
        ]),
      ),
    )

    // 1a. status = "draft", do_close = FALSE -> takes non-state else arm.
    // Mode A MUST execute CrossTableWarSiblingCteTag and commit cleanly (matching Mode D).
    let inp_false = @engine.DispatchInput::new(
      params=Map([
        ("do_close", @driver.SqlValue::Bool(false)),
        ("note", @driver.SqlValue::Text("else_false")),
      ]),
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("war_mode_a", input=inp_false)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
      msg="expected Mode A CrossTableWarSiblingCteTag on do_close=false",
    )

    eng.reset_executed_op_tags()
    let _ = eng.dispatch("war_mode_d", input=inp_false)
    assert_false(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
      msg="expected Mode D fallback on war_mode_d",
    )

    let ra1 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_war_a\" WHERE \"id\" = 'a1'",
      [],
    )
    let ra2 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_war_a\" WHERE \"id\" = 'a2'",
      [],
    )
    let rb1 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"i73_war_b\" WHERE \"id\" = 'b1'",
      [],
    )
    let rb2 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"i73_war_b\" WHERE \"id\" = 'b2'",
      [],
    )
    assert_eq(
      (ra1[0].get_at(0), ra1[0].get_at(1), rb1[0].get_at(0)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("else_false")),
        Some(@driver.SqlValue::Text("a_init")),
      ),
    )
    assert_eq(
      (ra1[0].get_at(0), ra1[0].get_at(1), rb1[0].get_at(0)),
      (ra2[0].get_at(0), ra2[0].get_at(1), rb2[0].get_at(0)),
    )

    // 1b. status = "draft", do_close = NULL (SQL 3VL) -> NULL IS TRUE is FALSE -> takes else arm.
    let inp_null = @engine.DispatchInput::new(
      params=Map([
        ("do_close", @driver.SqlValue::Null),
        ("note", @driver.SqlValue::Text("else_null")),
      ]),
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("war_mode_a", input=inp_null)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
      msg="expected Mode A CrossTableWarSiblingCteTag on do_close=NULL",
    )
    let _ = eng.dispatch("war_mode_d", input=inp_null)
    let ra1_n = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_war_a\" WHERE \"id\" = 'a1'",
      [],
    )
    let ra2_n = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_war_a\" WHERE \"id\" = 'a2'",
      [],
    )
    let rb1_n = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"i73_war_b\" WHERE \"id\" = 'b1'",
      [],
    )
    let rb2_n = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"i73_war_b\" WHERE \"id\" = 'b2'",
      [],
    )
    assert_eq(
      (ra1_n[0].get_at(0), ra1_n[0].get_at(1), rb1_n[0].get_at(0)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("else_null")),
        Some(@driver.SqlValue::Text("else_false")),
      ),
    )
    assert_eq(
      (ra1_n[0].get_at(0), ra1_n[0].get_at(1), rb1_n[0].get_at(0)),
      (ra2_n[0].get_at(0), ra2_n[0].get_at(1), rb2_n[0].get_at(0)),
    )

    // 1c. status = "draft", do_close = TRUE -> takes state-writing then arm -> MUST reject
    // with VALID_FROM_STATES_VIOLATION and atomically roll back BOTH i73_war_a and i73_war_b.
    let inp_true = @engine.DispatchInput::new(
      params=Map([
        ("do_close", @driver.SqlValue::Bool(true)),
        ("note", @driver.SqlValue::Text("unused")),
      ]),
    )
    eng.reset_executed_op_tags()
    assert_true(
      i73_run_expect_vf_violation(eng, "war_mode_a", inp_true),
      msg="Mode A must reject do_close=true on status=draft with VALID_FROM_STATES_VIOLATION",
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
      msg="expected Mode A CrossTableWarSiblingCteTag to catch violation directly",
    )
    assert_true(
      i73_run_expect_vf_violation(eng, "war_mode_d", inp_true),
      msg="Mode D must reject do_close=true on status=draft with VALID_FROM_STATES_VIOLATION",
    )
    // Verify full atomic rollback on BOTH A and B
    let ra1_rb = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_war_a\" WHERE \"id\" = 'a1'",
      [],
    )
    let rb1_rb = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"i73_war_b\" WHERE \"id\" = 'b1'",
      [],
    )
    assert_eq(
      (ra1_rb[0].get_at(0), ra1_rb[0].get_at(1), rb1_rb[0].get_at(0)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("else_null")),
        Some(@driver.SqlValue::Text("else_false")),
      ),
    )

    // 1d. status = "open", do_close = TRUE -> valid transition "open" -> "closed" under Mode A
    let _ = eng.dispatch(
      "seed_open",
      input=@engine.DispatchInput::new(
        params=Map([
          ("a_note", @driver.SqlValue::Text("open_a_init")),
          ("b_note", @driver.SqlValue::Text("open_b_init")),
        ]),
      ),
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("war_open_mode_a", input=inp_true)
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
      msg="expected Mode A CrossTableWarSiblingCteTag on valid open->closed",
    )
    let rao = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_war_a\" WHERE \"id\" = 'a_open'",
      [],
    )
    let rbo = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"note\" FROM \"i73_war_b\" WHERE \"id\" = 'b_open'",
      [],
    )
    assert_eq(
      (rao[0].get_at(0), rao[0].get_at(1), rbo[0].get_at(0)),
      (
        Some(@driver.SqlValue::Text("closed")),
        Some(@driver.SqlValue::Text("open_b_init")),
        Some(@driver.SqlValue::Text("open_a_init")),
      ),
    )
  })
}

///|
async test "issue_73_mode_a_nested_branch_and_mutated_cond_col_pg: nested Branch, mutated target cond col, sibling EntityCol cond, and same-state write" {
  @driver.with_isolated_pg_db("i73_mode_a_edge", async fn(pg) {
    let (auth_a, _, (a_status, a_flag, a_note)) = @ontology.define_entity(
      I73WarA::Witness,
      "i73_edge_a",
      fn(m) {
        let status = m.state_col(
          "status",
          states=["draft", "open", "closed", "archived"],
          initial_states=["draft", "open"],
        )
        let flag = m.registered_bool("flag")
        let note = m.registered_string("note")
        (status, flag, note)
      },
    )
    let (auth_b, _, (b_flag, b_note)) = @ontology.define_entity(
      I73WarB::Witness,
      "i73_edge_b",
      fn(m) {
        let flag = m.registered_bool("flag")
        let note = m.registered_string("note")
        (flag, note)
      },
    )
    let spec_a = auth_a.build_spec()
    let spec_b = auth_b.build_spec()

    let b_create_a = auth_a.export_birth(
      "create_a",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "draft"),
        @ontology.patch_set(auth_a, a_flag, @ontology.Expr::Param("flag")),
        @ontology.patch_set(auth_a, a_note, @ontology.Expr::LitString("a0")),
      ]),
    )
    let b_create_b = auth_b.export_birth(
      "create_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b, b_flag, @ontology.Expr::Param("flag")),
        @ontology.patch_set(auth_b, b_note, @ontology.Expr::LitString("b0")),
      ]),
    )

    // 1) Nested Branch: (c1=T,c2=T) -> status="closed"; (c1=T,c2=F) -> note="n1";
    //    (c1=F,c3=T) -> note="n2"; (c1=F,c3=F) -> status="archived"
    let tr_a_nested = auth_a.export_transition(
      "a_nested",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("c1"),
        then_branch=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Param("c2"),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_state(auth_a, a_status, "closed"),
            @ontology.patch_set(
              auth_a,
              a_note,
              @ontology.Expr::EntityCol(
                entity="i73_edge_b",
                row_id_expr=@ontology.Expr::LitString("b1"),
                col="note",
              ),
            ),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_set(auth_a, a_note, @ontology.Expr::LitString("n1")),
          ]),
        ),
        else_branch=@ontology.TransitionStmt::Branch(
          cond=@ontology.Expr::Param("c3"),
          then_branch=@ontology.patch_stmt([
            @ontology.patch_set(auth_a, a_note, @ontology.Expr::LitString("n2")),
          ]),
          else_branch=@ontology.patch_stmt([
            @ontology.patch_state(auth_a, a_status, "archived"),
            @ontology.patch_set(
              auth_a,
              a_note,
              @ontology.Expr::EntityCol(
                entity="i73_edge_b",
                row_id_expr=@ontology.Expr::LitString("b1"),
                col="note",
              ),
            ),
          ]),
        ),
      ),
    )

    // 2) Condition reads target column `a.flag` AND the then arm MUTATES `a.flag = false`!
    //    Guards against evaluating `t."flag"` (post-UPDATE NEW value) in RETURNING.
    let tr_a_mut_cond = auth_a.export_transition(
      "a_mut_cond",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.field_expr(a_flag),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "closed"),
          @ontology.patch_set(auth_a, a_flag, @ontology.Expr::LitBool(false)),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_edge_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="note",
            ),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::LitString("flag_was_false"),
          ),
        ]),
      ),
    )

    // 3) Condition reads sibling table `b.flag` (`EntityCol`) while sibling CTE mutates `b.flag`!
    let tr_a_sib_cond = auth_a.export_transition(
      "a_sib_cond",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::EntityCol(
          entity="i73_edge_b",
          row_id_expr=@ontology.Expr::LitString("b1"),
          col="flag",
        ),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "closed"),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_edge_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="note",
            ),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::LitString("sib_was_false"),
          ),
        ]),
      ),
    )
    let tr_b_flip_flag = auth_b.export_transition(
      "b_flip_flag",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_flag,
          @ontology.Expr::Unary(
            @ontology.UnaryOp::Not,
            @ontology.field_expr(b_flag),
          ),
        ),
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="i73_edge_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="note",
          ),
        ),
      ]),
    )

    // 4) Same-state write: status="draft" -> patch_state(status, "draft") with valid_from_states=["open"].
    //    OLD.status == NEW.status ("draft"), yet the taken arm explicitly wrote `status`!
    //    Must STILL raise VALID_FROM_STATES_VIOLATION (matching Mode D `writes_state`).
    let tr_a_same_state = auth_a.export_transition(
      "a_same_state",
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("write_same"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "draft"),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_edge_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="note",
            ),
          ),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::LitString("same_else"),
          ),
        ]),
      ),
    )

    let tr_b_swap = auth_b.export_transition(
      "b_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="i73_edge_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="note",
          ),
        ),
      ]),
    )

    let inter_seed = @ontology.InteractionDecl::new(
      "seed",
      params=[i73_param("flag", @ontology.ColumnValueType::Bool)],
      actions=[
        @ontology.bind_birth_action(
          "sa",
          b_create_a,
          id_expr=@ontology.Expr::LitString("a1"),
        ),
        @ontology.bind_birth_action(
          "sb",
          b_create_b,
          id_expr=@ontology.Expr::LitString("b1"),
        ),
      ],
    )
    let inter_nested = @ontology.InteractionDecl::new(
      "nested",
      params=[
        i73_param("c1", @ontology.ColumnValueType::Bool),
        i73_param("c2", @ontology.ColumnValueType::Bool),
        i73_param("c3", @ontology.ColumnValueType::Bool),
      ],
      actions=[
        @ontology.bind_action(
          "an",
          tr_a_nested,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
        ),
        @ontology.bind_action(
          "bn",
          tr_b_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
        ),
      ],
    )
    let inter_mut_cond = @ontology.InteractionDecl::new("mut_cond", actions=[
      @ontology.bind_action(
        "am",
        tr_a_mut_cond,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
      ),
      @ontology.bind_action(
        "bm",
        tr_b_swap,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
      ),
    ])
    let inter_sib_cond = @ontology.InteractionDecl::new("sib_cond", actions=[
      @ontology.bind_action(
        "as",
        tr_a_sib_cond,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
      ),
      @ontology.bind_action(
        "bs",
        tr_b_flip_flag,
        match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
      ),
    ])
    let inter_same_state = @ontology.InteractionDecl::new(
      "same_state",
      params=[i73_param("write_same", @ontology.ColumnValueType::Bool)],
      actions=[
        @ontology.bind_action(
          "ass",
          tr_a_same_state,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
        ),
        @ontology.bind_action(
          "bss",
          tr_b_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
        ),
      ],
    )

    let mod_s : @ontology.SchemaModule = {
      name: "i73_edge_mod",
      entities: ReadOnlyArray::from_array([spec_a, spec_b]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        inter_seed, inter_nested, inter_mut_cond, inter_sib_cond, inter_same_state,
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    }
    let plan = @plan.compile_modules([mod_s])
    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch(
      "seed",
      input=@engine.DispatchInput::new(
        params=Map([("flag", @driver.SqlValue::Bool(true))]),
      ),
    )

    // 1. Nested Branch: (T,F,F)->n1 commits; (F,T,F)->n2 commits; (T,T,F) & (F,F,F) violate
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "nested",
      input=@engine.DispatchInput::new(
        params=Map([
          ("c1", @driver.SqlValue::Bool(true)),
          ("c2", @driver.SqlValue::Bool(false)),
          ("c3", @driver.SqlValue::Bool(false)),
        ]),
      ),
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )
    let r_n1 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_edge_a\" WHERE \"id\" = 'a1'",
      [],
    )
    assert_eq(
      (r_n1[0].get_at(0), r_n1[0].get_at(1)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("n1")),
      ),
    )

    let _ = eng.dispatch(
      "nested",
      input=@engine.DispatchInput::new(
        params=Map([
          ("c1", @driver.SqlValue::Bool(false)),
          ("c2", @driver.SqlValue::Bool(false)),
          ("c3", @driver.SqlValue::Bool(true)),
        ]),
      ),
    )
    let r_n2 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_edge_a\" WHERE \"id\" = 'a1'",
      [],
    )
    assert_eq(
      (r_n2[0].get_at(0), r_n2[0].get_at(1)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("n2")),
      ),
    )

    // Both state-writing nested arms (closed & archived) MUST violate when status="draft"
    assert_true(
      i73_run_expect_vf_violation(
        eng,
        "nested",
        @engine.DispatchInput::new(
          params=Map([
            ("c1", @driver.SqlValue::Bool(true)),
            ("c2", @driver.SqlValue::Bool(true)),
            ("c3", @driver.SqlValue::Bool(false)),
          ]),
        ),
      ),
      msg="nested (T,T) writing closed on draft must violate",
    )
    assert_true(
      i73_run_expect_vf_violation(
        eng,
        "nested",
        @engine.DispatchInput::new(
          params=Map([
            ("c1", @driver.SqlValue::Bool(false)),
            ("c2", @driver.SqlValue::Bool(false)),
            ("c3", @driver.SqlValue::Bool(false)),
          ]),
        ),
      ),
      msg="nested (F,F) writing archived on draft must violate",
    )

    // 2. Target column `a.flag` is TRUE at s0 and mutated to FALSE by then arm -> MUST violate!
    eng.reset_executed_op_tags()
    assert_true(
      i73_run_expect_vf_violation(eng, "mut_cond", @engine.DispatchInput::new()),
      msg="mut_cond: OLD.flag=true wrote status=closed and set NEW.flag=false; MUST still raise VALID_FROM_STATES_VIOLATION",
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )
    // Verify a.flag stayed TRUE after rollback
    let r_flag = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"flag\" FROM \"i73_edge_a\" WHERE \"id\" = 'a1'",
      [],
    )
    assert_eq(
      (r_flag[0].get_at(0), r_flag[0].get_at(1)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Bool(true)),
      ),
    )

    // 3. Sibling table `b.flag` is TRUE at s0, flipped to FALSE by sibling CTE `upd_1`:
    //    `upd_0` sees s0 `b.flag = TRUE` -> takes state-writing arm -> MUST violate and roll back b.flag!
    eng.reset_executed_op_tags()
    assert_true(
      i73_run_expect_vf_violation(eng, "sib_cond", @engine.DispatchInput::new()),
      msg="sib_cond: s0 b.flag=true wrote status=closed; MUST raise VALID_FROM_STATES_VIOLATION even though sibling CTE flipped b.flag=false",
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )

    // Now set b.flag = FALSE in DB; next `sib_cond` sees s0 b.flag=FALSE while sibling CTE flips b.flag=TRUE ->
    // `upd_0` takes non-state else arm -> MUST commit cleanly!
    let _ = @driver.DatabaseDriver::query(
      pg,
      "UPDATE \"i73_edge_b\" SET \"flag\" = FALSE WHERE \"id\" = 'b1'",
      [],
    )
    eng.reset_executed_op_tags()
    let _ = eng.dispatch("sib_cond", input=@engine.DispatchInput::new())
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )
    let ra_sib = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_edge_a\" WHERE \"id\" = 'a1'",
      [],
    )
    let rb_sib = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"flag\" FROM \"i73_edge_b\" WHERE \"id\" = 'b1'",
      [],
    )
    assert_eq(
      (ra_sib[0].get_at(0), ra_sib[0].get_at(1), rb_sib[0].get_at(0)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("sib_was_false")),
        Some(@driver.SqlValue::Bool(true)),
      ),
    )

    // 4. Same-state write: write_same=true writes status="draft" on status="draft" with valid_from_states=["open"]
    //    MUST violate; write_same=false MUST commit!
    assert_true(
      i73_run_expect_vf_violation(
        eng,
        "same_state",
        @engine.DispatchInput::new(
          params=Map([("write_same", @driver.SqlValue::Bool(true))]),
        ),
      ),
      msg="same-state write draft->draft with valid_from_states=[open] MUST raise VALID_FROM_STATES_VIOLATION",
    )
    let _ = eng.dispatch(
      "same_state",
      input=@engine.DispatchInput::new(
        params=Map([("write_same", @driver.SqlValue::Bool(false))]),
      ),
    )
    let ra_ss = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_edge_a\" WHERE \"id\" = 'a1'",
      [],
    )
    assert_eq(
      (ra_ss[0].get_at(0), ra_ss[0].get_at(1)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("same_else")),
      ),
    )
  })
}

///|
async test "issue_73_mode_a_else_only_state_and_from_states_pg: else-only state arm and combined from_states + valid_from_states" {
  @driver.with_isolated_pg_db("i73_mode_a_else", async fn(pg) {
    let (auth_a, _, (a_status, a_note)) = @ontology.define_entity(
      I73WarA::Witness,
      "i73_else_a",
      fn(m) {
        let status = m.state_col(
          "status",
          states=["draft", "open", "closed", "archived"],
          initial_states=["draft", "archived"],
        )
        let note = m.registered_string("note")
        (status, note)
      },
    )
    let (auth_b, _, b_note) = @ontology.define_entity(
      I73WarB::Witness,
      "i73_else_b",
      fn(m) { m.registered_string("note") },
    )
    let spec_a = auth_a.build_spec()
    let spec_b = auth_b.build_spec()

    let b_create_a_draft = auth_a.export_birth(
      "create_a_draft",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "draft"),
        @ontology.patch_set(auth_a, a_note, @ontology.Expr::LitString("a0")),
      ]),
    )
    let b_create_a_arch = auth_a.export_birth(
      "create_a_arch",
      body=@ontology.patch_stmt([
        @ontology.patch_state(auth_a, a_status, "archived"),
        @ontology.patch_set(auth_a, a_note, @ontology.Expr::LitString("arch0")),
      ]),
    )
    let b_create_b = auth_b.export_birth(
      "create_b",
      body=@ontology.patch_stmt([
        @ontology.patch_set(auth_b, b_note, @ontology.Expr::LitString("b0")),
      ]),
    )

    // Only the ELSE arm writes `status`! Combined with `from_states = ["draft", "open"]`
    // and `valid_from_states = ["open"]`.
    let tr_a_else_state = auth_a.export_transition(
      "a_else_state",
      from_states=Some(["draft", "open"]),
      valid_from_states=Some(["open"]),
      body=@ontology.TransitionStmt::Branch(
        cond=@ontology.Expr::Param("skip_close"),
        then_branch=@ontology.patch_stmt([
          @ontology.patch_set(auth_a, a_note, @ontology.Expr::Param("note")),
        ]),
        else_branch=@ontology.patch_stmt([
          @ontology.patch_state(auth_a, a_status, "closed"),
          @ontology.patch_set(
            auth_a,
            a_note,
            @ontology.Expr::EntityCol(
              entity="i73_else_b",
              row_id_expr=@ontology.Expr::LitString("b1"),
              col="note",
            ),
          ),
        ]),
      ),
    )
    let tr_b_swap = auth_b.export_transition(
      "b_swap",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="i73_else_a",
            row_id_expr=@ontology.Expr::LitString("a1"),
            col="note",
          ),
        ),
      ]),
    )
    let tr_b_swap_arch = auth_b.export_transition(
      "b_swap_arch",
      body=@ontology.patch_stmt([
        @ontology.patch_set(
          auth_b,
          b_note,
          @ontology.Expr::EntityCol(
            entity="i73_else_a",
            row_id_expr=@ontology.Expr::LitString("a_arch"),
            col="note",
          ),
        ),
      ]),
    )

    let inter_seed = @ontology.InteractionDecl::new("seed", actions=[
      @ontology.bind_birth_action(
        "sa1",
        b_create_a_draft,
        id_expr=@ontology.Expr::LitString("a1"),
      ),
      @ontology.bind_birth_action(
        "saa",
        b_create_a_arch,
        id_expr=@ontology.Expr::LitString("a_arch"),
      ),
      @ontology.bind_birth_action(
        "sb1",
        b_create_b,
        id_expr=@ontology.Expr::LitString("b1"),
      ),
    ])
    let inter_else_draft = @ontology.InteractionDecl::new(
      "else_draft",
      params=[
        i73_param("skip_close", @ontology.ColumnValueType::Bool, required=false),
        i73_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "ae",
          tr_a_else_state,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a1"),
        ),
        @ontology.bind_action(
          "be",
          tr_b_swap,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
        ),
      ],
    )
    let inter_else_arch = @ontology.InteractionDecl::new(
      "else_arch",
      params=[
        i73_param("skip_close", @ontology.ColumnValueType::Bool, required=false),
        i73_param("note", @ontology.ColumnValueType::Text),
      ],
      actions=[
        @ontology.bind_action(
          "aea",
          tr_a_else_state,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="a_arch"),
        ),
        @ontology.bind_action(
          "bea",
          tr_b_swap_arch,
          match_spec=@ontology.MatchSpec::MatchConst(const_pk="b1"),
        ),
      ],
    )

    let mod_s : @ontology.SchemaModule = {
      name: "i73_else_mod",
      entities: ReadOnlyArray::from_array([spec_a, spec_b]),
      cascade_rules: ReadOnlyArray::from_array([]),
      interactions: ReadOnlyArray::from_array([
        inter_seed, inter_else_draft, inter_else_arch,
      ]),
      policies: ReadOnlyArray::from_array([]),
      queries: ReadOnlyArray::from_array([]),
      outboxes: ReadOnlyArray::from_array([]),
      timers: ReadOnlyArray::from_array([]),
      external_processes: ReadOnlyArray::from_array([]),
    }
    let plan = @plan.compile_modules([mod_s])
    let eng = @engine.Engine::open(pg, plan)
    let _ = eng.dispatch("seed", input=@engine.DispatchInput::new())

    // 1. skip_close = TRUE on status="draft" -> takes then arm (non-state) -> MUST commit cleanly!
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "else_draft",
      input=@engine.DispatchInput::new(
        params=Map([
          ("skip_close", @driver.SqlValue::Bool(true)),
          ("note", @driver.SqlValue::Text("kept_by_then")),
        ]),
      ),
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )
    let ra1 = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_else_a\" WHERE \"id\" = 'a1'",
      [],
    )
    assert_eq(
      (ra1[0].get_at(0), ra1[0].get_at(1)),
      (
        Some(@driver.SqlValue::Text("draft")),
        Some(@driver.SqlValue::Text("kept_by_then")),
      ),
    )

    // 2. skip_close = FALSE on status="draft" -> takes else arm (writes state) -> MUST violate!
    assert_true(
      i73_run_expect_vf_violation(
        eng,
        "else_draft",
        @engine.DispatchInput::new(
          params=Map([
            ("skip_close", @driver.SqlValue::Bool(false)),
            ("note", @driver.SqlValue::Text("unused")),
          ]),
        ),
      ),
      msg="else-only state write with skip_close=false on draft must violate",
    )

    // 3. skip_close = NULL (SQL 3VL) on status="draft" -> NULL IS NOT TRUE -> takes else arm -> MUST violate!
    assert_true(
      i73_run_expect_vf_violation(
        eng,
        "else_draft",
        @engine.DispatchInput::new(
          params=Map([
            ("skip_close", @driver.SqlValue::Null),
            ("note", @driver.SqlValue::Text("unused")),
          ]),
        ),
      ),
      msg="else-only state write with skip_close=NULL on draft must violate",
    )

    // 4. status = "archived" is filtered out by from_states=["draft","open"] -> skips cleanly even with skip_close=false!
    eng.reset_executed_op_tags()
    let _ = eng.dispatch(
      "else_arch",
      input=@engine.DispatchInput::new(
        params=Map([
          ("skip_close", @driver.SqlValue::Bool(false)),
          ("note", @driver.SqlValue::Text("unused")),
        ]),
      ),
    )
    assert_true(
      eng
      .executed_op_tags()
      .contains(@sql_compiler.PlanOpTag::CrossTableWarSiblingCteTag),
    )
    let ra_arch = @driver.DatabaseDriver::query(
      pg,
      "SELECT \"status\", \"note\" FROM \"i73_else_a\" WHERE \"id\" = 'a_arch'",
      [],
    )
    assert_eq(
      (ra_arch[0].get_at(0), ra_arch[0].get_at(1)),
      (
        Some(@driver.SqlValue::Text("archived")),
        Some(@driver.SqlValue::Text("arch0")),
      ),
    )
  })
}
