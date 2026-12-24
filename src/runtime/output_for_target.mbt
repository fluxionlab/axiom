///|
/// `output` as it is written for a computation on `target`: a value of one column
/// becomes a patch of that column, so that what is left is `Value` for a
/// dictionary entry and `RecordPatch` for the columns of a row. Raises
/// `ComputationFailed` for an output that leaves something no write can carry out.
///
/// Dispatch and migration both go by this. Each used to decide for itself, and
/// what one wrote the other dropped.
pub fn ComputationOutput::for_target(
  self : ComputationOutput,
  computation : String,
  target : ComputationTarget,
) -> ComputationOutput raise RuntimeError {
  let failed = fn(message : String) {
    RuntimeError::ComputationFailed(computation~, message~)
  }
  match self {
    Skip | Mutations | AsyncScheduled(_) => self
    FullRecomputeFallback(reason) =>
      raise failed(
        "compute_full returned ComputationOutput::FullRecomputeFallback, but there is nothing left to fall back to: \{reason}",
      )
    Value(value) =>
      match target {
        Global(_) => self
        Property(property~, ..) => RecordPatch(Map([(property, value)]))
        Properties(properties=[property], ..) =>
          RecordPatch(Map([(property, value)]))
        Properties(..) =>
          raise failed(
            "ComputationTarget::Properties with multiple columns requires ComputationOutput::RecordPatch",
          )
        Entity(_) | Relation(_) =>
          raise failed(
            "ComputationOutput::Value has no place in an Entity or Relation target. Write the rows through the context and return ComputationOutput::Mutations",
          )
      }
    RecordPatch(_) =>
      match target {
        Property(..) | Properties(..) => self
        Global(_) | Entity(_) | Relation(_) =>
          raise failed(
            "ComputationOutput::RecordPatch is only valid for Properties or Property targets",
          )
      }
  }
}
