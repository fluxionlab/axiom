///|
/// The row was put there by this very transaction: nobody else can see it, so it is held as strongly
/// as can be until the end. Only `land` says so, right after its `INSERT`. Without it a later
/// dispatch of the same transaction that asks for the row would begin again for ever: its id is
/// another each time the transaction is run.
pub fn Held::born(self : Held, row : @plan.RowKey) -> Unit {
  self.rows[row] = Strong
}
