///|
pub fn go() -> Int {
  let c = @lib.open()
  @rt.with_cap(fn(k) {
    let _ = c.store(k)
    c.read()
  })
}
