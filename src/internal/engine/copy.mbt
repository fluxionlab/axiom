///|
/// The application is given one of its own, whatever stands in it: what it does to it reaches nobody.
fn copied(value : @plan.Value) -> @plan.Value {
  match value {
    Many(values) => Many(values.map(copied))
    One(cells) => One(copied_cells(cells))
    Floats(values) => Floats(values.copy())
    value => value
  }
}

///|
fn copied_cells(cells : @plan.Cells) -> @plan.Cells {
  let out : @plan.Cells = Map([])
  for name, value in cells {
    out[name] = copied(value)
  }
  out
}

///|
fn copied_told(told : @code.Told) -> @code.Told {
  {
    ..told,
    changes: told.changes.map(c => {
      ..c,
      before: copied_cells(c.before),
      after: copied_cells(c.after),
    }),
  }
}

///|
fn copied_given(given : @code.Given) -> @code.Given {
  match given {
    Append(entity~, id~, cells) => Append(entity~, id~, copied_cells(cells))
    Version(rewrite~, id~, version~, cells) =>
      Version(rewrite~, id~, version~, copied_cells(cells))
  }
}

///|
/// What came from outside, as it is now: whoever has handed it in may go on changing his own.
fn copied_cause(cause : @run.Cause) -> @run.Cause {
  match cause {
    Asked(interaction~, by~, cells~, seen~) =>
      Asked(interaction~, by~, cells=copied_cells(cells), seen=seen.copy())
    Reported(received~, interaction~, by~, cells~) =>
      Reported(received~, interaction~, by~, cells=copied_cells(cells))
    Answered(received~, process~, host~, against~, Completed(cells)) =>
      Answered(
        received~,
        process~,
        host~,
        against~,
        Completed(copied_cells(cells)),
      )
    other => other
  }
}
