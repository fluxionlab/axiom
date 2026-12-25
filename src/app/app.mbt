///|
/// Something in the declarations that cannot stand: which kind of mistake, where, and what to do
/// about it.
#derive(Eq, Debug)
pub struct Finding {
  check : String
  at : String
  what : String
}

///|
pub impl Show for Finding with fn output(self, logger) {
  logger.write_string("\{self.check} \{self.at}: \{self.what}")
}

///|
/// The application cannot be opened. All reasons are told, not the first alone.
pub suberror Rejected {
  Rejected(Array[Finding])
}

///|
fn plans(modules : Array[@model.Module]) -> Array[@plan.ModulePlan] {
  let cap = @kernel.Cap::mint()
  modules.map(m => m.plan(cap))
}

///|
/// What is wrong with the declarations. It opens nothing and needs no database.
pub fn check_all(modules : Array[@model.Module]) -> Array[Finding] {
  @check.findings(plans(modules)).map(f => {
    check: f.check,
    at: f.at,
    what: f.what,
  })
}

///|
/// What the application does, in words, for whoever reviews it. It is told of declarations that
/// have mistakes too.
pub fn listing(modules : Array[@model.Module]) -> String {
  @listing.listing(plans(modules))
}

///|
/// An application that was opened.
pub struct App {
  priv unit : Unit
}

///|
/// Checks the declarations and opens the application. This version can declare and check, and cannot
/// dispatch yet: what passes every check is still refused, and told so.
///
/// The `Door` that comes with it lets callers in. Hand it to the code that signs people in and takes
/// messages from other systems, and to nothing else.
///
/// `settings`, `blobs` and `digest_keys` are what the declarations ask for, no less and no more.
/// `clock`: every moment is taken from it; where it is not given, that of the wall. `take_back`: this
/// version was replaced by another one, and shall come back.
pub async fn App::open(
  modules : Array[@model.Module],
  store~ : Store,
  settings~ : Array[@model.SetTo] = [],
  post_commit~ : Array[PostCommit] = [],
  blobs? : &BlobStore,
  digest_keys~ : Array[(@model.DigestKey, Bytes)] = [],
  clock? : () -> @model.Time,
  take_back~ : Bool = false,
) -> (App, @model.Door) raise Rejected {
  ignore((store, settings, post_commit, blobs, digest_keys, clock, take_back))
  let found = check_all(modules)
  if found is [_, ..] {
    raise Rejected(found)
  }
  let undone = plans(modules)
    .map(m => m.unbuilt())
    .flatten()
    .map(one => {
      check: "open",
      at: one.0,
      what: "this version of the framework cannot do this yet: \{one.1}",
    })
  raise Rejected(
    [
      ..undone,
      {
        check: "open",
        at: "App::open",
        what: "nothing is wrong with the declarations, but this version of the framework cannot dispatch yet",
      },
    ],
  )
}
