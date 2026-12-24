///|
/// Visibility classification for an `Interaction` under Open Schema Fail-Closed compilation.
#derive(Eq, Debug)
pub(all) enum InteractionVisibility {
  Public
  Protected
  Internal
}

///|
/// Family 1 semantic annotation: event persistence and compliance/telemetry anchor.
#derive(Eq, Debug)
pub(all) enum EventPersistence {
  Auto
  TransactionalAudit(capture_result_ids~ : Bool, retention_ttl_ms~ : Int64?)
  TelemetryStream
  Ephemeral
}

///|
/// Family 2 semantic annotation: data sensitivity and subject ownership anchor.
#derive(Eq, Debug)
pub(all) enum FieldSensitivity {
  Public
  Secret
  Pii(subject_kind~ : String, subject_key_path~ : String)
  SecretPii(subject_kind~ : String, subject_key_path~ : String)
}

///|
/// Returns true when this sensitivity requires redaction from responses, events,
/// caches, outbox payloads, and error channels (`Secret` or `SecretPii`).
pub fn FieldSensitivity::is_secret(self : FieldSensitivity) -> Bool {
  match self {
    Secret | SecretPii(..) => true
    Public | Pii(..) => false
  }
}

///|
/// Returns `Some((subject_kind, subject_key_path))` when this field carries
/// subject-owned PII governed by `Controller::erase_subject` (`Pii` or `SecretPii`).
pub fn FieldSensitivity::pii_target(
  self : FieldSensitivity,
) -> (String, String)? {
  match self {
    Pii(subject_kind~, subject_key_path~)
    | SecretPii(subject_kind~, subject_key_path~) =>
      Some((subject_kind, subject_key_path))
    Public | Secret => None
  }
}

///|
/// Returns true when this sensitivity carries subject-owned PII (`Pii` or `SecretPii`).
pub fn FieldSensitivity::is_pii(self : FieldSensitivity) -> Bool {
  self.pii_target() is Some(_)
}

///|
/// Family 3 semantic annotation: inline column storage vs external blob offload anchor.
#derive(Eq, Debug)
pub(all) enum StorageMode {
  Inline
  ExternalBlobRef(max_inline_bytes~ : Int32)
}

///|
/// Family 4 semantic annotation: read consistency and read-replica routing anchor.
#derive(Eq, Debug)
pub(all) enum ReadConsistency {
  Primary
  Replica(max_staleness_ms~ : Int64?)
}

///|
/// Distance metric for vector `Hnsw` secondary indexes (PostgreSQL `pgvector`).
#derive(Eq, Debug)
pub(all) enum VectorMetric {
  L2
  Cosine
  InnerProduct
}

///|
/// Physical secondary index method specification.
#derive(Eq, Debug)
pub(all) enum IndexMethod {
  BTree
  Gin
  Hnsw(metric~ : VectorMetric, m~ : Int32, ef_construction~ : Int32)
}

///|
/// Declarative secondary index specification (explicitly declared or synthesized by Pass 5).
#derive(Eq, Debug)
pub(all) struct IndexSpec {
  name : String
  columns : ReadOnlyArray[String]
  unique : Bool
  where_clause : BoolExp?
  index_method : IndexMethod
  skip_if_unsupported : Bool
}

///|
pub fn IndexSpec::new(
  name : String,
  columns : ArrayView[String],
  unique~ : Bool = false,
  where_clause~ : BoolExp? = None,
  index_method~ : IndexMethod = IndexMethod::BTree,
  skip_if_unsupported~ : Bool = false,
) -> IndexSpec {
  {
    name,
    columns: ReadOnlyArray::from_array(columns),
    unique,
    where_clause,
    index_method,
    skip_if_unsupported,
  }
}

///|
/// Binary arithmetic operators for white-box `ScalarExpr` ASTs.
#derive(Eq, Debug)
pub(all) enum ScalarBinaryOp {
  Add
  Sub
  Mul
  Div
  Mod
}

///|
/// Binary comparison operators for white-box `ScalarExpr` ASTs.
#derive(Eq, Debug)
pub(all) enum ScalarCompareOp {
  Eq
  Ne
  Gt
  Gte
  Lt
  Lte
}

///|
/// Pure immutable algebraic/boolean expression AST for `CheckConstraint` and field patches.
/// Strictly acyclic, zero closures, zero `Ref`, compatible with `wasm-gc`.
#derive(Eq, Debug)
pub(all) enum ScalarExpr {
  Column(String)
  IntLit(Int64)
  FloatLit(Double)
  DecimalLit(DecimalValue)
  StringLit(String)
  BoolLit(Bool)
  NullLit
  Neg(ScalarExpr)
  Abs(ScalarExpr)
  Binary(op~ : ScalarBinaryOp, lhs~ : ScalarExpr, rhs~ : ScalarExpr)
  Coalesce(ReadOnlyArray[ScalarExpr])
  Compare(op~ : ScalarCompareOp, lhs~ : ScalarExpr, rhs~ : ScalarExpr)
  And(ScalarExpr, ScalarExpr)
  Or(ScalarExpr, ScalarExpr)
  Not(ScalarExpr)
  IsNull(ScalarExpr)
  IsNotNull(ScalarExpr)
  If(cond~ : ScalarExpr, then_expr~ : ScalarExpr, else_expr~ : ScalarExpr)
}

