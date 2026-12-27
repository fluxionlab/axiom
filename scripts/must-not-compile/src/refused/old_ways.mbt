///|
/// What a rule can no longer be said with: every rule stands in the wires of a module, whoever writes a row writes it
/// with the pen of its entity, and an order is said by a pen.
pub fn[V] old_ways(
  till : @m.Entity[Till],
  till_pen : @m.Pen[Till],
  h : @m.Host[Till, V],
  step : @m.Step[V],
  wires : @m.Wiring,
  source : @m.Source[V],
  effect : @m.Effect[Till, V],
  makes : @m.Appends[Till, Till],
  asks : @m.Asks[Till, @m.System],
  ctx : @m.Ctx[Till, @m.System],
  of_ : (@m.Event[Till, V]) -> @m.Expr[Till, V, @m.Id[Shop]],
  cases : (@m.Host[Till, V], @m.Event[Till, V]) -> @m.Cases[Till, V],
) -> Unit {
  let t = till.f
  let open = (r : @m.Host[Till, @m.Plain]) => r[t.open]
  let all = (r : @m.Raw[Till, V], _ : @m.Event[Till, V]) => r[t.open]
  // Rules are wired to an interaction and to a timer, and not a part of them.
  ignore(@m.interaction("I", who=@m.system, outcome=@m.done(), _ => (), does=(_, _) => [])) //! 4085
  ignore(@m.timer("T", of=till, at=t => t.at, while_=open, does=[])) //! 4085
  // An outcome of something outside is told to the row it was asked for.
  ignore(@m.process) //! 4021
  ignore(@m.turned_rules) //! 4021
  ignore(@m.late_rules) //! 4021
  // Which rule is first is said by a pen, around its cases, and so is which row.
  ignore(step.in_turn(place=1)) //! 4015
  ignore(step.after_above()) //! 4015
  ignore(step.counts_all()) //! 4015
  wires.on(source, [step], after=[source]) //! 4085
  ignore(@m.each(till, within=t.shop, of=of_, missing=nope, if_none=None, where_=all, order_by=[t.no.rising()], cases)) //! 4085
  ignore(@m.each(till, within=t.shop, of=of_, missing=nope, if_none=None, where_=all, any_order="any", cases)) //! 4085
  ignore(@m.each(till, within=t.shop, of=of_, missing=nope, if_none=None, where_=all, take=2, cases)) //! 4085
  // A row is declared, written and made with its pen.
  ignore(@m.entity) //! 4021
  ignore(@m.apply(effect)) //! 4021
  ignore(@m.born(till, _ => [])) //! 4021
  ignore(@m.or_born(till, [], [])) //! 4021
  ignore(makes.row([])) //! 4015
  ignore(ctx.numbered(makes, [])) //! 4015
  // A decision hands over what is to change as a row, and writes no version of another.
  ignore(asks.rewrites(till, t => [t.no.col()])) //! 4015 4028
  ignore(t.no.becomes(1)) //! 4015
  ignore(h.rewrite(1)) //! 4015
  // Whose a row turns out to be is told by a rule, which erases it with him: hiding it alone is no erasing.
  ignore(@m.contact) //! 4021
  ignore(@m.contact_without_accounts) //! 4021
}

///|
pub fn versions_of_a_decision(new : @m.Rewrites[Till, Till]) -> Unit { //! 4032
  ignore(new)
}

///|
/// The text of an id is there for whoever has the id, and asks for nothing. What a policy shows of another row is shown,
/// whatever the policies over there say: there is nothing to be written for it.
pub fn asked_for_no_more(id : @m.Id[Till], t : Till) -> Unit {
  ignore(id.text(())) //! 4080
  ignore(t.no.see().even_if_hidden(why="it is on the door")) //! 4015
}

///|
/// That it is done tells of no state, and which were left out was asked for by nobody.
pub fn left_out_of_account(t : Till) -> Unit {
  ignore(@m.done(ignoring=[])) //! 4085
  ignore(t.no.ignored()) //! 4015
}
