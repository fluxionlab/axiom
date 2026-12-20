///|
/// Capability proving the caller is a package of this module. Abstract type.
enum Kernel {
  Minted
}

///|
pub fn Kernel::mint() -> Kernel {
  Minted
}
