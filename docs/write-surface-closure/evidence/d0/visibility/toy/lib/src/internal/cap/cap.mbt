///|
/// Capability proving the caller is a package of this module.
pub struct Kernel {
  priv unit : Unit
}

///|
pub fn Kernel::mint() -> Kernel {
  { unit: () }
}
