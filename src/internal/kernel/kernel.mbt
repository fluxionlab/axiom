///|
/// Capability held only by packages of this module. The package lives under
/// `internal/`, so no other module can import it, and the type is abstract: no
/// other package can construct or inspect a value. A public function that takes
/// a `Cap` parameter is therefore callable only from inside this module.
enum Cap {
  Minted
  /// See `Cap::for_what_is_unsaid`.
  ForWhatIsUnsaid
}

///|
/// Mints the capability. Callable only where this package can be imported,
/// that is, from the packages of this module.
pub fn Cap::mint() -> Cap {
  Minted
}

///|
/// Test support, and only that: with this one an application is opened for a test as well where it is not said of all
/// its rules which is first, so that it can be seen what a dispatch comes to by itself. It is said here and nowhere an
/// application could see it: there is no other way to such an application.
pub fn Cap::for_what_is_unsaid() -> Cap {
  ForWhatIsUnsaid
}

///|
pub fn Cap::opens_what_is_unsaid(self : Cap) -> Bool {
  self is ForWhatIsUnsaid
}
