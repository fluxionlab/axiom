// Which column may stand where, for every mark and every bound: a line without a number has to
// compile, and one with it is refused for that bound alone.

///|
pub struct Marked {
  fixed : @m.Field[Marked, Int64, @m.Fixed]
  link : @m.Field[Marked, Int64, @m.Link]
  mutable : @m.Field[Marked, Int64, @m.Mutable]
  kept : @m.Field[Marked, Int64, @m.Kept]
  staged : @m.Field[Marked, Int64, @m.Staged]
  stamped : @m.Field[Marked, Int64, @m.Stamped]
  derived : @m.Field[Marked, Int64, @m.Derived]
  past_fixed : @m.Field[Marked, Int64, @m.Walked[@m.Fixed]]
  past_link : @m.Field[Marked, Int64, @m.Walked[@m.Link]]
  past_mutable : @m.Field[Marked, Int64, @m.Walked[@m.Mutable]]
  past_kept : @m.Field[Marked, Int64, @m.Walked[@m.Kept]]
  past_staged : @m.Field[Marked, Int64, @m.Walked[@m.Staged]]
  past_stamped : @m.Field[Marked, Int64, @m.Walked[@m.Stamped]]
  past_derived : @m.Field[Marked, Int64, @m.Walked[@m.Derived]]
  past_now : @m.Field[Marked, Int64, @m.Walked[@m.WalkedNow]]
  past_present : @m.Field[Marked, Int64, @m.Walked[@m.Present[@m.Link]]]
  now : @m.Field[Marked, Int64, @m.WalkedNow]
  there_link : @m.Field[Marked, Int64, @m.Present[@m.Link]]
  there_stamped : @m.Field[Marked, Int64, @m.Present[@m.Stamped]]
  there_past : @m.Field[Marked, Int64, @m.Present[@m.Walked[@m.Link]]]
  once : @m.Field[Marked, Int64, @m.Once]
  told : @m.Field[Marked, Int64, @m.Told]
  way : @m.Field[Marked, Int64, @m.Way[Unit]]
  found : @m.Field[Marked, Int64, @m.Found]
}

