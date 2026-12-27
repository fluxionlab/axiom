///|
/// Personal data, secrets and the owners of both, declared as they may not be.
pub struct Card {
  by : @m.Field[Card, @m.Id[User], @m.Stamped]
  helper : @m.Field[Card, @m.Points[User]?, @m.Mutable]
  last : @m.Field[Card, @m.Id[User]?, @m.Link]
  text : @m.Field[Card, @m.Personal[String], @m.Fixed]
  code : @m.Field[Card, @m.Secret[String], @m.Fixed]
  due : @m.Field[Card, @m.Time?, @m.Fixed]
  sum : @m.Field[Card, Int64, @m.Fixed]
}

///|
pub fn owners(
  c : @m.Columns[Card],
  f : Card,
  computed : @m.Field[Card, @m.Id[User], @m.Derived],
) -> Unit {
  let words = @m.text(least=0, most=9)
  // Whose it is goes along what never changes.
  ignore(c.held_by(f.text, f.helper)) //! 4014 4018
  ignore(c.held_by(f.text, computed)) //! 4018
  ignore(c.shared_with(f.text, computed)) //! 4018
  // Where the reference may be absent, that is written.
  ignore(c.held_by(f.text, f.last)) //! 4014 4018
  // Only one who can see it may see it once: the owner is no matter of `written_once`.
  ignore(c.held_by(f.text, f.helper.written_once())) //! 4018
  // What is not marked as personal is nobody's.
  ignore(c.held_by(f.code, f.by)) //! 4018
  // Whose a column of another row is, is said there.
  let phone = f.by.then(user.f.phone)
  ignore(c.held_by(phone, f.by)) //! 4018
  ignore(c.held_by_itself(phone)) //! 4018
  ignore(c.shared_with(phone, f.by)) //! 4018
  // Only a state erases.
  ignore(c.erases(f.text, on=[])) //! 4014 4018
  // A mark is part of the type.
  let _ : @m.Field[Card, String, @m.Fixed] = c.col("p", @m.personal(words)) //! 4014
  // And is not taken off by saying that it is not personal.
  let _ : @m.Field[Card, String, @m.Fixed] = c.col("q", @m.not_personal(@m.personal(words))) //! 4014
}

///|
pub fn erased() -> @m.Personal[String] {
  // Only the kernel erases.
  Erased //! 4036
}

///|
pub fn data(h : @m.Host[Card, @m.Plain], f : Card) -> Unit {
  // What holds after it was erased has to be said.
  ignore(h[f.text].equals(@m.lit("a"))) //! 4014 4018 4018
  ignore(h[f.text].contains(@m.lit("a"))) //! 4014
  // A secret is compared with a secret, never with plain text.
  ignore(h[f.code].equals(@m.lit("a"))) //! 4014 4018
  // What holds where there is no value has to be said.
  ignore(h[f.due].less(h.now())) //! 4014 4018
  ignore(h[f.due].equals(h.now())) //! 4014 4018
  // What a division by zero gives has to be said.
  ignore(h[f.sum].over(h[f.sum], round=Down)) //! 4086
  // Texts have no order and no sum.
  let a : @m.Expr[Card, @m.Plain, String] = @m.lit("a")
  ignore(a.less(a)) //! 4018
  ignore(a.more(a)) //! 4018
  ignore(a.at_most(a)) //! 4018
  ignore(a.at_least(a)) //! 4018
  ignore(a.times(@m.lit(2L))) //! 4018
  ignore(a.over(@m.lit(2L), round=Down, if_zero=a)) //! 4018
  ignore(a.same_choice(a)) //! 4018
}

///|
priv struct Pupil {
  name : @m.Field[Pupil, @m.Personal[String?], @m.Mutable]
  number : @m.Field[Pupil, Int64, @m.Fixed]
  notes : @m.Field[Pupil, Int64, @m.Derived]
}

///|
priv struct Letter {
  words : @m.Field[Letter, @m.Personal[String], @m.Told]
  who : @m.Field[Letter, @m.Id[Pupil], @m.Told]
  maybe : @m.Field[Letter, @m.Id[Pupil]?, @m.Told]
  number : @m.Field[Letter, Int64, @m.Told]
}

///|
/// Whose what was reported is: somebody it names, or who has a key that is in it.
fn letters(
  i : @m.Asks[Letter, @m.System],
  l : Letter,
  pupil : @m.Entity[Pupil],
) -> Unit {
  ignore(i.held_by(l.words, l.who))
  ignore(i.held_by(l.words, l.number)) //! 4014 4018
  ignore(i.held_by(l.words, l.maybe)) //! 4014 4018
  ignore(i.held_by(l.words, pupil.f.number)) //! 4014 4018
  ignore(i.held_by_one(l.words, pupil, by=p => [p.number.told_by(l.number)]))
  ignore(i.held_by_one(l.words, pupil, by=p => [p.name.told_by(l.number)])) //! 4014
  ignore(i.held_by_one(l.words, pupil, by=p => [p.notes.told_by(l.number)])) //! 4018
}

///|
/// What somebody outside answers with is no row of ours.
fn receipts(
  r : @m.Receipt[Card, Letter],
  l : Card,
  g : @m.Group[Pupil],
  user : @m.Name[User],
) -> Unit {
  ignore(r.col("n", @m.int))
  ignore(r.derived("n", @m.int)) //! 4015
  ignore(r.kept("n", @m.int, starts=0)) //! 4015
  ignore(r.mutable("n", @m.int)) //! 4015
  ignore(r.sequence("n", within=[])) //! 4015
  ignore(r.caller("n", user)) //! 4015
  ignore(r.refers("n", user))
  ignore(r.refers("n", user, on_remove=@m.RemoveToo)) //! 4085
  ignore(r.state("n", all=[], born=[])) //! 4015
  // Whose it is is told by what refers to him: in the answer, or in the row that was sent for.
  let words = r.col("w", @m.personal(@m.text(least=0, most=9)))
  let who = r.refers("who", user)
  ignore(r.held_by(words, who))
  ignore(r.held_by_host(words, l.by))
  ignore(r.held_by(words, l.by)) //! 4014 4018
  ignore(r.held_by_host(words, who)) //! 4014 4018
  ignore(r.held_by(words, r.col("n", @m.int))) //! 4014 4018
  ignore(r.held_by(who, who)) //! 4014 4018
  ignore(r.held_by_itself(r.col("n", @m.int))) //! 4018
  ignore(r.held_by_host(words, l.helper)) //! 4014 4018
  ignore(r.shared_with(words, who)) //! 4015
  let some = r.group("some", g)
  ignore(r.group_held_by_host(some, l.by))
  ignore(some.held_by(l.by)) //! 4014 4018
  ignore(r.group_held_by_host(some, who)) //! 4014 4018
}
