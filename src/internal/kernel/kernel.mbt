///|
/// Capability held only by packages of this module. The package lives under
/// `internal/`, so no other module can import it, and the type is abstract: no
/// other package can construct or inspect a value. A public function that takes
/// a `Cap` parameter is therefore callable only from inside this module.
enum Cap {
  Minted
}

///|
/// Mints the capability. Callable only where this package can be imported,
/// that is, from the packages of this module.
pub fn Cap::mint() -> Cap {
  Minted
}
