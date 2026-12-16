///|
test "Condition::new defaults violation_code to None and preserves explicit violation_code across Schema::compile" {
  let c_default = @core.Condition::new(
    "has_role",
    predicate=Some(
      @core.BoolExp::atom("role", @core.MatchOp::Eq(Json::string("admin"))),
    ),
  )
  assert_eq(c_default.violation_code, None)

  let c_coded = @core.Condition::new(
    "has_quota",
    handler_name=Some("check_quota"),
    violation_code=Some("QUOTA_EXCEEDED"),
  )
  assert_eq(c_coded.violation_code, Some("QUOTA_EXCEEDED"))

  let item = @core.Entity::new("Item", properties=[
    @core.Property::string("title"),
  ])
  let inter = @core.Interaction::new(
    name="create_item",
    action=@core.Action::new("create_item", kind=@core.ActionKind::Create),
    visibility=@core.InteractionVisibility::Protected,
    conditions=Some(
      @core.Conditions::and_(
        @core.Conditions::single(c_default),
        @core.Conditions::single(c_coded),
      ),
    ),
  )
  let schema = @core.Schema::compile([
    @core.SchemaModule::new("m_cond_code", entities=[item], interactions=[inter]),
  ])
  match schema.effective_conditions("create_item") {
    Some(
      @core.Conditions::And(
        @core.Conditions::Single(l),
        @core.Conditions::Single(r),
      ),
    ) => {
      assert_eq(l.violation_code, None)
      assert_eq(r.violation_code, Some("QUOTA_EXCEEDED"))
    }
    other =>
      fail(
        "unexpected effective_conditions: " + Debug::to_repr(other).to_string(),
      )
  }
}