///|
pub fn[E, T, K : @m.Anchor] bound_anchor(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_anchor(m : Marked) -> Unit {
  bound_anchor(m.fixed) //! 4018
  bound_anchor(m.link)
  bound_anchor(m.mutable) //! 4018
  bound_anchor(m.kept) //! 4018
  bound_anchor(m.staged) //! 4018
  bound_anchor(m.stamped)
  bound_anchor(m.derived) //! 4018
  bound_anchor(m.past_fixed) //! 4018
  bound_anchor(m.past_link)
  bound_anchor(m.past_mutable) //! 4018
  bound_anchor(m.past_kept) //! 4018
  bound_anchor(m.past_staged) //! 4018
  bound_anchor(m.past_stamped)
  bound_anchor(m.past_derived) //! 4018
  bound_anchor(m.past_now) //! 4018
  bound_anchor(m.past_present) //! 4018
  bound_anchor(m.now) //! 4018
  bound_anchor(m.there_link) //! 4018
  bound_anchor(m.there_stamped) //! 4018
  bound_anchor(m.there_past) //! 4018
  bound_anchor(m.once) //! 4018
  bound_anchor(m.told) //! 4018
  bound_anchor(m.way) //! 4018
  bound_anchor(m.found)
}

///|
pub fn[E, T, K : @m.Ties] bound_ties(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_ties(m : Marked) -> Unit {
  bound_ties(m.fixed) //! 4018
  bound_ties(m.link)
  bound_ties(m.mutable) //! 4018
  bound_ties(m.kept) //! 4018
  bound_ties(m.staged) //! 4018
  bound_ties(m.stamped)
  bound_ties(m.derived) //! 4018
  bound_ties(m.past_fixed) //! 4018
  bound_ties(m.past_link)
  bound_ties(m.past_mutable) //! 4018
  bound_ties(m.past_kept) //! 4018
  bound_ties(m.past_staged) //! 4018
  bound_ties(m.past_stamped)
  bound_ties(m.past_derived) //! 4018
  bound_ties(m.past_now) //! 4018
  bound_ties(m.past_present) //! 4018
  bound_ties(m.now) //! 4018
  bound_ties(m.there_link)
  bound_ties(m.there_stamped)
  bound_ties(m.there_past)
  bound_ties(m.once) //! 4018
  bound_ties(m.told) //! 4018
  bound_ties(m.way) //! 4018
  bound_ties(m.found) //! 4018
}

///|
pub fn[E, T, K : @m.NamesHim] bound_names_him(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_names_him(m : Marked) -> Unit {
  bound_names_him(m.fixed) //! 4018
  bound_names_him(m.link) //! 4018
  bound_names_him(m.mutable) //! 4018
  bound_names_him(m.kept) //! 4018
  bound_names_him(m.staged) //! 4018
  bound_names_him(m.stamped) //! 4018
  bound_names_him(m.derived) //! 4018
  bound_names_him(m.past_fixed) //! 4018
  bound_names_him(m.past_link)
  bound_names_him(m.past_mutable) //! 4018
  bound_names_him(m.past_kept) //! 4018
  bound_names_him(m.past_staged) //! 4018
  bound_names_him(m.past_stamped)
  bound_names_him(m.past_derived) //! 4018
  bound_names_him(m.past_now) //! 4018
  bound_names_him(m.past_present) //! 4018
  bound_names_him(m.now) //! 4018
  bound_names_him(m.there_link) //! 4018
  bound_names_him(m.there_stamped) //! 4018
  bound_names_him(m.there_past) //! 4018
  bound_names_him(m.once) //! 4018
  bound_names_him(m.told)
  bound_names_him(m.way) //! 4018
  bound_names_him(m.found)
}

///|
pub fn[E, T, K : @m.Shares] bound_shares(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_shares(m : Marked) -> Unit {
  bound_shares(m.fixed) //! 4018
  bound_shares(m.link)
  bound_shares(m.mutable) //! 4018
  bound_shares(m.kept) //! 4018
  bound_shares(m.staged) //! 4018
  bound_shares(m.stamped)
  bound_shares(m.derived) //! 4018
  bound_shares(m.past_fixed) //! 4018
  bound_shares(m.past_link)
  bound_shares(m.past_mutable) //! 4018
  bound_shares(m.past_kept) //! 4018
  bound_shares(m.past_staged) //! 4018
  bound_shares(m.past_stamped)
  bound_shares(m.past_derived) //! 4018
  bound_shares(m.past_now) //! 4018
  bound_shares(m.past_present) //! 4018
  bound_shares(m.now) //! 4018
  bound_shares(m.there_link)
  bound_shares(m.there_stamped)
  bound_shares(m.there_past)
  bound_shares(m.once)
  bound_shares(m.told) //! 4018
  bound_shares(m.way) //! 4018
  bound_shares(m.found) //! 4018
}

///|
pub fn[E, T, K : @m.Groups] bound_groups(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_groups(m : Marked) -> Unit {
  bound_groups(m.fixed) //! 4018
  bound_groups(m.link)
  bound_groups(m.mutable) //! 4018
  bound_groups(m.kept) //! 4018
  bound_groups(m.staged) //! 4018
  bound_groups(m.stamped)
  bound_groups(m.derived) //! 4018
  bound_groups(m.past_fixed) //! 4018
  bound_groups(m.past_link) //! 4018
  bound_groups(m.past_mutable) //! 4018
  bound_groups(m.past_kept) //! 4018
  bound_groups(m.past_staged) //! 4018
  bound_groups(m.past_stamped) //! 4018
  bound_groups(m.past_derived) //! 4018
  bound_groups(m.past_now) //! 4018
  bound_groups(m.past_present) //! 4018
  bound_groups(m.now) //! 4018
  bound_groups(m.there_link)
  bound_groups(m.there_stamped)
  bound_groups(m.there_past) //! 4018
  bound_groups(m.once) //! 4018
  bound_groups(m.told) //! 4018
  bound_groups(m.way) //! 4018
  bound_groups(m.found) //! 4018
}

///|
pub fn[E, T, K : @m.Behind] bound_behind(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_behind(m : Marked) -> Unit {
  bound_behind(m.fixed) //! 4018
  bound_behind(m.link)
  bound_behind(m.mutable) //! 4018
  bound_behind(m.kept) //! 4018
  bound_behind(m.staged) //! 4018
  bound_behind(m.stamped)
  bound_behind(m.derived) //! 4018
  bound_behind(m.past_fixed) //! 4018
  bound_behind(m.past_link) //! 4018
  bound_behind(m.past_mutable) //! 4018
  bound_behind(m.past_kept) //! 4018
  bound_behind(m.past_staged) //! 4018
  bound_behind(m.past_stamped) //! 4018
  bound_behind(m.past_derived) //! 4018
  bound_behind(m.past_now) //! 4018
  bound_behind(m.past_present) //! 4018
  bound_behind(m.now) //! 4018
  bound_behind(m.there_link) //! 4018
  bound_behind(m.there_stamped) //! 4018
  bound_behind(m.there_past) //! 4018
  bound_behind(m.once) //! 4018
  bound_behind(m.told) //! 4018
  bound_behind(m.way) //! 4018
  bound_behind(m.found) //! 4018
}

///|
pub fn[E, T, K : @m.AtBirth] bound_at_birth(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_at_birth(m : Marked) -> Unit {
  bound_at_birth(m.fixed)
  bound_at_birth(m.link)
  bound_at_birth(m.mutable)
  bound_at_birth(m.kept) //! 4018
  bound_at_birth(m.staged) //! 4018
  bound_at_birth(m.stamped) //! 4018
  bound_at_birth(m.derived) //! 4018
  bound_at_birth(m.past_fixed) //! 4018
  bound_at_birth(m.past_link) //! 4018
  bound_at_birth(m.past_mutable) //! 4018
  bound_at_birth(m.past_kept) //! 4018
  bound_at_birth(m.past_staged) //! 4018
  bound_at_birth(m.past_stamped) //! 4018
  bound_at_birth(m.past_derived) //! 4018
  bound_at_birth(m.past_now) //! 4018
  bound_at_birth(m.past_present) //! 4018
  bound_at_birth(m.now) //! 4018
  bound_at_birth(m.there_link) //! 4018
  bound_at_birth(m.there_stamped) //! 4018
  bound_at_birth(m.there_past) //! 4018
  bound_at_birth(m.once) //! 4018
  bound_at_birth(m.told)
  bound_at_birth(m.way)
  bound_at_birth(m.found)
}

///|
pub fn[E, T, K : @m.Own] bound_own(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_own(m : Marked) -> Unit {
  bound_own(m.fixed)
  bound_own(m.link)
  bound_own(m.mutable)
  bound_own(m.kept)
  bound_own(m.staged)
  bound_own(m.stamped)
  bound_own(m.derived)
  bound_own(m.past_fixed) //! 4018
  bound_own(m.past_link) //! 4018
  bound_own(m.past_mutable) //! 4018
  bound_own(m.past_kept) //! 4018
  bound_own(m.past_staged) //! 4018
  bound_own(m.past_stamped) //! 4018
  bound_own(m.past_derived) //! 4018
  bound_own(m.past_now) //! 4018
  bound_own(m.past_present) //! 4018
  bound_own(m.now) //! 4018
  bound_own(m.there_link) //! 4018
  bound_own(m.there_stamped) //! 4018
  bound_own(m.there_past) //! 4018
  bound_own(m.once) //! 4018
  bound_own(m.told)
  bound_own(m.way)
  bound_own(m.found)
}

///|
pub fn[E, T, K : @m.Stored] bound_stored(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_stored(m : Marked) -> Unit {
  bound_stored(m.fixed)
  bound_stored(m.link)
  bound_stored(m.mutable)
  bound_stored(m.kept)
  bound_stored(m.staged)
  bound_stored(m.stamped)
  bound_stored(m.derived) //! 4018
  bound_stored(m.past_fixed) //! 4018
  bound_stored(m.past_link) //! 4018
  bound_stored(m.past_mutable) //! 4018
  bound_stored(m.past_kept) //! 4018
  bound_stored(m.past_staged) //! 4018
  bound_stored(m.past_stamped) //! 4018
  bound_stored(m.past_derived) //! 4018
  bound_stored(m.past_now) //! 4018
  bound_stored(m.past_present) //! 4018
  bound_stored(m.now) //! 4018
  bound_stored(m.there_link) //! 4018
  bound_stored(m.there_stamped) //! 4018
  bound_stored(m.there_past) //! 4018
  bound_stored(m.once) //! 4018
  bound_stored(m.told) //! 4018
  bound_stored(m.way) //! 4018
  bound_stored(m.found) //! 4018
}

///|
pub fn[E, T, K : @m.InRule] bound_in_rule(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_in_rule(m : Marked) -> Unit {
  bound_in_rule(m.fixed)
  bound_in_rule(m.link)
  bound_in_rule(m.mutable)
  bound_in_rule(m.kept)
  bound_in_rule(m.staged)
  bound_in_rule(m.stamped)
  bound_in_rule(m.derived)
  bound_in_rule(m.past_fixed)
  bound_in_rule(m.past_link)
  bound_in_rule(m.past_mutable)
  bound_in_rule(m.past_kept)
  bound_in_rule(m.past_staged)
  bound_in_rule(m.past_stamped)
  bound_in_rule(m.past_derived)
  bound_in_rule(m.past_now) //! 4018
  bound_in_rule(m.past_present) //! 4018
  bound_in_rule(m.now) //! 4018
  bound_in_rule(m.there_link) //! 4018
  bound_in_rule(m.there_stamped) //! 4018
  bound_in_rule(m.there_past) //! 4018
  bound_in_rule(m.once) //! 4018
  bound_in_rule(m.told)
  bound_in_rule(m.way)
  bound_in_rule(m.found)
}

///|
pub fn[E, T, K : @m.InEvent] bound_in_event(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_in_event(m : Marked) -> Unit {
  bound_in_event(m.fixed)
  bound_in_event(m.link)
  bound_in_event(m.mutable)
  bound_in_event(m.kept)
  bound_in_event(m.staged)
  bound_in_event(m.stamped)
  bound_in_event(m.derived) //! 4018
  bound_in_event(m.past_fixed)
  bound_in_event(m.past_link)
  bound_in_event(m.past_mutable)
  bound_in_event(m.past_kept)
  bound_in_event(m.past_staged)
  bound_in_event(m.past_stamped)
  bound_in_event(m.past_derived) //! 4018
  bound_in_event(m.past_now) //! 4018
  bound_in_event(m.past_present) //! 4018
  bound_in_event(m.now) //! 4018
  bound_in_event(m.there_link) //! 4018
  bound_in_event(m.there_stamped) //! 4018
  bound_in_event(m.there_past) //! 4018
  bound_in_event(m.once) //! 4018
  bound_in_event(m.told)
  bound_in_event(m.way)
  bound_in_event(m.found)
}

///|
pub fn[E, T, K : @m.Readable] bound_readable(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_readable(m : Marked) -> Unit {
  bound_readable(m.fixed)
  bound_readable(m.link)
  bound_readable(m.mutable)
  bound_readable(m.kept)
  bound_readable(m.staged)
  bound_readable(m.stamped)
  bound_readable(m.derived)
  bound_readable(m.past_fixed)
  bound_readable(m.past_link)
  bound_readable(m.past_mutable)
  bound_readable(m.past_kept)
  bound_readable(m.past_staged)
  bound_readable(m.past_stamped)
  bound_readable(m.past_derived)
  bound_readable(m.past_now) //! 4018
  bound_readable(m.past_present) //! 4018
  bound_readable(m.now)
  bound_readable(m.there_link) //! 4018
  bound_readable(m.there_stamped) //! 4018
  bound_readable(m.there_past) //! 4018
  bound_readable(m.once) //! 4018
  bound_readable(m.told)
  bound_readable(m.way)
  bound_readable(m.found)
}

///|
pub fn[E, T, K : @m.InPayload] bound_in_payload(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_in_payload(m : Marked) -> Unit {
  bound_in_payload(m.fixed) //! 4018
  bound_in_payload(m.link) //! 4018
  bound_in_payload(m.mutable) //! 4018
  bound_in_payload(m.kept) //! 4018
  bound_in_payload(m.staged) //! 4018
  bound_in_payload(m.stamped) //! 4018
  bound_in_payload(m.derived) //! 4018
  bound_in_payload(m.past_fixed) //! 4018
  bound_in_payload(m.past_link) //! 4018
  bound_in_payload(m.past_mutable) //! 4018
  bound_in_payload(m.past_kept) //! 4018
  bound_in_payload(m.past_staged) //! 4018
  bound_in_payload(m.past_stamped) //! 4018
  bound_in_payload(m.past_derived) //! 4018
  bound_in_payload(m.past_now) //! 4018
  bound_in_payload(m.past_present) //! 4018
  bound_in_payload(m.now) //! 4018
  bound_in_payload(m.there_link) //! 4018
  bound_in_payload(m.there_stamped) //! 4018
  bound_in_payload(m.there_past) //! 4018
  bound_in_payload(m.once) //! 4018
  bound_in_payload(m.told)
  bound_in_payload(m.way)
  bound_in_payload(m.found)
}

///|
pub fn[E, T, K : @m.Settable] bound_settable(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_settable(m : Marked) -> Unit {
  bound_settable(m.fixed) //! 4018
  bound_settable(m.link) //! 4018
  bound_settable(m.mutable)
  bound_settable(m.kept)
  bound_settable(m.staged) //! 4018
  bound_settable(m.stamped) //! 4018
  bound_settable(m.derived) //! 4018
  bound_settable(m.past_fixed) //! 4018
  bound_settable(m.past_link) //! 4018
  bound_settable(m.past_mutable) //! 4018
  bound_settable(m.past_kept) //! 4018
  bound_settable(m.past_staged) //! 4018
  bound_settable(m.past_stamped) //! 4018
  bound_settable(m.past_derived) //! 4018
  bound_settable(m.past_now) //! 4018
  bound_settable(m.past_present) //! 4018
  bound_settable(m.now) //! 4018
  bound_settable(m.there_link) //! 4018
  bound_settable(m.there_stamped) //! 4018
  bound_settable(m.there_past) //! 4018
  bound_settable(m.once) //! 4018
  bound_settable(m.told) //! 4018
  bound_settable(m.way) //! 4018
  bound_settable(m.found) //! 4018
}

///|
pub fn[E, T, K : @m.Varies] bound_varies(_f : @m.Field[E, T, K]) -> Unit {

}

///|
pub fn marks_varies(m : Marked) -> Unit {
  bound_varies(m.fixed) //! 4018
  bound_varies(m.link) //! 4018
  bound_varies(m.mutable)
  bound_varies(m.kept)
  bound_varies(m.staged)
  bound_varies(m.stamped) //! 4018
  bound_varies(m.derived)
  bound_varies(m.past_fixed) //! 4018
  bound_varies(m.past_link) //! 4018
  bound_varies(m.past_mutable) //! 4018
  bound_varies(m.past_kept) //! 4018
  bound_varies(m.past_staged) //! 4018
  bound_varies(m.past_stamped) //! 4018
  bound_varies(m.past_derived) //! 4018
  bound_varies(m.past_now) //! 4018
  bound_varies(m.past_present) //! 4018
  bound_varies(m.now) //! 4018
  bound_varies(m.there_link) //! 4018
  bound_varies(m.there_stamped) //! 4018
  bound_varies(m.there_past) //! 4018
  bound_varies(m.once) //! 4018
  bound_varies(m.told) //! 4018
  bound_varies(m.way) //! 4018
  bound_varies(m.found) //! 4018
}
