///|
/// What a policy shows of a row its references lead to, where no policy of that entity is sure to show it to him: he
/// sees it all the same. The author has written it so, and whoever goes through the listing has to know. Of an entity
/// that has no policy there is nothing to tell, for no row of it is hidden from anybody.
fn shown_there(policies : Array[@plan.PolicyPlan]) -> Array[Array[String]] {
  let out = []
  for p in policies {
    for s in p.shows {
      guard s.path.hops is [_, ..] else { continue }
      let there = s.path.ends_in()
      let own = policies.filter(q => q.entity == there && !q.only_to_exclude)
      if own is [] || own.iter().any(q => surely_shows(q, s.path.column, p.who)) {
        continue
      }
      let line = [
        "\{p.name}: \{s.path.text()}, also of a \{there} that no policy of \{there} shows him",
      ]
      if !out.contains(line) {
        out.push(line)
      }
    }
  }
  out
}

///|
/// It shows this column of every row, to all whom `who` takes in.
fn surely_shows(
  p : @plan.PolicyPlan,
  column : String,
  who : @plan.WhoPlan,
) -> Bool {
  p.only_by is [] &&
  p.where_ is Lit(Bool(true)) &&
  p.shows.iter().any(s => s.path.hops is [] && s.path.column == column) &&
  (p.who.kind is Anyone || who.layers().contains(p.who))
}
