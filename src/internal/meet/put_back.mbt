// A value is read, taken along in other cells, and put back over the cell it was read from. Whatever others of the same
// dispatch have made of that cell in between is lost, and nobody is told. To say which rule is first is no help, nor that
// one goes by what was there before: both speak of the moment in which it is read.
//
// So it has to be said where such a value is put there that this is meant (`over`), or it is added to what stands there.
// It is asked wherever a value can be followed from cell to cell back to the column that it is put into, and somebody
// else writes this column too, in the same layer or before. Which rows they are, what the conditions say and who is said
// to be first is not looked at: whoever is asked for nothing's sake writes one word more.
// Which columns a value goes by is told by `Program::puts`, and nowhere else.

///|
/// A value that is put back over what may have become of the cell.
pub(all) struct PutBack {
  /// What causes it, in words. More than one where the same is so of each.
  roots : Array[String]
  /// The rule that puts it there.
  rule : String
  column : (String, String)
  /// As what it was read: the column itself, or one that is computed from it.
  read_as : (String, String)
  /// The way it came: who has put it into which cell, the first one first. Empty where the rule asks what stood there
  /// when it was caused (`was`).
  along : Array[(String, (String, String))]
  /// Who else writes the column. The rule itself where it is done for several causes.
  others : Array[String]
}

///|
pub fn PutBack::who(self : PutBack) -> String {
  "\{self.rule}, which sets \{text_of_column(self.column)}"
}

///|
/// What is wrong and what to do about it.
pub fn PutBack::text(self : PutBack) -> String {
  let column = text_of_column(self.column)
  let along = if self.along is [] {
    "it is what stood there before this was caused"
  } else {
    self.along
    .map(one => "\{one.0} has put it into \{text_of_column(one.1)}")
    .join(", and from there ")
  }
  let read = if self.read_as == self.column {
    column
  } else {
    "\{column}, as a part of \{text_of_column(self.read_as)},"
  }
  let others = self.others
    .map(name => {
      if name == self.rule {
        "the rule itself, done for another cause,"
      } else {
        name
      }
    })
    .join(" or ")
  "when \{self.roots.join(", or when ")}, \{column} is set to what was read of \{read} earlier in the same dispatch: \{along}. What \{others} may have made of it in the meantime would be lost, whoever is said to be first. Write what is to be added or taken away, as x[\{column}] + .. or x[\{column}] - ..; or if it is meant to be lost, say so where it is set: set(.., over=over_what_came_between(why=..))"
}

///|
fn text_of_column(column : (String, String)) -> String {
  "\{column.0}.\{column.1}"
}

///|
/// Something that was read of a column, and the way it has come since then.
priv struct Origin {
  of : (String, String)
  read_as : (String, String)
  along : Array[(String, (String, String))]
}

///|
/// Of which columns there may be something in each.
type Holds = Map[(String, String), Array[Origin]]

///|
fn put_in(holds : Holds, at : (String, String), one : Origin) -> Bool {
  let all = holds.get_or_init(at, () => [])
  if all.iter().any(o => o.of == one.of) {
    return false
  }
  all.push(one)
  true
}

///|
/// The rules of one kind of dispatch, by what they write.
priv struct Putting {
  program : @plan.Program
  tree : @locks.Tree
  ones : Array[String]
  /// By the rule.
  puts : Map[String, Array[@plan.Put]]
  /// What the decision has read.
  read : Array[(String, String)]
}

///|
fn Putting::new(
  program : @plan.Program,
  tree : @locks.Tree,
  puts : Map[String, Array[@plan.Put]],
) -> Putting {
  let ask = if tree.root is Asked(name) { program.ask(name) } else { None }
  {
    program,
    tree,
    puts,
    ones: ask.map_or([], a => a.ones),
    read: ask.map_or([], a => program.read_by(a)),
  }
}

///|
fn Putting::puts_of(self : Putting, i : Int32) -> Array[@plan.Put] {
  self.puts.get(self.tree.doings[i].step().name).unwrap_or([])
}

///|
/// Whether this rule may be done for several causes in its place.
fn Putting::for_several(self : Putting, i : Int32) -> Bool {
  self.tree.doings[i].path
  .iter()
  .any(one => {
    if one.0 < 0 {
      let mut at = self.tree.doings[i].node
      while self.tree.nodes[at].by >= 0 {
        at = self.tree.doings[self.tree.nodes[at].by].node
      }
      !self.ones.contains(self.tree.nodes[at].plan.entity)
    } else {
      self.tree.doings[one.0].step().host is Each(each) && each.take != Some(1)
    }
  })
}

