///|
priv enum SlotWitness {
  SlotW
}

///|
priv enum SlotState {
  SlotOpen
}

///|
priv enum BookingWitness {
  BookingW
}

///|
priv enum BookingState {
  BookingHeld
}

///|
test "ontology: witness ownership allocates monotonic owner_id and freezes columns" {
  let (slot_auth, slot_ent, slot_cols) = @ontology.define_entity(
    SlotW,
    "Slot",
    fn(m) {
      (
        m.fact_string("id"),
        m.fact_int("cap"),
        m.derived_int("taken"),
        m.typed_state_col(
          SlotOpen,
          "state",
          states=["open", "full", "closed"],
          initial_states=["open"],
        ),
        m.fact_secret_string("internal_secret"),
        m.fact_personal_string("host_email", subject_entity="User", subject_path=[
          "host_id",
        ]),
      )
    },
  )
  let (booking_auth, booking_ent, booking_cols) = @ontology.define_entity(
    BookingW,
    "Booking",
    fn(m) {
      (
        m.fact_string("id"),
        m.fact_ref(slot_ent, "slot_id"),
        m.registered_int("qty"),
        m.typed_state_col(
          BookingHeld,
          "state",
          states=["held", "declined", "cancelled"],
          initial_states=["held", "declined"],
        ),
      )
    },
  )

  assert_eq(slot_auth.name(), "Slot")
  assert_eq(slot_ent.name(), "Slot")
  assert_eq(slot_auth.owner_id(), slot_ent.owner_id())
  assert_true(booking_auth.owner_id() > slot_auth.owner_id())
  assert_eq(slot_cols.0.owner_id(), slot_auth.owner_id())
  assert_eq(booking_cols.1.owner_id(), booking_auth.owner_id())
  assert_eq(slot_ent.columns().length(), 6)
  assert_eq(booking_ent.columns().length(), 4)

  // Public and Personal columns are projectable via ProjectableVis.
  let p_pub = @ontology.project_field(slot_cols.0)
  let p_pii = @ontology.project_field(slot_cols.5)
  assert_eq(p_pub.col(), "id")
  assert_eq(p_pii.col(), "host_email")
  assert_eq(
    p_pii.sensitivity(),
    @ontology.FieldSensitivity::Personal(
      subject_entity="User",
      subject_path=ReadOnlyArray::from_array(["host_id"]),
    ),
  )

  // Foreign key automatically collected from ImmutableRefRole.
  let booking_spec = booking_auth.build_spec()
  assert_eq(booking_spec.foreign_keys().length(), 1)
  assert_eq(booking_spec.foreign_keys()[0].child_fk_col, "slot_id")
  assert_eq(booking_spec.foreign_keys()[0].target_entity, "Slot")
  assert_eq(booking_spec.foreign_keys()[0].parent_ref_col, "id")
}

///|
test "ontology: single-source AST extraction of reads, writes, states, and pure_add" {
  let (auth, _ent, (id_col, qty_col, state_col)) = @ontology.define_entity(
    BookingW,
    "Booking",
    fn(m) {
      (
        m.fact_string("id"),
        m.registered_int("qty"),
        m.state_col("state", states=["held", "declined", "cancelled"], initial_states=[
          "held", "declined",
        ]),
      )
    },
  )
  // Conditional branch body
  let body = @ontology.TransitionStmt::Branch(
    cond=@ontology.Expr::Binary(
      @ontology.BinaryOp::Lt,
      @ontology.Expr::EntityCol(
        entity="Slot",
        row_id_expr=@ontology.Expr::Param("slot_id"),
        col="taken",
      ),
      @ontology.Expr::EntityCol(
        entity="Slot",
        row_id_expr=@ontology.Expr::Param("slot_id"),
        col="cap",
      ),
    ),
    then_branch=@ontology.patch_stmt([
      @ontology.birth_set(auth, id_col, @ontology.Expr::Param("booking_id")),
      @ontology.birth_state(auth, state_col, "held"),
    ]),
    else_branch=@ontology.patch_stmt([
      @ontology.birth_set(auth, id_col, @ontology.Expr::Param("booking_id")),
      @ontology.birth_state(auth, state_col, "declined"),
    ]),
  )
  let eff = @ontology.extract_body_effects(
    auth.owner_id(),
    "Booking",
    body,
    is_pure_born=true,
  )
  assert_eq(eff.w_cols.length(), 2)
  assert_eq(eff.to_states.length(), 2)
  assert_eq(eff.to_states[0], "declined")
  assert_eq(eff.to_states[1], "held")
  assert_eq(eff.r_cols.length(), 2)
  assert_eq(eff.pure_add, false)
  assert_eq(eff.uses_external_input, true)

  // Pure blind addition
  let add_body = @ontology.patch_stmt([
    @ontology.patch_add(auth, qty_col, @ontology.Expr::LitInt(5L)),
  ])
  let add_eff = @ontology.extract_body_effects(
    auth.owner_id(),
    "Booking",
    add_body,
  )
  assert_eq(add_eff.pure_add, true)
  assert_eq(add_eff.w_cols.length(), 1)
  assert_eq(add_eff.r_cols.length(), 0)
  assert_eq(add_eff.uses_external_input, false)
}

