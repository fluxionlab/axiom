///|
/// Sealed marker trait for column roles that may be updated by atomic event-driven
/// patches after entity birth (`RegisteredRole` and `StateRole[S]`).
/// Fact, immutable foreign-key reference, and derived roles do NOT implement this trait.
pub trait PatchableRole {}

///|
/// Sealed marker trait for column roles that may be assigned initial values at entity
/// birth (`FactRole`, `ImmutableRefRole[Target]`, `RegisteredRole`, `StateRole[S]`).
/// `DerivedRole` does NOT implement this trait.
pub trait BirthAssignableRole {}

///|
/// Sealed marker trait for field sensitivity levels that may appear in query or outcome
/// projections (`PublicVis` and `PersonalVis`). `SecretVis` does NOT implement this trait.
pub trait ProjectableVis {}

///|
/// Sealed marker trait for numeric value types eligible for blind delta addition (`patch_add`).
pub trait NumericValue {}

///|
/// Immutable fact column role: set only at entity birth and never modified afterward.
pub struct FactRole {}

///|
/// Immutable foreign-key reference column role carrying the target entity witness type.
pub struct ImmutableRefRole[Target] {}

///|
/// Derived column role: defined exclusively by IVM or same-row scalar expressions.
pub struct DerivedRole {}

///|
/// Mutable registered column role: updated only by target-owned atomic closed patches.
pub struct RegisteredRole {}

///|
/// Finite state-machine registered column role carrying the entity's state enum marker.
pub struct StateRole[S] {}

///|
/// Public visibility marker (default opt-out of sensitive data restrictions).
pub struct PublicVis {}

///|
/// Personal data visibility marker (eligible for authorized projection and subject erasure).
pub struct PersonalVis {}

///|
/// Secret visibility marker (statically forbidden from query or outcome projections).
pub struct SecretVis {}

///|
/// Fixed-precision decimal value type marker (mapped to PostgreSQL NUMERIC(p, s)).
pub struct DecimalVal {}

///|
/// Dense vector value type marker (mapped to PostgreSQL pgvector).
pub struct VectorVal {}

///|
/// Epoch millisecond timestamp value type marker (Int64 milliseconds).
pub struct TimestampMs {}

///|
/// Structured JSON value type marker.
pub struct JsonVal {}

///|
pub impl BirthAssignableRole for FactRole

///|
pub impl[Target] BirthAssignableRole for ImmutableRefRole[Target]

///|
pub impl PatchableRole for RegisteredRole

///|
pub impl BirthAssignableRole for RegisteredRole

///|
pub impl[S] PatchableRole for StateRole[S]

///|
pub impl[S] BirthAssignableRole for StateRole[S]

///|
pub impl ProjectableVis for PublicVis

///|
pub impl ProjectableVis for PersonalVis

///|
pub impl NumericValue for Int64

///|
pub impl NumericValue for DecimalVal

///|
pub impl NumericValue for TimestampMs

///|
/// Runtime-inspectable classification of a column's role in the trichotomy.
#derive(Eq, Debug)
pub(all) enum ColumnRoleKind {
  Fact
  ImmutableRef(target_entity~ : String, parent_ref_col~ : String)
  Derived
  Registered
  State(
    states~ : ReadOnlyArray[String],
    initial_states~ : ReadOnlyArray[String],
  )
}

///|
/// Physical column scalar type.
#derive(Eq, Debug)
pub(all) enum ColumnValueType {
  Text
  Int64
  Bool
  Decimal(precision~ : Int32, scale~ : Int32)
  Bytes
  TimestampMs
  Json
  Vector(dims~ : Int32)
  TextArray
  IntArray
}

///|
/// Opt-in sensitivity annotation for a column.
#derive(Eq, Debug)
pub(all) enum FieldSensitivity {
  Public
  Secret
  Personal(subject_entity~ : String, subject_path~ : ReadOnlyArray[String])
  SecretPersonal(
    subject_entity~ : String,
    subject_path~ : ReadOnlyArray[String],
  )
}

///|
/// Rounding mode for fixed-precision decimal division and averages.
#derive(Eq, Debug)
pub(all) enum RoundingMode {
  HalfUp
  HalfEven
  Floor
  Ceil
  Truncate
}

///|
/// Distance metric for vector nearest-neighbor queries and HNSW indexes.
#derive(Eq, Debug)
pub(all) enum VectorMetric {
  Cosine
  L2
}

///|
/// Explicit null-ordering sort direction for cursor pagination and composite indexes.
#derive(Eq, Debug)
pub(all) enum SortDir {
  AscNullsFirst
  DescNullsLast
}