///|
/// What a value is made of: what it reads itself, and what is in what it reads. What stands in the very cell when it is
/// written there has everything in it, so to read that is not to have read it before.
fn Putting::origins(
  self : Putting,
  holds : Holds,
  put : @plan.Put,
) -> Array[Origin] {
  let at = (put.entity, put.column)
  let out : Array[Origin] = []
  let add = (one : Origin) => {
    if !out.iter().any(o => o.of == one.of) {
      out.push(one)
    }
  }
  for of in put.by.kept {
    for of in self.program.stored(of.0, of.1) {
      add({ of, read_as: of, along: [], })
      holds.get(of).unwrap_or([]).each(add)
    }
  }
  for kind, asks in put.by.asks {
    guard kind is Cell(entity, column) else { continue }
    for of in self.program.stored(entity, column) {
      if of == at {
        if !(asks.cause || asks.other) {
          continue
        }
      } else {
        add({ of, read_as: (entity, column), along: [], })
      }
      holds.get(of).unwrap_or([]).each(add)
    }
  }
  out
}

///|
/// What is in the cells once these have been done as well. One of them may read what another has just written.
fn Putting::after(
  self : Putting,
  before : Holds,
  layer : Array[Int32],
) -> Holds {
  let holds : Holds = Map([])
  for at, all in before {
    holds[at] = all.copy()
  }
  // One rule puts the same into the same cells however often it is done.
  let rules : Map[String, Array[@plan.Put]] = Map([])
  for i in layer {
    rules[self.tree.doings[i].step().name] = self.puts_of(i)
  }
  for more = true; more; {
    let mut grew = false
    for name, puts in rules {
      for put in puts {
        let at = (put.entity, put.column)
        for one in self.origins(holds, put) {
          if put_in(holds, at, { ..one, along: [..one.along, (name, at)], }) {
            grew = true
          }
        }
      }
    }
    continue grew
  }
  holds
}

///|
/// All that may be put back in this kind of dispatch, but where it is said that this is meant.
fn Putting::look(self : Putting, tell : (PutBack) -> Unit) -> Unit {
  let layers : Array[Array[Int32]] = []
  for i, doing in self.tree.doings {
    while layers.length() <= doing.path.length() {
      layers.push([])
    }
    layers[doing.path.length()].push(i)
  }
  let mut holds : Holds = Map([])
  if self.tree.root is Asked(name) && self.program.ask(name) is Some(ask) {
    for entity in ask.appends {
      guard self.program.entity(entity) is Some(plan) else { continue }
      for column in plan.columns {
        let at = (entity, column.name)
        for of in self.read {
          ignore(
            put_in(holds, at, {
              of,
              read_as: of,
              along: [("the decision of \{name}", at)],
            }),
          )
        }
      }
    }
  }
  // Who has changed each column so far, each with whether that is done for several causes to any row.
  let writers : Map[(String, String), Array[Int32]] = Map([])
  for layer in layers {
    let before = holds
    holds = self.after(before, layer)
    for i in layer {
      for put in self.puts_of(i) {
        if !(put.how is New) {
          let all = writers.get_or_init((put.entity, put.column), () => [])
          if !all.contains(i) {
            all.push(i)
          }
        }
      }
    }
    for i in layer {
      for put in self.puts_of(i) {
        guard put.how is Instead(over=None) else { continue }
        let at = (put.entity, put.column)
        guard self.origins(holds, put).iter().any(o => o.of == at) else {
          continue
        }
        let others = writers
          .get(at)
          .unwrap_or([])
          .filter(j => {
            j != i || (self.for_several(i) && !self.tree.doings[i].same_row)
          })
        guard others is [_, ..] else { continue }
        // What it writes itself at the same time it cannot have read before, where it is done but once.
        let had = if self.for_several(i) ||
          self.tree.doings[i].step().host is Each(_) {
          holds
        } else {
          self.after(before, layer.filter(j => j != i))
        }
        guard self.origins(had, put).iter().find_first(o => o.of == at)
          is Some(back) else {
          continue
        }
        let names : Array[String] = []
        for j in others {
          let name = self.tree.doings[j].step().name
          if !names.contains(name) {
            names.push(name)
          }
        }
        tell({
          roots: [said(self.tree.root)],
          rule: self.tree.doings[i].step().name,
          column: at,
          read_as: back.read_as,
          along: back.along,
          others: names,
        })
      }
    }
  }
}

///|
/// All that is put back in this application, each told once.
fn put_back(
  program : @plan.Program,
  trees : Array[@locks.Tree],
) -> Array[PutBack] {
  let puts : Map[String, Array[@plan.Put]] = Map([])
  for one in program.caused() {
    puts[one.step.name] = program.puts(one.step, one.event)
  }
  let told : Map[(String, (String, String)), PutBack] = Map([])
  for tree in trees {
    guard !tree.too_many else { continue }
    Putting::new(program, tree, puts).look(one => {
      match told.get((one.rule, one.column)) {
        Some(before) => {
          for root in one.roots {
            if !before.roots.contains(root) {
              before.roots.push(root)
            }
          }
          for name in one.others {
            if !before.others.contains(name) {
              before.others.push(name)
            }
          }
        }
        None => told[(one.rule, one.column)] = one
      }
    })
  }
  told.values().collect()
}