///|
test "ontology: KeyOrBornBranch separates fact_init_cols from on_existing violations" {
  let (auth, _ent, (cur_col, bal_col)) = @ontology.define_entity(
    SlotW,
    "Wallet",
    fn(m) { (m.fact_string("currency"), m.registered_int("bal")) },
  )
  let valid_kob = @ontology.TransitionStmt::KeyOrBornBranch(
    on_born=@ontology.patch_stmt([
      @ontology.birth_set(auth, cur_col, @ontology.Expr::LitString("JPY")),
      @ontology.patch_set(auth, bal_col, @ontology.Expr::LitInt(30L)),
    ]),
    on_existing=@ontology.patch_stmt([
      @ontology.patch_set(
        auth,
        bal_col,
        @ontology.Expr::Binary(
          @ontology.BinaryOp::Add,
          @ontology.field_expr(bal_col),
          @ontology.Expr::LitInt(30L),
        ),
      ),
    ]),
  )
  let eff_ok = @ontology.extract_body_effects(
    auth.owner_id(),
    "Wallet",
    valid_kob,
  )
  assert_eq(eff_ok.fact_init_cols.length(), 1)
  assert_eq(eff_ok.fact_writes_on_existing.length(), 0)
  assert_eq(eff_ok.w_cols.length(), 1)

  // Mutating immutable fact column in on_existing is flagged
  let bad_kob = @ontology.TransitionStmt::KeyOrBornBranch(
    on_born=@ontology.patch_stmt([
      @ontology.birth_set(auth, cur_col, @ontology.Expr::LitString("JPY")),
    ]),
    on_existing=@ontology.patch_stmt([
      @ontology.birth_set(auth, cur_col, @ontology.Expr::LitString("USD")),
    ]),
  )
  let eff_bad = @ontology.extract_body_effects(
    auth.owner_id(),
    "Wallet",
    bad_kob,
  )
  assert_eq(eff_bad.fact_writes_on_existing.length(), 1)
  assert_eq(eff_bad.fact_writes_on_existing[0].col, "currency")
}

///|
test "ontology: PolicyExpr is distinct from Expr and query_where wraps closed Expr" {
  let qf = @ontology.query_where(
    @ontology.Expr::Binary(
      @ontology.BinaryOp::Eq,
      @ontology.Expr::TargetCol(entity="Order", col="state"),
      @ontology.Expr::LitString("open"),
    ),
  )
  let reads = @ontology.extract_expr_reads(qf.expr())
  assert_eq(reads.length(), 1)
  assert_eq(reads[0], @ontology.ColRef::new("Order", "state"))

  let pe = @ontology.policy_has(
    "Membership",
    @ontology.PolicyExpr::Predicate(
      @ontology.Expr::Binary(
        @ontology.BinaryOp::Eq,
        @ontology.Expr::TargetCol(entity="Membership", col="user_id"),
        @ontology.Expr::CallerId,
      ),
    ),
  )
  match pe {
    @ontology.PolicyExpr::Has(entity="Membership", ..) => ()
    _ => fail("expected PolicyExpr::Has")
  }
}
