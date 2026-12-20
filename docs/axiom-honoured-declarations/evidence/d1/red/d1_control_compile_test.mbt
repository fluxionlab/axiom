///|
// Throwaway control: references a symbol that does not exist at any ref.
test "d1red_control_b: references a missing symbol" {
  let _ = @runtime.d1_symbol_that_does_not_exist()
}
