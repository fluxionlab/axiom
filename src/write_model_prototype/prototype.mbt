///|
/// THROWAWAY PROTOTYPE PACKAGE. Not part of the Axiom engine and never meant to be merged.
///
/// Everything in this package lives in `*_wbtest.mbt` files: a miniature write-model engine
/// (white-box lifecycle rules, declared guarding reads, business-code aborts, committed typed
/// outcomes), a transaction-function engine, and a deterministic transaction-interleaving
/// harness. They exist only to run the two decision slices described in
/// `docs/write-model-target-shape/`. The package talks to PostgreSQL through `@driver` directly
/// and does not use `Controller`, the scheduler, or any existing computation handle.
pub const PROTOTYPE_NOTICE : String = "write-model prototype: experiments only, not an engine API"