///|
pub fn ScalarExpr::col(name : String) -> ScalarExpr {
  ScalarExpr::Column(name)
}

///|
pub fn ScalarExpr::int(v : Int64) -> ScalarExpr {
  ScalarExpr::IntLit(v)
}

///|
pub fn ScalarExpr::float(v : Double) -> ScalarExpr {
  ScalarExpr::FloatLit(v)
}

///|
pub fn ScalarExpr::decimal(v : DecimalValue) -> ScalarExpr {
  ScalarExpr::DecimalLit(v)
}

///|
pub fn ScalarExpr::str(v : String) -> ScalarExpr {
  ScalarExpr::StringLit(v)
}

///|
pub fn ScalarExpr::bool_(v : Bool) -> ScalarExpr {
  ScalarExpr::BoolLit(v)
}

///|
pub fn ScalarExpr::add(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Binary(op=ScalarBinaryOp::Add, lhs~, rhs~)
}

///|
pub fn ScalarExpr::sub(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Binary(op=ScalarBinaryOp::Sub, lhs~, rhs~)
}

///|
pub fn ScalarExpr::mul(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Binary(op=ScalarBinaryOp::Mul, lhs~, rhs~)
}

///|
pub fn ScalarExpr::div(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Binary(op=ScalarBinaryOp::Div, lhs~, rhs~)
}

///|
pub fn ScalarExpr::eq(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Compare(op=ScalarCompareOp::Eq, lhs~, rhs~)
}

///|
pub fn ScalarExpr::ne(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Compare(op=ScalarCompareOp::Ne, lhs~, rhs~)
}

///|
pub fn ScalarExpr::gt(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Compare(op=ScalarCompareOp::Gt, lhs~, rhs~)
}

///|
pub fn ScalarExpr::gte(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Compare(op=ScalarCompareOp::Gte, lhs~, rhs~)
}

///|
pub fn ScalarExpr::lt(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Compare(op=ScalarCompareOp::Lt, lhs~, rhs~)
}

///|
pub fn ScalarExpr::lte(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Compare(op=ScalarCompareOp::Lte, lhs~, rhs~)
}

///|
pub fn ScalarExpr::and_(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::And(lhs, rhs)
}

///|
pub fn ScalarExpr::or_(lhs : ScalarExpr, rhs : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Or(lhs, rhs)
}

///|
pub fn ScalarExpr::not_(inner : ScalarExpr) -> ScalarExpr {
  ScalarExpr::Not(inner)
}

///|
pub fn ScalarExpr::if_(
  cond~ : ScalarExpr,
  then_expr~ : ScalarExpr,
  else_expr~ : ScalarExpr,
) -> ScalarExpr {
  ScalarExpr::If(cond~, then_expr~, else_expr~)
}

///|
/// Collects all unique column names referenced inside this `ScalarExpr` in encounter order.
pub fn ScalarExpr::referenced_columns(self : ScalarExpr) -> Array[String] {
  let out : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  fn visit(node : ScalarExpr) -> Unit {
    match node {
      Column(name) =>
        if !seen.contains(name) {
          seen[name] = true
          out.push(name)
        }
      IntLit(_)
      | FloatLit(_)
      | DecimalLit(_)
      | StringLit(_)
      | BoolLit(_)
      | NullLit => ()
      Neg(e) | Abs(e) | Not(e) | IsNull(e) | IsNotNull(e) => visit(e)
      Binary(lhs~, rhs~, ..)
      | Compare(lhs~, rhs~, ..)
      | And(lhs, rhs)
      | Or(lhs, rhs) => {
        visit(lhs)
        visit(rhs)
      }
      Coalesce(items) =>
        for item in items {
          visit(item)
        }
      If(cond~, then_expr~, else_expr~) => {
        visit(cond)
        visit(then_expr)
        visit(else_expr)
      }
    }
  }
  visit(self)
  out
}

///|
/// Declarative white-box algebraic/boolean integrity `CHECK (...)` constraint on an `Entity` or `Relation`.
#derive(Eq, Debug)
pub(all) struct CheckConstraint {
  name : String
  expr : ScalarExpr
  violation_code : String?
}

///|
pub fn CheckConstraint::new(
  name : String,
  expr : ScalarExpr,
  violation_code~ : String? = None,
) -> CheckConstraint {
  { name, expr, violation_code, }
}
