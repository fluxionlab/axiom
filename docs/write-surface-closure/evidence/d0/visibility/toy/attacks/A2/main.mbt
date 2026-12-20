///|
pub fn go() -> Int {
  let c = @lib.open()
  c.leak().write(5)
  c.read()
}
