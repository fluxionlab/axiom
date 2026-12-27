///|
/// Something a listing tells that a reader may not know how to read.
#derive(Eq, Debug)
pub(all) enum Topic {
  Personal
  OnRecord
  Secret
  /// A secret that somebody besides its owner may see.
  SecretShared
  Shared
  NotPersonal
  ErasedOn
  /// Personal data in what is reported, kept before it is done.
  PutDown
  /// What has happened outside and is told of.
  Reported
  /// Rows of which no two overlap in time.
  Overlap
  /// A condition that asks the caller.
  Condition
  /// In which states somebody no longer counts.
  Stops
  AlwaysCounts
  /// A narrower group of a kind of caller.
  Only
  /// Let through although he no longer counts.
  Waived
  /// What counts where there is no value.
  IfNone
  /// What counts after it was erased.
  IfErased
  /// A named row may be anybody's.
  Anyones
  /// A named row has to be his own.
  HisOwn
  /// A row looked up by some of its columns.
  FoundBy
  Locks
  Refusals
  Remark
}

///|
/// Tells plans in words and keeps what it told of, so that the head of a listing explains that and
/// nothing else. Looking for the words in the text would take those of an author for its own.
pub struct Teller {
  priv topics : Array[Topic]
}

///|
pub fn Teller::new() -> Teller {
  { topics: [], }
}

///|
pub fn Teller::note(self : Teller, topic : Topic) -> Unit {
  if !self.topics.contains(topic) {
    self.topics.push(topic)
  }
}

///|
pub fn Teller::told_of(self : Teller, topic : Topic) -> Bool {
  self.topics.contains(topic)
}

///|
/// A remark of the kernel, at the end of a line.
pub fn Teller::remark(self : Teller, what : String) -> String {
  self.note(Remark)
  "   [\{what}]"
}

///|
/// A value an author chose, as it is where all of it is a word, or else between quotes.
pub fn told(text : String) -> String {
  let word = !text.is_empty() &&
    text
    .iter()
    .all(c => {
      c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_' | '-' | '.') ||
      c > '\u{BF}'
    }) &&
    @text.is_plain(text)
  if word {
    text
  } else {
    @text.quoted(text)
  }
}
