///|
pub fn go() -> Int {
  let c = @lib.open()
  c.pub_store.write(5)
  c.pub_store.n = 6
  c.read()
}
