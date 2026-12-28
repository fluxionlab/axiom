///|
/// Compile-time static validation and planning errors.
#derive(Eq, Debug)
pub(all) suberror PlanError {
  DuplicateEntityDeclaration(entity~ : String)
  DuplicateColumnDeclaration(entity~ : String, col~ : String)
  DuplicateDerivedColumnDeclaration(entity~ : String, col~ : String)
  NonBirthTransitionCannotMatchBorn(decl~ : String)
  UnknownEntity(entity~ : String, context~ : String)
  UnknownColumn(entity~ : String, col~ : String, context~ : String)
  OwnerMismatch(
    entity~ : String,
    expected_owner_id~ : Int32,
    actual_owner_id~ : Int32,
  )
  TargetOwnershipViolation(
    decl~ : String,
    expected_entity~ : String,
    actual_entity~ : String,
  )
  DerivedColumnWriteForbidden(decl~ : String, entity~ : String, col~ : String)
  FactColumnImmutable(decl~ : String, entity~ : String, col~ : String)
  MissingToStatesOnStateWrite(entity~ : String, decl~ : String)
  InvalidDynamicStateWrite(entity~ : String, decl~ : String)
  RootActionCannotUseCauseColOrder(decl~ : String)
  InvalidCauseTrigger(decl~ : String, reason~ : String)
  SharedTransitionViolation(decl~ : String, reason~ : String)
  SameRowScalarViolation(entity~ : String, col~ : String, reason~ : String)
  MutableUniqueCannotBeFkTarget(
    entity~ : String,
    col~ : String,
    context~ : String,
  )
  MutableKeyInKeyedProjection(
    entity~ : String,
    col~ : String,
    key_col~ : String,
  )
  EmptyKeyInKeyedProjection(entity~ : String, col~ : String)
  KeyedProjectionKeyAlignmentError(
    entity~ : String,
    col~ : String,
    key_col~ : String,
    reason~ : String,
  )
  KeyedProjectionFdViolation(entity~ : String, col~ : String, reason~ : String)
  DerivedCycle(cycle~ : ReadOnlyArray[String])
  IncompleteStateMetadataForUnrestrictedTransition(
    entity~ : String,
    decl~ : String,
  )
  BornInCascadeScc(entity~ : String)
  ReentrantStateInScc(entity~ : String, state~ : String)
  SelfReferentialFkInScc(entity~ : String, hop~ : String)
  MutableOrNullableFkInScc(entity~ : String, col~ : String)
  NonFunctionalHopInScc(from_node~ : String, to_node~ : String, hop~ : String)
  MultiParentFkBranchInScc(entity~ : String)
  NoUniqueCommonRootInScc(roots~ : ReadOnlyArray[String])
  EntityFkCycleInScc(entity~ : String)
  DisconnectedRootInScc(entity~ : String, root~ : String)
  PotentialInvarianceViolated(from_node~ : String, to_node~ : String)
  CascadeBoundOverflow
  CascadeBoundExceedsLimit(bound~ : Int32, limit~ : Int32)
  CompileNeedsOrder(decls~ : ReadOnlyArray[String], reason~ : String)
  SecretColumnProjectionForbidden(
    context~ : String,
    entity~ : String,
    col~ : String,
  )
  DuplicateQueryDeclaration(query~ : String)
  InvalidQuerySpec(query~ : String, reason~ : String)
  QueryColumnNotVisible(query~ : String, entity~ : String, col~ : String)
  OutcomeColumnNotVisible(
    interaction~ : String,
    entity~ : String,
    col~ : String,
  )
  InvalidVectorIndexDeclaration(
    entity~ : String,
    index~ : String,
    reason~ : String,
  )
  DuplicateOutboxDeclaration(outbox~ : String)
  InvalidOutboxSpec(outbox~ : String, reason~ : String)
  DuplicateTimerDeclaration(timer~ : String)
  InvalidTimerSpec(timer~ : String, reason~ : String)
  InvalidTimerTimezone(timer~ : String, timezone~ : String)
  DuplicateExternalProcessDeclaration(process~ : String)
  InvalidExternalProcessSpec(process~ : String, reason~ : String)
}
