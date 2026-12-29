///|
/// Abstract single-variant witness enum: type `Order` is exported while `Witness`
/// stays strictly private to this package, preventing external re-issuance of
/// `EntityAuthority[Order]` (N7).
enum Order {
  Witness
}

///|
enum OrderState {
  Open
  Closed
}

///|
pub struct OrderCols {
  id : @ontology.Field[Order, String, @ontology.FactRole, @ontology.PublicVis]
  amount : @ontology.Field[
    Order,
    Int64,
    @ontology.RegisteredRole,
    @ontology.PublicVis,
  ]
  note : @ontology.Field[
    Order,
    String,
    @ontology.RegisteredRole,
    @ontology.PublicVis,
  ]
  total : @ontology.Field[
    Order,
    Int64,
    @ontology.DerivedRole,
    @ontology.PublicVis,
  ]
  secret_token : @ontology.Field[
    Order,
    String,
    @ontology.FactRole,
    @ontology.SecretVis,
  ]
  secret_personal_token : @ontology.Field[
    Order,
    String,
    @ontology.FactRole,
    @ontology.SecretVis,
  ]
  secret_pin : @ontology.Field[
    Order,
    Int64,
    @ontology.FactRole,
    @ontology.SecretVis,
  ]
  secret_meta : @ontology.Field[
    Order,
    @ontology.JsonVal,
    @ontology.RegisteredRole,
    @ontology.SecretVis,
  ]
  derived_secret_digest : @ontology.Field[
    Order,
    Bytes,
    @ontology.DerivedRole,
    @ontology.SecretVis,
  ]
  state : @ontology.Field[
    Order,
    String,
    @ontology.StateRole[OrderState],
    @ontology.PublicVis,
  ]
}

///|
let order_bundle : (
  @ontology.EntityAuthority[Order],
  @ontology.Entity[Order],
  OrderCols,
) = @ontology.define_entity(Witness, "Order", fn(m) {
  {
    id: m.fact_string("id"),
    amount: m.registered_int("amount"),
    note: m.registered_string("note"),
    total: m.derived_int("total"),
    secret_token: m.fact_secret_string("secret_token"),
    secret_personal_token: m.fact_secret_personal_string(
      "secret_personal_token",
      subject_entity="Order",
      subject_path=["id"],
    ),
    secret_pin: m.fact_secret_int("secret_pin"),
    secret_meta: m.registered_secret_json("secret_meta"),
    derived_secret_digest: m.derived_secret_bytes("derived_secret_digest"),
    state: m.typed_state_col(
      Open,
      "state",
      states=["open", "closed"],
      initial_states=["open"],
    ),
  }
})

///|
/// Private write authority — NEVER exported outside the owning domain module.
let order_auth : @ontology.EntityAuthority[Order] = order_bundle.0

///|
pub let order_entity : @ontology.Entity[Order] = order_bundle.1

///|
pub let order_cols : OrderCols = order_bundle.2

///|
pub let cancel_order : @ontology.NamedTransition[Order, String] = order_auth.export_param_transition(
  "",
  "cancel_order",
  from_states=Some(["open"]),
  body=@ontology.patch_stmt([
    @ontology.patch_state(order_auth, order_cols.state, "closed"),
    @ontology.patch_set(order_auth, order_cols.note, @ontology.Expr::Param("reason")),
  ]),
)

///|
pub let close_order_shared : @ontology.SharedTransition[Order] = order_auth.export_shared_transition(
  "close_order_shared",
  from_states=Some(["open"]),
  body=@ontology.patch_stmt([
    @ontology.patch_state(order_auth, order_cols.state, "closed"),
  ]),
)
