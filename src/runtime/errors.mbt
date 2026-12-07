///|
/// Structured errors emitted by the Axiom runtime scheduler and controller.
#derive(Eq, Debug)
pub(all) suberror RuntimeError {
  UnknownInteraction(String)
  InvalidPayload(interaction~ : String, detail~ : String)
  AdmissionDenied(interaction~ : String, condition~ : String, reason~ : String)
  ActionFailed(interaction~ : String, message~ : String)
  DerivedFieldWriteForbidden(entity~ : String, field~ : String)
  CyclicComputationDependency(Array[String])
  DuplicateComputation(String)
  Storage(@storage.StorageError)
  Driver(@driver.DriverError)
  ComputationFailed(computation~ : String, message~ : String)
  Unsupported(String)
}
