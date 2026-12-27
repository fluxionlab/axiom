// In a test: which statement every part of a dispatch sends. Whether something is asked for one row after the
// other shows in that: the same words from the same place, more often where there are more rows.

///|
/// One statement, and who has sent it.
#derive(Eq, Hash, Debug)
pub(all) struct Sent {
  /// 0 before the first layer, and -1 when all of them are done and it is put into the tables.
  layer : Int32
  /// The rule whose turn it was; empty where it was sent for all of a layer.
  by : String
  sql : String
  /// How many values go with it.
  values : Int32
}

///|
/// Whose turn it is in the transaction.
priv struct Whose_turn {
  mut layer : Int32
  mut by : String
  /// Where it is written down; none in service.
  sent : Array[Sent]?
}

///|
fn Engine::whose_turn(self : Engine) -> Whose_turn {
  {
    layer: 0,
    by: "",
    sent: if self.env.in_test {
      Some(self.sent)
    } else {
      None
    },
  }
}

///|
fn Whose_turn::sends(self : Whose_turn, sql : String, values : Int32) -> Unit {
  if self.sent is Some(sent) {
    sent.push({ layer: self.layer, by: self.by, sql, values, })
  }
}

///|
/// Test support, and only that: every statement of every dispatch since the application was opened, but for the
/// beginning and the end of the transactions. Nothing is written down outside a test.
pub fn Engine::sent(self : Engine) -> Array[Sent] {
  self.sent.copy()
}
