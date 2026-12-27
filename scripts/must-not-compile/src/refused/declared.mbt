///|
/// What the refused lines are about. All of this compiles.
pub struct User {
  name : @m.Field[User, String, @m.Fixed]
  active : @m.Field[User, Bool, @m.Mutable]
  phone : @m.Field[User, @m.Personal[String], @m.Mutable]
}

///|
pub let user_pen : @m.Pen[User] = @m.pen(@m.name("User"), c => {
  name: c.col("name", @m.not_personal(@m.text(least=1, most=80), why="a name to show")),
  active: c.mutable("active", @m.bool),
  phone: c.held_by_itself(
    c.mutable("phone", @m.personal(@m.text(least=0, most=20))),
  ),
})

///|
pub let user : @m.Entity[User] = user_pen.entity()

///|
pub struct Shop {
  owner : @m.Field[Shop, @m.Id[User], @m.Link]
  helper : @m.Field[Shop, @m.Points[User]?, @m.Mutable]
  parent : @m.Field[Shop, @m.Id[Shop]?, @m.Link]
  open : @m.Field[Shop, Bool, @m.Mutable]
}

///|
pub let shop_name : @m.Name[Shop] = @m.name("Shop")

///|
pub let shop_pen : @m.Pen[Shop] = @m.pen(shop_name, c => {
  owner: c.refers("owner_id", user.name),
  helper: c.mutable(
    "helper_id",
    @m.opt(@m.points_to(user.name, why="it is only who helps now")),
  ),
  parent: c.refers_opt("parent_id", shop_name),
  open: c.mutable("open", @m.bool),
})

///|
pub let shop : @m.Entity[Shop] = shop_pen.entity()

///|
pub struct Order {
  shop : @m.Field[Order, @m.Id[Shop], @m.Link]
}

///|
pub let order_pen : @m.Pen[Order] = @m.pen(@m.name("Order"), c => {
  shop: c.refers("shop_id", shop.name),
})

///|
pub let order : @m.Entity[Order] = order_pen.entity()

///|
/// The same function says whose a row is for a policy and for a row named by a payload.
pub fn owns(
  s : @m.Line[Shop, @m.Reader],
  me : @m.Me[@m.Reader, User],
) -> @m.Expr[Shop, @m.Reader, Bool] {
  s[shop.f.owner].equals(me.id())
}

///|
pub let is_open : @m.Condition[Shop] = @m.condition("is_open", of=shop, s => {
  s[shop.f.open].equals(s[shop.f.owner.then(user.f.active)])
})

///|
/// Everything the marks let through, in one place.
pub fn[V] allowed(
  h : @m.Host[Order, V],
  l : @m.Line[Shop, @m.Reader],
  m : @m.Me[V, User],
  e : @m.Event[Order, Shop],
) -> Unit {
  let o = order.f
  let s = shop.f
  ignore(h[o.shop.then(s.owner)].equals(m.id()))
  ignore(h[o.shop.then(s.owner).then(user.f.name)].equals(m[user.f.name]))
  ignore(h[o.shop.then(s.open)])
  ignore(l[s.helper])
  ignore(l[s.helper.maybe_now_then(user.f.name)])
  ignore(l[s.parent.maybe_then(s.open)])
  ignore(l[s.parent.maybe_then_opt(s.parent)])
  ignore(l.holds(is_open))
  ignore(h.holds_at(o.shop, is_open))
  ignore(e.was(s.open))
  ignore(e[s.owner.then(user.f.active)])
  ignore(s.parent.present())
  ignore(@m.lit(7L).over(@m.lit(2L), round=Down, if_zero=@m.lit(0L)))
}
