///|
/// Kind of a `HandlerClosureViolation` reported by `Controller::handler_closure_violations`.
#derive(Eq, Debug)
pub(all) enum HandlerClosureViolationKind {
  /// A write interaction with `ActionKind::Custom` has no registered action handler,
  /// no `register_post_commit` / `register_after_dispatch` hook, no non-wildcard
  /// event-row subscriber (`Schema::non_wildcard_subscribers_for_interaction`) and no
  /// `auto_erase_subject`, so dispatching it commits nothing beyond the interaction
  /// event row.
  MissingHandler
}

///|
/// One handler-closure violation: the offending interaction (or handler) name and its kind.
#derive(Eq, Debug)
pub(all) struct HandlerClosureViolation {
  interaction_name : String
  kind : HandlerClosureViolationKind
}

///|
fn handler_closure_kind_label(kind : HandlerClosureViolationKind) -> String {
  match kind {
    MissingHandler => "missing handler"
  }
}

///|
/// Returns the deterministic list (sorted by `interaction_name`) of handler
/// closure violations for the handlers registered on this controller so far:
///
/// - `MissingHandler`: an `ActionKind::Custom` interaction with no action handler, no
///   post-commit or after-dispatch hook registered under its name, no non-wildcard
///   event-row subscriber in the compiled plan (see
///   `Schema::non_wildcard_subscribers_for_interaction`) and no `auto_erase_subject`.
///
/// A handler under a name that matches nothing is refused where it is registered, and what
/// can be told from the declaration alone to need a handler is refused by `setup`.
///
/// Scope: only `ActionKind::Custom` interactions are checked for `MissingHandler`.
/// `ActionKind::Get` is read-only and never takes an action handler.
/// `Create` / `Update` / `Delete` interactions also commit nothing but the event row
/// when no handler is registered, but they are deliberately not checked here.
///
/// Known approximations of the subscription test (it reads the compiled plan as-is):
/// a `match_exp` such as `interaction_name == X OR <other condition>` does not
/// constrain the interaction name and is treated as a wildcard (may over-report);
/// when several interactions share one dedicated `event_entity_name`, an
/// unconstrained subscriber of that entity counts for all of them (may under-report).
///
/// Names listed in `ignore` are skipped (e.g. event-only interactions
/// consumed by a wildcard subscriber). This is a pure read of the compiled schema and
/// the handler registries; it performs no I/O and is never invoked implicitly — call
/// it after all handlers and hooks are registered.
pub fn Controller::handler_closure_violations(
  self : Controller,
  ignore~ : Array[String] = [],
) -> Array[HandlerClosureViolation] {
  let out : Array[HandlerClosureViolation] = []
  for it in self.schema.interactions {
    if ignore.contains(it.name) ||
      self.action_handlers.contains(it.name) ||
      self.post_commit_handlers.contains(it.name) ||
      self.after_dispatch_handlers.contains(it.name) {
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
  out.sort_by((a, b) => a.interaction_name.lexical_compare(b.interaction_name))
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
