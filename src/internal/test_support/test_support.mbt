///|
/// Capability that unlocks the test-support writer of `@runtime.Controller`.
/// The package lives under `internal/`, so no other module can import it, and
/// the type is abstract: no other package can construct or inspect a value. A
/// public function that takes a `TestCap` parameter is therefore callable only
/// from inside this module, and only the test import blocks of this module's
/// packages import this package (the runtime package imports it to write the
/// signature of the method that takes it).
enum TestCap {
  Minted
}

///|
/// Mints the capability. Callable only where this package can be imported,
/// that is, from the packages of this module.
pub fn TestCap::mint() -> TestCap {
  Minted
}
