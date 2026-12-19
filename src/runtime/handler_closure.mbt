///|
/// Kind of a `HandlerClosureViolation` reported by `Controller::handler_closure_violations`.
#derive(Eq, Debug)
pub(all) enum HandlerClosureViolationKind {
  /// A write interaction with `ActionKind::Custom` has no registered action handler,
  /// no non-wildcard event subscriber (`Schema::non_wildcard_subscribers_for_interaction`)
  /// and no `auto_erase_subject`, so dispatching it commits without any effect beyond
  /// the interaction event row.
  MissingHandler
  /// An action handler is registered under a name that matches no compiled interaction.
  UnmatchedHandler
}

///|
/// One handler-closure violation: the offending interaction (or handler) name and its kind.
#derive(Eq, Debug)
pub(all) struct HandlerClosureViolation {
  interaction_name : String
  kind : HandlerClosureViolationKind
}

///|
fn handler_closure_kind_rank(kind : HandlerClosureViolationKind) -> Int32 {
  match kind {
    MissingHandler => 0
    UnmatchedHandler => 1
  }
}

///|
fn handler_closure_kind_label(kind : HandlerClosureViolationKind) -> String {
  match kind {
    MissingHandler => "missing handler"
    UnmatchedHandler => "unmatched handler"
  }
}

///|
/// Returns the deterministic list (sorted by `interaction_name`, then kind) of action
/// handler closure violations for the handlers registered on this controller so far:
///
/// - `MissingHandler`: an `ActionKind::Custom` interaction without a registered action
///   handler that is neither subscribed by any non-wildcard event consumer (per the
///   compiled plan, see `Schema::non_wildcard_subscribers_for_interaction`) nor declares
///   `auto_erase_subject`;
/// - `UnmatchedHandler`: a handler registered via `register_action` whose name matches
///   no compiled interaction.
///
/// `ActionKind::Get` interactions are out of scope. Names listed in `ignore` are
/// skipped (e.g. event-only interactions consumed by a wildcard subscriber). This is a
/// pure read of the compiled schema and the handler registry; it performs no I/O and
/// is never invoked implicitly — call it after all handlers are registered.
pub fn Controller::handler_closure_violations(
  self : Controller,
  ignore~ : Array[String] = [],
) -> Array[HandlerClosureViolation] {
  let out : Array[HandlerClosureViolation] = []
  for it in self.schema.interactions {
    if ignore.contains(it.name) || self.action_handlers.contains(it.name) {
      continue
    }
    guard it.action.kind is @core.ActionKind::Custom(_) else { continue }
    if it.auto_erase_subject is Some(_) {
      continue
    }
    if self.schema.non_wildcard_subscribers_for_interaction(it.name).is_empty() {
      out.push({ interaction_name: it.name, kind: MissingHandler, })
    }
  }
  self.action_handlers.each(fn(name, _h) {
    if !ignore.contains(name) && self.schema.find_interaction(name) is None {
      out.push({ interaction_name: name, kind: UnmatchedHandler, })
    }
  })
  out.sort_by(fn(a, b) {
    let c = a.interaction_name.lexical_compare(b.interaction_name)
    if c != 0 {
      c
    } else {
      handler_closure_kind_rank(a.kind).compare(
        handler_closure_kind_rank(b.kind),
      )
    }
  })
  out
}

///|
/// Fail-closed form of `handler_closure_violations`: raises
/// `RuntimeError::Unsupported` listing every violation when the list is non-empty.
/// Opt-in only; `setup` and `dispatch` never call it.
pub fn Controller::verify_handler_closure(
  self : Controller,
  ignore~ : Array[String] = [],
) -> Unit raise RuntimeError {
  let violations = self.handler_closure_violations(ignore~)
  if violations.is_empty() {
    return
  }
  let parts = violations.map(fn(v) {
    v.interaction_name + " (" + handler_closure_kind_label(v.kind) + ")"
  })
  raise RuntimeError::Unsupported(
    "Controller handler closure check failed; violations: " + parts.join(", "),
  )
}
