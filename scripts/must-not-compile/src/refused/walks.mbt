///|
pub fn walks(
  h : @m.Host[Shop, Order],
  raw : @m.Raw[Shop, Order],
  after : @m.After[Shop, Order],
  line : @m.Line[Shop, @m.Reader],
  me : @m.Me[Order, Shop],
  reader : @m.Me[@m.Reader, User],
) -> Unit {
  let s = shop.f
  // A rule does not ask what a changeable reference points at now.
  ignore(h[s.helper.now_then(user.f.name)]) //! 4018
  // Nor through the caller.
  ignore(me[s.helper.now_then(user.f.name)]) //! 4018
  // Nor through a condition with a name.
  ignore(
    @m.condition("c", of=shop, x => {
      ignore(x[s.helper.now_then(user.f.name)]) //! 4018
      x[s.open].equals(x[s.open])
    }),
  )
  // A changeable reference is not walked with `then`.
  ignore(s.helper.then(user.f.name)) //! 4014 4018
  // A walk cannot go on after a step that may change.
  ignore(order.f.shop.then(s.helper.now_then(user.f.name))) //! 4018
  // A reference taken where it is there has no value.
  ignore(h[s.parent.present()]) //! 4018
  ignore(line[s.parent.present()]) //! 4018
  // Filters over many rows and rows after a change ask only what is stored in the row.
  ignore(raw[s.owner.then(user.f.name)]) //! 4018
  ignore(after[s.owner.then(user.f.name)]) //! 4018
  // Only a column of the row itself goes into a key.
  ignore(s.owner.then(user.f.name).col()) //! 4018
  // The caller of one declaration is not the caller of another.
  ignore(h[s.owner].equals(reader.id())) //! 4014
  // A column of another entity.
  ignore(h[user.f.name]) //! 4014 4018
  // An id of another entity.
  ignore(line[s.owner].equals(line.id())) //! 4014
}

///|
/// The kernel keeps the marks to itself: an application cannot give one of its own to them.
pub struct Mine {
  unit : Unit
}

///|
pub impl @m.InRule for Mine //! 4145

///|
/// The plan has no types to keep an application right, so it cannot be had.
pub fn plan(x : @m.Field[Shop, Bool, @m.Mutable]) -> String {
  x.name //! 4014 4091
}
