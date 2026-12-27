///|
/// Why something is let through, as it is told wherever it is. Where nobody has said why, that is told, for it is
/// not refused.
pub fn because(why : String) -> String {
  match @plan.reason(why) {
    Some(why) => "because \{@text.quoted(why)}"
    None => "and \{no_reason}"
  }
}

///|
/// What stands where a reason would.
let no_reason : String = "NO REASON is given"
