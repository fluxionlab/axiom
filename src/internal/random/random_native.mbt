///|
#borrow(into)
extern "C" fn getentropy(into : FixedArray[Byte], length : UInt64) -> Int32 = "getentropy"

///|
fn fill(into : FixedArray[Byte]) -> Bool {
  getentropy(into, into.length().to_uint64()) == 0
}
