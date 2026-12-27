// What is told of two rules that meet, to whoever has written them.

///|
/// Two rules of which it is not said who is first. `a` and `b` are their names, and the same one where one rule is meant
/// that is done for two causes, or for two rows of its set.
pub(all) struct Meeting {
  /// What causes them, in words. More than one where the same is so of each.
  roots : Array[String]
  a : String
  b : String
  /// What both have to do with.
  at : Array[@plan.Kind]
  why : Why
}

///|
fn Meeting::new(
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  at : Array[@plan.Kind],
  why : Why,
) -> Meeting {
  { roots: [], a: a.name, b: b.name, at, why, }
}

///|
/// Why it has to be said which of them is first.
pub(all) enum Why {
  /// One of them changes what the other goes by, or both change it.
  Meet
  /// The same, with what the decision hands over.
  Handed
  /// The same, of two rows of the set the rule goes through.
  Rows
  /// They stand in one place of what is said of the order, and may be alike in all it goes by. The ids of the
  /// rows that have caused them tell it then. So it is no reason to ask for anything; it is only listed.
  Tie
  /// They stand in one place, and nothing tells them apart there, whatever the rows have: this is why. The way
  /// out is to give them different places.
  Level(@order.Level)
}

///|
/// Which reason it is, whatever goes with it.
fn Why::kind(self : Why) -> Int32 {
  match self {
    Meet => 0
    Handed => 1
    Rows => 2
    Tie => 3
    Level(_) => 4
  }
}

///|
/// Whether the application is opened all the same.
pub fn Meeting::is_only_listed(self : Meeting) -> Bool {
  self.why is Tie
}

///|
/// The names of the two, as a dispatch that is stopped for them has them.
pub fn Meeting::two(self : Meeting) -> (String, String) {
  match self.why {
    Handed => (self.a, @order.WHAT_IS_HANDED_OVER)
    _ => (self.a, self.b)
  }
}

///|
/// Which two it is.
pub fn Meeting::who(self : Meeting) -> String {
  match self.why {
    Handed => "\{self.a} ; \{@order.WHAT_IS_HANDED_OVER}"
    Rows => "\{self.a} ; itself, for two rows of its set"
    _ =>
      if self.a == self.b {
        "\{self.a} ; itself, for two causes"
      } else {
        "\{self.a} ; \{self.b}"
      }
  }
}

///|
/// What is wrong and what to do about it, in one sentence each.
pub fn Meeting::text(self : Meeting) -> String {
  let at = self.at.map(kind => kind.text()).join(", ")
  let in_ = "when \{self.roots.join(", or when ")}, both have to do with \{at}, and one of them changes it"
  let unsaid = "\{in_}. Nothing says which is first"
  match self.why {
    Meet =>
      if self.a == self.b {
        "\{unsaid}. Say it with in_turn(by=..), by a column of what causes them"
      } else {
        "\{unsaid}. Say it with in_turn(place=..) on both; one that is to go by what was before comes first"
      }
    Rows => "\{unsaid}. Say it with order_by=.."
    // It is there before any rule has its turn, and none of them can be told to come before it.
    Handed =>
      "\{in_}. No rule can be put before or after what a decision hands over. Let the birth of that row cause the rule, or let the rule take only the rows that were there before (rows=OnlyOld)"
    Tie =>
      "\{in_}. They may be alike in all that in_turn goes by: the ids of the rows that have caused them tell then which is first"
    Level(level) =>
      "\{in_}. They stand in one place, where nothing tells which is first: \{text_of(level)}. Give them different places with in_turn(place=..)"
  }
}

///|
fn text_of(level : @order.Level) -> String {
  match level {
    OneGoesByMore => "one of them goes by more than the other"
    OneIsTurned => "one of them goes up where the other goes down"
    OtherKinds =>
      "what the one goes by is of another kind than what the other goes by"
    OneCause => "one row may have caused both"
  }
}
