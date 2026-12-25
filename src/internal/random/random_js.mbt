///|
extern "js" fn js_fill(into : FixedArray[Byte]) -> Unit =
  #|(into) => { globalThis.crypto.getRandomValues(into) }

///|
fn fill(into : FixedArray[Byte]) -> Bool {
  js_fill(into)
  true
}
