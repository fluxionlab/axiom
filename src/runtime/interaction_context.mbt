///|
/// The values an interaction is given by name: its payload, or its metadata.
///
/// They are what the caller gave when the context was made, and nobody changes them after that:
/// a condition decides about the same values the action writes and the event row records, also in
/// an attempt that is made again. The caller goes on with its own map.
#derive(Eq)
pub struct InteractionFields {
  priv fields : Map[String, @driver.SqlValue]
}

///|
/// Takes a copy of `fields`.
pub fn InteractionFields::new(
  fields : Map[String, @driver.SqlValue],
) -> InteractionFields {
  { fields: fields.copy(), }
}

///|
pub fn InteractionFields::get(
  self : InteractionFields,
  name : String,
) -> @driver.SqlValue? {
  self.fields.get(name)
}

///|
pub fn InteractionFields::contains(
  self : InteractionFields,
  name : String,
) -> Bool {
  self.fields.contains(name)
}

///|
pub fn InteractionFields::length(self : InteractionFields) -> Int32 {
  self.fields.length()
}

///|
pub fn InteractionFields::is_empty(self : InteractionFields) -> Bool {
  self.fields.is_empty()
}

///|
/// The names, in the order they were given.
pub fn InteractionFields::keys(self : InteractionFields) -> Iter[String] {
  self.fields.keys()
}

///|
/// Goes through them in the order they were given, as `for name, value in fields` does.
pub fn InteractionFields::each(
  self : InteractionFields,
  f : (String, @driver.SqlValue) -> Unit,
) -> Unit {
  self.fields.each(f)
}

///|
pub fn InteractionFields::iter2(
  self : InteractionFields,
) -> Iter2[String, @driver.SqlValue] {
  self.fields.iter2()
}

///|
/// A map of the caller's own, for a write method for one.
pub fn InteractionFields::to_map(
  self : InteractionFields,
) -> Map[String, @driver.SqlValue] {
  self.fields.copy()
}

///|
/// Shown as the map it stands for.
pub impl Debug for InteractionFields with fn to_repr(self) {
  Debug::to_repr(self.fields)
}

///|
/// Who calls an interaction and with what, as passed to `Controller::dispatch`.
#derive(Eq, Debug)
pub struct InteractionContext {
  user_id : String?
  payload : InteractionFields
  metadata : InteractionFields
}

///|
/// Takes copies of `payload` and `metadata`.
pub fn InteractionContext::new(
  user_id~ : String? = None,
  payload~ : Map[String, @driver.SqlValue] = Map([]),
  metadata~ : Map[String, @driver.SqlValue] = Map([]),
) -> InteractionContext {
  {
    user_id,
    payload: InteractionFields::new(payload),
    metadata: InteractionFields::new(metadata),
  }
}
