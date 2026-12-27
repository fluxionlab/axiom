// What is told of two rules that meet, to whoever has written them.

///|
/// Two rules of which it is not said who is first, and where that shows. `a` and `b` are their names, and the same one
/// where one rule is meant that is done for two causes, or for two rows of its set.
pub(all) struct Meeting {
  /// What causes them, in words. More than one where the same is so of each.
  mut roots : Array[String]
  a : String
  b : String
  /// What both have to do with.
  at : Array[String]
  /// A case in which they do.
  when_ : Array[String]
  /// Of each of these the entities whose pens have a say in it.
  whose : Array[Array[String]]
  /// The pens that have given both a turn and have no say in any of these.
  idle : Array[String]
  why : Why
}

///|
/// Why it has to be said which of them is first.
pub(all) enum Why {
  /// There is a case in which one of them goes by what the other does, or both do it, and none of the
  /// cases holds in which that is let off.
  Meet
  /// The same, with a row that the decision hands over.
  Handed
  /// The same, of two rows of the set the rule goes through.
  Rows
  /// They meet only for what a new row is born with, in these columns, and whoever makes it changes that at once. So
  /// there is nothing of which to say which is first: the way out is to let it be born with what it is in the end.
  Birth(String)
  /// They stand in one place of what is said of the order, and may be alike in all it goes by. The ids of the
  /// rows that have caused them tell it then. So it is no reason to ask for anything; it is only listed.
  Tie
  /// They stand in one place, and nothing tells them apart there, whatever the rows have: this is why. The way
  /// out is to give them different places.
  Level(@order.Level)
  /// What is said is no order: this is why.
  Against(@order.Against)
  /// There are more cases than are looked at. Whether they meet is not known, and so it is asked for.
  TooMany
  /// One of them goes by something of which it is not known what that is: this.
  Strange(String)
}

