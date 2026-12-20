///|
pub using @rt {type Ctrl, type Handle}

///|
pub fn open() -> Ctrl {
  @rt.Ctrl::new()
}

///|
pub fn run() -> Int {
  @comp.kernel_write(@rt.Ctrl::new())
}
