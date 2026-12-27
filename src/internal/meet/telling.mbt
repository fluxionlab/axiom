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
  /// Of each of these the entities whose pens have a say in it.
  whose : Array[Array[String]]
  /// The pens that have given both a turn and have no say in any of these.
  idle : Array[String]
  /// The other way out, where there is one: of which rule it may be said that it goes by what was there before, and in what.
  as_read : Array[(String, Array[@plan.Kind])]
  why : Why
}

///|
fn Meeting::new(
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  at : Array[@plan.Kind],
  why : Why,
) -> Meeting {
  {
    roots: [],
    a: a.name,
    b: b.name,
    at,
    whose: [],
    idle: [],
    as_read: [],
    why,
  }
}

///|
/// What is said of the rules of a layer is no order.
fn Meeting::against(why : @order.Against) -> Meeting {
  let (a, b) = match why {
    Pens(a, b, _, _) => (a, b)
    By(a, _, _) => (a, a)
    Round([a, b, ..]) => (a, b)
    Round(all) => (all.join(", "), all.join(", "))
    AsItWas(a) => (a, a)
  }
  {
    roots: [],
    a,
    b,
    at: [],
    whose: [],
    idle: [],
    as_read: [],
    why: Against(why),
  }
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
  /// What is said is no order: this is why.
  Against(@order.Against)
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
    Against(_) => 5
  }
}

///|
/// Whether the application is opened all the same.
pub fn Meeting::is_only_listed(self : Meeting) -> Bool {
  self.why is Tie
}

///|
/// Whether what is said of it is no order at all, so that there is nothing a dispatch could go by.
pub fn Meeting::is_against(self : Meeting) -> Bool {
  self.why is Against(_)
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
  let roots = "when \{self.roots.join(", or when ")}"
  let in_ = "\{roots}, both have to do with \{at}, and one of them changes it"
  let whose = "of the pen of \{self.whose.map(all => all.join(" or ")).join(", and of that of ")}"
  let unsaid = match self.idle {
    [] => "\{in_}. Nothing says which is first"
    [pen] =>
      "\{in_}. Nothing says which is first: the pen of \{pen} has no say there"
    pens =>
      "\{in_}. Nothing says which is first: the pens of \{pens.join(" and of ")} have no say there"
  }
  let old = (when_ : String) => {
    if self.as_read is [] {
      ""
    } else {
      let each = self.as_read.map(one => {
        let (rule, at) = one
        let said = at.map(kind => ".as_read(\{kind.read_by()})").join("")
        "\{said} on \{rule}"
      })
      ". \{when_} \{each.join(" and ")}"
    }
  }
  match self.why {
    Meet =>
      if self.a == self.b {
        "\{unsaid}. Put its cases in in_turn(..) \{whose}: that alone goes by the ids of what causes them. Where it matters which is first, say by what with by=\{old("Or, where each is to go by what was there before the others,")}"
      } else {
        "\{unsaid}. Put the cases of both in in_turn(..) \{whose}, the first with place=0 and the other with place=1: the other finds what the first has done\{old("Or, where a rule is to go by what was there before, whatever the other does,")}"
      }
    Rows =>
      "\{unsaid}. Say through=rows_in_turn() \{whose}: that alone goes by the ids of the rows, and each finds what those before it have done. Where it matters which is first, say by what with by=\{old("Or, where each is to go by what was there before the others,")}"
    // It is there before any rule has its turn, and none of them can be told to come before it. Whoever takes a number of the
    // same row of numbers cannot go by what was there before either.
    Handed =>
      if self.as_read is [] {
        "\{in_}. No rule can be put before or after what a decision hands over. Let the birth of that row cause the rule"
      } else {
        "\{in_}. No rule can be put before or after what a decision hands over\{old("Where the rule is to go by what was there before the decision,")}. Where it is to go by what is there after it, let the birth of that row cause the rule"
      }
    Tie =>
      "\{in_}. They may be alike in all that in_turn goes by: the ids of the rows that have caused them tell then which is first"
    Level(level) =>
      "\{in_}. They stand in one place, where nothing tells which is first: \{text_of(level)}. Give them different places with in_turn(place=..)"
    Against(Pens(_, _, pen, other)) =>
      "\{roots}, the pen of \{pen} says one thing of which is first, and that of \{other} another, and both have a say. Let in_turn say the same of both"
    Against(By(_, pen, other)) =>
      "\{roots}, it goes by one thing among some rules and by another among others: that is what the pens of \{pen} and of \{other} say of it, and so there may be some that each come before the next, and the last before the first. Let in_turn go by the same with both pens, or give the rules different places"
    Against(Round(all)) =>
      "\{roots}, each of these is said to come before the next, and the last before the first: \{all.join(", ")}. Let the places of in_turn go one way. One that is said to go by what was there before (as_read) comes before whoever changes that"
    Against(AsItWas(_)) =>
      "\{roots}, it is said to go by what was there before (as_read), and changes that itself. Nothing may put it in an order then in which its own turns, or the rows of its set, come one after the other. Take that away, or let another rule do the part that needs the order"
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