///|
/// Which reason it is, whatever goes with it.
fn Why::kind(self : Why) -> Int32 {
  match self {
    Meet => 0
    Handed => 1
    Rows => 2
    Birth(_) => 3
    Tie => 4
    Level(_) => 5
    TooMany => 6
    Strange(_) => 7
    Against(_) => 8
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
/// Which two it is, without the case.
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
  let roots = "when \{self.roots.join(", or when ")}"
  let in_ = "\{roots}, they meet in \{self.at.join(", ")}\{self.for_example()}"
  let whose = "of the pen of \{self.whose.map(all => all.join(" or ")).join(", and of that of ")}"
  let unsaid = match self.idle {
    [] => "\{in_}, and nothing says which is first"
    [pen] =>
      "\{in_}, and nothing says which is first: the pen of \{pen} has no say there"
    pens =>
      "\{in_}, and nothing says which is first: the pens of \{pens.join(" and of ")} have no say there"
  }
  match self.why {
    Meet =>
      if self.a == self.b {
        "\{unsaid}. Say it with in_turn(by=..) \{whose}, by a column of what causes them"
      } else {
        "\{unsaid}. Say it with in_turn(place=..) \{whose} on both"
      }
    Rows => "\{unsaid}. Say it with through=, by rows_in_turn(..) \{whose}"
    // It is there before any rule has its turn, and what it holds is told by a function, which nobody can look into.
    Handed =>
      "\{in_}. What a decision hands over is not seen before it is done, so it cannot be told that this is another row. Let the birth of that row cause the rule, or let the rule take only the rows that were there before (rows=OnlyOld), or look for its row by a key, or among rows of a kind, that the decision does not hand over"
    Birth(columns) =>
      "\{in_}, and only for what the new row is born with: the rule that makes it changes \{columns} at once. Let it be born with what it is in the end, and no order has to be said"
    Tie =>
      "\{in_}, and may be alike in all that in_turn goes by. The ids of the rows that have caused them tell then which is first"
    Level(level) =>
      "\{in_}, and stand in one place, where nothing tells which is first: \{text_of(level)}. Give them different places with in_turn(place=..)"
    Against(Pens(_, _, pen, other)) =>
      "\{roots}, the pen of \{pen} says one thing of which is first, and that of \{other} another, and both have a say. Let in_turn say the same of both"
    Against(By(_, pen, other)) =>
      "\{roots}, it goes by one thing among some rules and by another among others: that is what the pens of \{pen} and of \{other} say of it, and so there may be some that each come before the next, and the last before the first. Let in_turn go by the same with both pens, or give the rules different places"
    Against(Round(all)) =>
      "\{roots}, each of these is said to come before the next, and the last before the first: \{all.join(", ")}. Let the places of in_turn go one way"
    TooMany =>
      "\{roots}, there are more cases of how the two come about than are looked at, so it is not known whether they meet. Say which is first with in_turn"
    Strange(what) =>
      "\{roots}, it is not known what this goes by, so it is not known whether they meet (\{what}). Say which is first with in_turn"
  }
}

///|
/// A case in which they meet, in words.
fn Meeting::for_example(self : Meeting) -> String {
  if self.when_ is [] {
    ""
  } else {
    ", for example where \{self.when_.join(" and ")}"
  }
}

///|
/// What a name stands for, in words. `name` is one of this world, whatever has been said to be one with it since.
fn World::say(self : World, name : String, entity~ : String = "row") -> String {
  if is_any(name) {
    return "one that is not told"
  }
  if name.has_prefix("=") {
    return name[1:].to_owned()
  }
  if self.kids.get(name) is Some((row, tag)) {
    let column = match tag.find("@") {
      Some(at) => tag[:at].to_owned()
      None => tag
    }
    return "\{column} of \{self.say(row)}"
  }
  for head, all in self.terms {
    for one in all {
      if one.1 == name {
        return self.say_term(name, head, one.0)
      }
    }
  }
  let entity = self.rows.get(name).unwrap_or(entity)
  let long = self.long_of.get(name).unwrap_or(name)
  let begins = (word : String) => long.has_prefix(word)
  if begins("?in ") {
    "$\{long[4:]}"
  } else if long == "?me0" || long == "?me" {
    "me"
  } else if begins("?me") {
    "the \{entity} of the caller"
  } else if begins("?event") || begins("?start") {
    "the \{entity} it begins with"
  } else if begins("?decided ") {
    if long.has_suffix(" b") {
      "another \{entity} of the decision"
    } else {
      "the \{entity} of the decision"
    }
  } else if begins("?handed ") {
    "the \{entity} of the decision"
  } else if begins("?item ") {
    "a \{entity} of the set"
  } else if begins("?new ") {
    "the \{entity} made in the layer before"
  } else if begins("?born ") {
    "the \{entity} made there"
  } else if begins("?of ") {
    "the \{entity} the set is of"
  } else {
    "a \{entity}"
  }
}

///|
/// What is made of these parts.
fn World::say_term(
  self : World,
  name : String,
  head : String,
  parts : Array[String],
) -> String {
  let parts = parts.map(p => self.say(p)).join(", ")
  match self.rows.get(name) {
    Some(entity) =>
      if head.has_prefix("other key ") {
        "another \{entity} by the same key (\{parts})"
      } else if head.has_prefix("child ") {
        "a \{entity} of \{parts}"
      } else {
        "the \{entity} by the key (\{parts})"
      }
    None => if parts == "" { head } else { "\{head}(\{parts})" }
  }
}

///|
/// The place in words.
fn World::say_place(self : World, at : Place) -> String {
  let parts = (name : String) => {
    self.names.get(name).map_or([], all => all.map(p => self.say(p)))
  }
  match at {
    Cell(row, column) =>
      if is_any(row.id) {
        "\{row.entity}.\{column}"
      } else {
        "\{row.entity}.\{column} of \{self.say(row.id, entity=row.entity)}"
      }
    There(row) =>
      if is_any(row.id) {
        "whether a \{row.entity} is there"
      } else {
        "whether \{self.say(row.id, entity=row.entity)} is there"
      }
    Key(entity, nth, name) => {
      let columns = match self.program.limits_of(entity) {
        Some({ keys, .. }) if keys.get(nth) is Some(plan) => plan.columns
        _ => []
      }
      let values = parts(name)
      let all = if values.length() == columns.length() {
        columns.mapi((i, column) => "\{column}: \{values[i]}")
      } else {
        columns
      }
      "the key of \{entity} (\{all.join(", ")})"
    }
    Next(entity, column, name) =>
      match parts(name) {
        [] => "the next number \{entity}.\{column}"
        all => "the next number \{entity}.\{column} (\{all.join(", ")})"
      }
  }
}

///|
/// What has been taken to hold, in words, each thing once. That a row is there is what everybody takes for granted, and
/// is not told.
fn World::say_all(self : World) -> Array[String] {
  let out = []
  for one in self.said {
    let (choice, yes) = one
    let not = if yes { "" } else { "not " }
    let line = match choice {
      Same(a, b) => {
        let (a, b) = (self.say(a), self.say(b))
        if a == b {
          "\{a} is \{not}the same for both"
        } else {
          "\{a} is \{not}\{b}"
        }
      }
      Less(a, b) => "\{self.say(a)} is \{not}less than \{self.say(b)}"
      Stands(_, _) if yes => continue
      Stands(a, _) => "\{self.say(a)} is not there"
    }
    if !out.contains(line) {
      out.push(line)
    }
  }
  out
}
