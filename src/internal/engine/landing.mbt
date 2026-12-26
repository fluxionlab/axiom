///|
/// What becomes of each row, everything that was done to it put together: one for a row, and none
/// for a row that is in the end as it was. This is the one place where they are put together.
fn Work::writes(self : Work) -> Array[@land.Write] {
  let out = []
  for key, now in self.store.now {
    let by = self.origins.get(key).unwrap_or({ row: [], cells: Map([]), })
    match (self.store.base.get(key).unwrap_or(None), now) {
      (None, Some(row)) => out.push(@land.Write::Born(key, now=row.cells, by~))
      (Some(was), None) =>
        out.push(@land.Write::Removed(key, was=was.cells, by~))
      (Some(was), Some(row)) =>
        if was.cells != row.cells {
          let adds : @plan.Cells = Map([])
          for column, value in row.cells {
            if self.run.engine.index.derived.get((key.entity, column))
              is Some({ formula: Count | Sum(_), .. }) &&
              value is Int(n) &&
              was.cells.get(column) is Some(Int(m)) &&
              n != m {
              adds[column] = Int(n - m)
            }
          }
          out.push(
            @land.Write::Changed(key, was=was.cells, now=row.cells, adds~, by~),
          )
        }
      (None, None) => ()
    }
  }
  out
}

///|
fn Work::births(self : Work) -> Map[@plan.RowKey, @plan.Cells] {
  let out : Map[@plan.RowKey, @plan.Cells] = Map([])
  for key, made in self.made {
    out[key] = made.birth
  }
  out
}

///|
/// What is to be sent to the other side: for each row that has come into a state in which it is, and
/// is still in it. What is personal, or was taken out of that, is not worked out here; whoever sends reads
/// it then.
async fn Work::requests(self : Work) -> Array[@land.Request] {
  let out = []
  for one in self.entered {
    for process in self.program().processes {
      guard process.entity == one.row.entity &&
        process.column == one.column &&
        process.starts.contains(one.state) &&
        self.ask(() => self.store.get(one.row)) is Some(row) &&
        row.cells.get(one.column) == Some(Text(one.state)) else {
        continue
      }
      if out
        .iter()
        .any((r : @land.Request) => {
          r.process == process.name && r.host == one.row
        }) {
        continue
      }
      let eyes = self.eyes(host=Row(one.row), event=Row(one.row))
      let content : @plan.Cells = Map([])
      for sent in process.sends {
        if !self.run.engine.tables.read_anew(sent) {
          content[sent.name] = self.ask(() => {
            @eval.value_for(sent.value, sent.ty, eyes)
          })
        }
      }
      out.push({ process: process.name, host: one.row, entry: 0, content, })
    }
  }
  out
}
