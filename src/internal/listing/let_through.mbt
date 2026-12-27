///|
/// What an author has let through, by where it is, with the reason or that there is none. A new kind of it does not
/// compile until it is told here.
fn let_through(all : Array[@plan.LetThrough]) -> Array[Array[String]] {
  let out = []
  for one in all {
    let given = @plan.reason(one.why) is Some(_)
    let what = match one.what {
      // With its reason it is told with the type.
      NotPersonal | PointsElsewhere(_) if given && one.at_type => continue
      // And this with who asks.
      NoLongerCounts(_) if given => continue
      // Nothing is let through by a rule that has nothing to do in some case.
      Skipped if given => continue
      NotPersonal => "it is said not to be personal"
      PointsElsewhere(to) =>
        "it points at a \{to} by a reference that can change, and no row tells that it has"
      NoLongerCounts(codes) =>
        "one who no longer counts is let through, for \{codes.map(@words.told).join(", ")}"
      AsBefore(entity, []) =>
        "what is needed of a \{entity} is asked of it as it was before, though this may change it"
      AsBefore(entity, columns) =>
        "\{entity}.\{columns.map(@words.told).join(", ")} is taken as it was before, though this may change it"
      RowsAsBefore(entity) =>
        "it goes by which \{entity} rows were there before, though another rule may change that"
      MayGrow(entity) =>
        "it goes by every \{entity} there is, and one that follows from it may come in"
      AnyOrder(entity) =>
        "which \{entity} is first is left open where they do not meet"
      AnyFew(entity, count) =>
        "\{count} of the \{entity} rows are taken, whichever they are"
      WrittenOver(entity, column) =>
        "what others have made of \{entity}.\{@words.told(column)} in between is lost"
      NotCopied(column) =>
        "\{@words.told(column)} is not copied with the rest of its group"
      NeverAsked => "the other side is never asked what became of a request"
      OnlyKeptWhereTurned =>
        "an answer that says the opposite of the one before it is only kept"
      NobodyLooks => "what could not be done is only kept, and nobody is told"
      NeverSignsUp => "whoever it is never turns out to have an account"
      SaidByAnother => "which account he has, another says and not he himself"
      ShownThoughHidden(column) =>
        "\{column} is shown although the row it is of may be hidden from him"
      HoweverLate => "it goes by the moment it is done, however late that is"
      Skipped => "in one case it does nothing"
    }
    let line = ["\{place(one.at)}: \{what}, \{@words.because(one.why)}"]
    if !out.contains(line) {
      out.push(line)
    }
  }
  out
}
