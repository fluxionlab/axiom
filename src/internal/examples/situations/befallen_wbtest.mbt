// All that may befall a row before the rules have their turn that go by it, when it befalls it, and every way in which
// two of these rules may come to that row, or to what stands above or below it. The check at the start has to know of
// it: a dispatch asks for no order that the start has not asked for, and whatever is let through comes to the same the
// other way round. That a state can go back, that a key can be given up and taken again, and that two rows can have one
// key in turn is in no other example as widely as here.
//
// There are 346,396 of them, and every 2,003rd is looked at. `AXIOM_BEFALLEN_PART`: another part, as `3/12`, or `0/1` for
// all. `AXIOM_BEFALLEN`: the numbers of the times that are looked at, as `0,1`; all where it is not given.
// `AXIOM_BEFALLEN_AT`: only the case of this number. Where any of them is given, what came of it is printed.

///|
/// Its state goes round, so that what holds a key may let it go and take it again.
#derive(Eq, Debug)
priv enum Tide {
  In
  On
  Out
}

///|
impl @m.Choice for Tide with fn text(self) {
  match self {
    In => "in"
    On => "on"
    Out => "out"
  }
}

///|
impl @m.State for Tide with fn next(self) {
  match self {
    In => [On, Out]
    On => [Out, In]
    Out => [In]
  }
}

///|
let all_tide : Array[Tide] = [In, On, Out]

///|
struct Quay {
  n : @m.Field[Quay, Int64, @m.Mutable]
}

///|
let quay_pen : @m.Pen[Quay] = @m.pen(@m.name("Quay"), c => {
  n: c.mutable("n", @m.int),
})

///|
let quay : @m.Entity[Quay] = quay_pen.entity()

///|
struct Raft {
  quay : @m.Field[Raft, @m.Id[Quay], @m.Link]
  k : @m.Field[Raft, Int64, @m.Fixed]
  m : @m.Field[Raft, Int64, @m.Mutable]
  to : @m.Field[Raft, @m.Points[Raft]?, @m.Mutable]
  n : @m.Field[Raft, Int64, @m.Mutable]
  st : @m.Field[Raft, Tide, @m.Staged]
}

///|
let raft_name : @m.Name[Raft] = @m.name("Raft")

///|
/// One key for good, and one that it has only while it is not out, and that may be written.
let raft_pen : @m.Pen[Raft] = @m.pen(
  raft_name,
  c => {
    quay: c.refers("quay_id", quay.name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    m: c.mutable("m", @m.int),
    to: c.mutable("to", @m.opt(@m.points_to(raft_name, why="for now"))),
    n: c.mutable("n", @m.int),
    st: c.state("st", all=all_tide, born=[In]),
  },
  keys=c => {
    [
      @m.key([c.quay.col(), c.k.col()], or_refuse=no),
      @m.key([c.quay.col(), c.m.col()], while_=c.st.in_([In, On]), or_refuse=no),
    ]
  },
)

///|
let raft : @m.Entity[Raft] = raft_pen.entity()

///|
/// It lies on a raft, and goes along with it.
struct Spar {
  raft : @m.Field[Spar, @m.Id[Raft], @m.Link]
  quay : @m.Field[Spar, @m.Id[Quay], @m.Link]
  k : @m.Field[Spar, Int64, @m.Fixed]
  j : @m.Field[Spar, Int64, @m.Fixed]
  n : @m.Field[Spar, Int64, @m.Mutable]
}

///|
let spar_pen : @m.Pen[Spar] = @m.pen(
  @m.name("Spar"),
  c => {
    raft: c.refers("raft_id", raft_name, on_remove=@m.RemoveToo),
    quay: c.refers("quay_id", quay.name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    j: c.col("j", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=c => [@m.key([c.raft.col(), c.j.col()], or_refuse=no)],
)

///|
let spar : @m.Entity[Spar] = spar_pen.entity()

///|
struct Haul_in {
  one : @m.Field[Haul_in, @m.Id[Raft], @m.Found]
  quay : @m.Field[Haul_in, @m.Id[Quay], @m.Found]
  k : @m.Field[Haul_in, Int64, @m.Told]
}

///|
/// It hands the request on to the next layer. It is told the raft only where that is gone by: it goes along with a raft
/// that is removed, and then nothing is handed on.
struct Signal {
  raft : @m.Field[Signal, @m.Id[Raft]?, @m.Link]
  quay : @m.Field[Signal, @m.Id[Quay], @m.Link]
  /// The quay that has come with the request.
  at : @m.Field[Signal, @m.Id[Quay], @m.Link]
  k : @m.Field[Signal, Int64, @m.Fixed]
  t : @m.Field[Signal, Int64, @m.Fixed]
}

///|
let signal_pen : @m.Pen[Signal] = @m.pen(
  @m.name("Signal"),
  c => {
    raft: c.refers_opt("raft_id", raft_name, on_remove=@m.RemoveToo),
    quay: c.refers("quay_id", quay.name, on_remove=@m.RemoveToo),
    at: c.refers("at_id", quay.name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    t: c.col("t", @m.int),
  },
  keys=c => [@m.key([c.quay.col(), c.k.col()], or_refuse=no)],
)

///|
let signal : @m.Entity[Signal] = signal_pen.entity()

///|
/// And this one to the layer after that. It does not know the raft: none can be told of one that may be gone.
struct Swell_ {
  quay : @m.Field[Swell_, @m.Id[Quay], @m.Link]
  at : @m.Field[Swell_, @m.Id[Quay], @m.Link]
  k : @m.Field[Swell_, Int64, @m.Fixed]
  t : @m.Field[Swell_, Int64, @m.Fixed]
}

///|
let swell__pen : @m.Pen[Swell_] = @m.pen(
  @m.name("Swell_"),
  c => {
    quay: c.refers("quay_id", quay.name, on_remove=@m.RemoveToo),
    at: c.refers("at_id", quay.name, on_remove=@m.RemoveToo),
    k: c.col("k", @m.int),
    t: c.col("t", @m.int),
  },
  keys=c => [@m.key([c.quay.col(), c.k.col()], or_refuse=no)],
)

///|
let swell_ : @m.Entity[Swell_] = swell__pen.entity()

///|
/// How it is found by whoever does something to it.
#derive(Eq, Debug)
priv enum By_ {
  /// By its id.
  Id_
  /// By the number that it has for good.
  Own
  /// By a number that comes with the request, and may be any.
  Told
}

///|
#derive(Eq, Debug)
priv enum Befalls {
  Turns_on(By_)
  Turns_out(By_)
  Turns_in(By_)
  Is_taken(By_)
  Is_written(By_)
  Another_number(By_)
  Points_there(By_)
  /// Something is laid on it.
  Is_laden(By_)
  /// Found by its number, or made.
  Is_made(By_)
  /// Made without having looked whether there is one with its number.
  Is_born
  Quay_taken
}

///|
let befalls : Array[Befalls] = [
  Turns_on(Id_),
  Turns_on(Own),
  Turns_on(Told),
  Turns_out(Id_),
  Turns_out(Own),
  Turns_out(Told),
  Turns_in(Id_),
  Turns_in(Told),
  Is_taken(Id_),
  Is_taken(Own),
  Is_taken(Told),
  Is_written(Id_),
  Is_written(Told),
  Another_number(Id_),
  Another_number(Told),
  Points_there(Id_),
  Points_there(Told),
  Is_laden(Id_),
  Is_laden(Told),
  Is_made(Own),
  Is_made(Told),
  Is_born,
  Quay_taken,
]

///|
/// How the one that has a layer set off says which raft and which quay it is.
priv struct Ways_to[V] {
  raft : (By_) -> (@m.Event[Raft, V]) -> @m.Target[Raft, V]
  or_made : (By_) -> (@m.Event[Raft, V]) -> @m.Target[Raft, V]
  born : ((@m.Cases[Quay, V]) -> @m.Cases[Quay, V]) -> @m.Step[V]
  quay : (@m.Event[Quay, V]) -> @m.Target[Quay, V]
}

///|
fn[V, A : @m.InEvent, B : @m.InEvent, C : @m.InEvent, D : @m.InEvent] ways_to(
  by_id : ((@m.Event[Raft, V]) -> @m.Target[Raft, V])?,
  own_quay : @m.Field[V, @m.Id[Quay], A],
  own_k : @m.Field[V, Int64, B],
  told_quay : @m.Field[V, @m.Id[Quay], C],
  told_k : @m.Field[V, Int64, D],
) -> Ways_to[V] {
  let f = raft.f
  let key = (by : By_, e : @m.Event[Raft, V]) => {
    match by {
      Told => [f.quay.matches(e[told_quay]), f.k.matches(e[told_k])]
      _ => [f.quay.matches(e[own_quay]), f.k.matches(e[own_k])]
    }
  }
  {
    raft: by => {
      match (by, by_id) {
        (Id_, Some(find)) => find
        _ => e => @m.by_key(key(by, e), missing=@m.skip(why="there is none"))
      }
    },
    or_made: by => {
      e => {
        // It takes the number that another may have let go.
        let m = match by {
          Told => e[told_k]
          _ => e[own_k]
        }
        raft_pen.or_born(key(by, e), [
          f.m.from(m),
          f.to.from(@m.none()),
          f.st.born(In),
          f.n.from(@m.lit(0L)),
        ])
      }
    },
    born: turn => {
      @m.at(
        quay,
        e => @m.by_id(e[told_quay], missing=@m.skip(why="it is gone")),
        (x, e) => {
          turn(
            @m.always(
              raft_pen.births(_ => {
                [
                  f.quay.from(x.id()),
                  f.k.from(e[told_k]),
                  f.m.from(e[told_k]),
                  f.to.from(@m.none()),
                  f.st.born(In),
                  f.n.from(@m.lit(0L)),
                ]
              }),
            ),
          )
        },
      )
    },
    quay: e => @m.by_id(e[told_quay], missing=@m.skip(why="it is gone")),
  }
}

///|
/// `pen` and `place`: whose turn it is among those that meet in a row of this pen, where it is said.
fn[E, V] Befalls::step(
  self : Befalls,
  ways_to : Ways_to[V],
  pen : @m.Pen[E],
  place : Int32?,
) -> @m.Step[V] {
  let f = raft.f
  let to = (
    by : By_,
    from : Array[Tide],
    then : (@m.Host[Raft, V]) -> @m.Effect[Raft, V],
  ) => {
    @m.at(raft, (ways_to.raft)(by), (x, _) => {
      in_its_turn(
        pen,
        place,
        @m.when(x[f.st].among(from), raft_pen.apply(then(x))).otherwise(
          @m.skip(why="it is in another state"),
        ),
      )
    })
  }
  match self {
    Turns_on(by) => to(by, [In], x => x.moves(f.st, from=[In], to=On))
    Turns_out(by) => to(by, [In, On], x => x.moves(f.st, from=[In, On], to=Out))
    Turns_in(by) => to(by, [On, Out], x => x.moves(f.st, from=[On, Out], to=In))
    Is_taken(by) => to(by, all_tide, x => x.remove())
    Is_written(by) => to(by, all_tide, x => x.set(f.n, @m.lit(5L)))
    Another_number(by) => to(by, all_tide, x => x.set(f.m, @m.lit(3L)))
    Points_there(by) =>
      to(by, all_tide, x => x.set(f.to, @m.some(x.id().pointer())))
    Is_laden(by) =>
      to(by, all_tide, x => {
        spar_pen.born(_ => {
          [
            spar.f.raft.from(x.id()),
            spar.f.quay.from(x[f.quay]),
            spar.f.k.from(x[f.k]),
            spar.f.j.from(@m.lit(2L)),
            spar.f.n.from(@m.lit(0L)),
          ]
        })
      })
    Is_made(by) =>
      @m.at(raft, (ways_to.or_made)(by), (_, _) => {
        in_its_turn(pen, place, @m.always(@m.skip(why="there is one")))
      })
    Is_born => (ways_to.born)(cases => in_its_turn(pen, place, cases))
    Quay_taken =>
      @m.at(quay, ways_to.quay, (x, _) => {
        in_its_turn(pen, place, @m.always(quay_pen.apply(x.remove())))
      })
  }
}

///|
/// How a rule comes to the row that has caused it, or to what is above or below, and what it does there.
#derive(Eq, Debug)
priv enum Comes_to {
  Itself_
  Itself_taken
  Itself_if_new_
  Itself_turns_out
  Of_its_number_
  Of_its_number_taken
  Of_its_number_or_made
  Of_the_number_it_had
  Of_the_number_it_has
  Those_of_its_quay
  Those_that_point_there
  Its_quay
  Its_quay_by_what_it_was
  Its_quay_by_what_it_is
  Its_quay_if_alone
  What_lies_on_it
  What_lies_on_it_taken
}

///|
let all_comes_to : Array[Comes_to] = [
  Itself_,
  Itself_taken,
  Itself_if_new_,
  Itself_turns_out,
  Of_its_number_,
  Of_its_number_taken,
  Of_its_number_or_made,
  Of_the_number_it_had,
  Of_the_number_it_has,
  Those_of_its_quay,
  Those_that_point_there,
  Its_quay,
  Its_quay_by_what_it_was,
  Its_quay_by_what_it_is,
  Its_quay_if_alone,
  What_lies_on_it,
  What_lies_on_it_taken,
]

///|
fn Comes_to::step(self : Comes_to, n : Int64) -> @m.Step[Raft] {
  let f = raft.f
  let gone : @m.Then[Raft, Raft] = @m.skip(why="there is none")
  let itself = (then : (@m.Host[Raft, Raft]) -> @m.Cases[Raft, Raft]) => {
    @m.at(raft, (e : @m.Event[Raft, Raft]) => @m.by_id(e.id(), missing=gone), (
      x,
      _,
    ) => then(x))
  }
  let of_its_number = (then : (@m.Host[Raft, Raft]) -> @m.Effect[Raft, Raft]) => {
    @m.at(
      raft,
      (e : @m.Event[Raft, Raft]) => {
        @m.by_key(
          [f.quay.matches(e[f.quay]), f.k.matches(e[f.k])],
          missing=gone,
        )
      },
      (x, _) => @m.always(raft_pen.apply(then(x))),
    )
  }
  let of_the_number = (m : (@m.Event[Raft, Raft]) -> @m.Expr[Raft, Raft, Int64]) => {
    @m.at(
      raft,
      (e : @m.Event[Raft, Raft]) => {
        @m.by_key_while(
          [f.quay.matches(e[f.quay]), f.m.matches(m(e))],
          f.st.in_([In, On]),
          missing=gone,
        )
      },
      (x, _) => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))),
    )
  }
  let its_quay = (if_ : (@m.Event[Quay, Raft]) -> @m.Expr[Quay, Raft, Bool]) => {
    @m.at(
      quay,
      (e : @m.Event[Quay, Raft]) => {
        @m.by_id(e[f.quay], missing=@m.skip(why="it is gone"))
      },
      (x, e) => {
        @m.when(if_(e), quay_pen.apply(x.set(quay.f.n, @m.lit(n)))).otherwise(
          @m.skip(why="it is another"),
        )
      },
    )
  }
  match self {
    Itself_ => itself(x => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))))
    Itself_taken => itself(x => @m.always(raft_pen.apply(x.remove())))
    Itself_if_new_ =>
      itself(x => {
        @m.when(x.newborn(), raft_pen.apply(x.set(f.n, @m.lit(n)))).otherwise(
          @m.skip(why="it was there"),
        )
      })
    Itself_turns_out =>
      itself(x => {
        @m.when(
          x[f.st].among([In, On]),
          raft_pen.apply(x.moves(f.st, from=[In, On], to=Out)),
        ).otherwise(@m.skip(why="it is out"))
      })
    Of_its_number_ => of_its_number(x => x.set(f.n, @m.lit(n)))
    Of_its_number_taken => of_its_number(x => x.remove())
    Of_its_number_or_made =>
      @m.at(
        raft,
        (e : @m.Event[Raft, Raft]) => {
          raft_pen.or_born([f.quay.matches(e[f.quay]), f.k.matches(e[f.k])], [
            f.m.from(e[f.k]),
            f.to.from(@m.none()),
            f.st.born(In),
            f.n.from(@m.lit(n)),
          ])
        },
        (_, _) => @m.always(@m.skip(why="there is one")),
      )
    Of_the_number_it_had => of_the_number(e => e.was(f.m))
    Of_the_number_it_has => of_the_number(e => e[f.m])
    Those_of_its_quay =>
      @m.each(
        raft,
        within=f.quay,
        of=e => e[f.quay],
        where_=(x, _) => x[f.st].among([In, On]),
        (x, _) => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))),
      )
    Those_that_point_there =>
      @m.each(
        raft,
        within=f.quay,
        of=e => e[f.quay],
        where_=(x, e) => {
          x[f.to].known(to => to.points_at(e.id()), if_none=false)
        },
        (x, _) => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))),
      )
    Its_quay => its_quay(_ => @m.lit(true))
    Its_quay_by_what_it_was => its_quay(e => e.was(f.n).equals(@m.lit(5L)))
    Its_quay_by_what_it_is => its_quay(e => e[f.n].equals(@m.lit(5L)))
    Its_quay_if_alone =>
      @m.at(
        quay,
        (e : @m.Event[Quay, Raft]) => {
          @m.by_id(e[f.quay], missing=@m.skip(why="it is gone"))
        },
        (x, e) => {
          @m.when(
            x[quay.f.n].equals(e.was(f.n)),
            quay_pen.apply(x.set(quay.f.n, @m.lit(n))),
          ).otherwise(@m.skip(why="it is another"))
        },
      )
    What_lies_on_it =>
      @m.each(
        spar,
        within=spar.f.raft,
        of=e => e.id(),
        where_=(_, _) => @m.lit(true),
        (x, _) => @m.always(spar_pen.apply(x.set(spar.f.n, @m.lit(n)))),
      )
    What_lies_on_it_taken =>
      @m.each(
        spar,
        within=spar.f.raft,
        of=e => e.id(),
        where_=(_, _) => @m.lit(true),
        (x, _) => @m.always(spar_pen.apply(x.remove())),
      )
  }
}

///|
/// The same of one that another row has caused, which lies on the raft and knows its id and its number.
#derive(Eq, Debug)
priv enum From_below {
  By_its_id
  By_its_id_taken
  By_its_id_if_new
  By_its_number
  By_its_number_or_made
  Those_of_the_quay
  The_quay
  Those_that_point
}

///|
let from_below : Array[From_below] = [
  By_its_id,
  By_its_id_taken,
  By_its_id_if_new,
  By_its_number,
  By_its_number_or_made,
  Those_of_the_quay,
  The_quay,
  Those_that_point,
]

///|
fn From_below::step(self : From_below, n : Int64) -> @m.Step[Spar] {
  let f = raft.f
  let g = spar.f
  let gone : @m.Then[Raft, Spar] = @m.skip(why="there is none")
  let by_id = (then : (@m.Host[Raft, Spar]) -> @m.Cases[Raft, Spar]) => {
    @m.at(
      raft,
      (e : @m.Event[Raft, Spar]) => @m.by_id(e[g.raft], missing=gone),
      (x, _) => then(x),
    )
  }
  match self {
    By_its_id => by_id(x => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))))
    By_its_id_taken => by_id(x => @m.always(raft_pen.apply(x.remove())))
    By_its_id_if_new =>
      by_id(x => {
        @m.when(x.newborn(), raft_pen.apply(x.set(f.n, @m.lit(n)))).otherwise(
          @m.skip(why="it was there"),
        )
      })
    By_its_number =>
      @m.at(
        raft,
        (e : @m.Event[Raft, Spar]) => {
          @m.by_key(
            [f.quay.matches(e[g.quay]), f.k.matches(e[g.k])],
            missing=gone,
          )
        },
        (x, _) => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))),
      )
    By_its_number_or_made =>
      @m.at(
        raft,
        (e : @m.Event[Raft, Spar]) => {
          raft_pen.or_born([f.quay.matches(e[g.quay]), f.k.matches(e[g.k])], [
            f.m.from(e[g.k]),
            f.to.from(@m.none()),
            f.st.born(In),
            f.n.from(@m.lit(n)),
          ])
        },
        (_, _) => @m.always(@m.skip(why="there is one")),
      )
    Those_of_the_quay =>
      @m.each(
        raft,
        within=f.quay,
        of=e => e[g.quay],
        where_=(x, _) => x[f.st].among([In, On]),
        (x, _) => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))),
      )
    The_quay =>
      @m.at(
        quay,
        (e : @m.Event[Quay, Spar]) => {
          @m.by_id(e[g.quay], missing=@m.skip(why="it is gone"))
        },
        (x, _) => @m.always(quay_pen.apply(x.set(quay.f.n, @m.lit(n)))),
      )
    Those_that_point =>
      @m.each(
        raft,
        within=f.quay,
        of=e => e[g.quay],
        where_=(x, e) => {
          x[f.to].known(to => to.points_at(e[g.raft]), if_none=false)
        },
        (x, _) => @m.always(raft_pen.apply(x.set(f.n, @m.lit(n)))),
      )
  }
}

///|
#derive(Eq, Debug)
priv enum Goes_by {
  When_made(Comes_to)
  When_in(Comes_to)
  When_on(Comes_to)
  When_out(Comes_to)
  When_laden(From_below)
}

///|
/// Whether what befalls the row may cause it.
fn Goes_by::may_come(self : Goes_by, first : Array[Befalls]) -> Bool {
  let any = (by : (Befalls) -> Bool) => first.iter().any(by)
  match self {
    When_made(_) => any(b => b is (Is_made(_) | Is_born))
    When_in(_) => any(b => b is Turns_in(_))
    When_on(_) => any(b => b is Turns_on(_))
    When_out(_) => any(b => b is Turns_out(_))
    When_laden(_) => any(b => b is Is_laden(_))
  }
}

///|
fn Goes_by::by_pointer(self : Goes_by) -> Bool {
  self
  is (When_made(Those_that_point_there)
  | When_in(Those_that_point_there)
  | When_on(Those_that_point_there)
  | When_out(Those_that_point_there)
  | When_laden(Those_that_point))
}

///|
/// When it befalls it: one after the other in one layer; in one layer without an order; the first in the layer before
/// the second; two layers before it.
let times : Array[String] = [
  "in turn", "in no order", "a layer before", "two layers before",
]

///|
priv struct Befallen {
  time : Int32
  first : Array[Befalls]
  one : Goes_by
  other : Goes_by
}

///|
fn Befallen::t(self : Befallen) -> String {
  "\{times[self.time]} \{@debug.to_string(self.first)}; \{@debug.to_string(self.one)}; \{@debug.to_string(self.other)}"
}

///|
fn befallen_all(at : Array[Int32]) -> Array[Befallen] {
  let rules : Array[Goes_by] = [
    ..all_comes_to.map(c => Goes_by::When_made(c)),
    ..all_comes_to.map(c => Goes_by::When_in(c)),
    ..all_comes_to.map(c => Goes_by::When_on(c)),
    ..all_comes_to.map(c => Goes_by::When_out(c)),
    ..from_below.map(c => Goes_by::When_laden(c)),
  ]
  let lines : Array[(Int32, Array[Befalls])] = []
  if at.contains(0) {
    for a in befalls {
      lines.push((0, [a]))
    }
  }
  for time in at {
    for i, a in befalls {
      for j, b in befalls {
        // In no order it is the same the other way round. An id is not told of two layers before.
        if (time == 1 && j < i) || (time == 3 && b.by_id()) {
          continue
        }
        lines.push((time, [a, b]))
      }
    }
  }
  let out = []
  for line in lines {
    let (time, first) = line
    let some = rules.filter(r => r.may_come(first))
    for i, one in some {
      for other in some[i:] {
        out.push({ time, first, one, other, })
      }
    }
  }
  out
}

///|
fn Befalls::by_id(self : Befalls) -> Bool {
  match self {
    Turns_on(by)
    | Turns_out(by)
    | Turns_in(by)
    | Is_taken(by)
    | Is_written(by)
    | Another_number(by)
    | Points_there(by)
    | Is_laden(by)
    | Is_made(by) => by is Id_
    Is_born | Quay_taken => false
  }
}

///|
/// Whether what comes with the request makes a difference to it.
fn Befallen::told(self : Befallen) -> Bool {
  self.first
  .iter()
  .any(b => {
    match b {
      Turns_on(by)
      | Turns_out(by)
      | Turns_in(by)
      | Is_taken(by)
      | Is_written(by)
      | Another_number(by)
      | Points_there(by)
      | Is_laden(by)
      | Is_made(by) => by is Told
      Is_born => true
      Quay_taken => false
    }
  })
}

///|
/// The number that comes with the request: that of the first one, that of the other, or of none; the second number that
/// the first one has; the state the other is in; whether the other points at the first one; and whether it lies in
/// another quay, which is then the one that comes with the request. The state of the first one is given.
fn Befallen::ways(
  self : Befallen,
  st : Tide,
) -> Array[(Int64, Int64, Tide, Bool, Bool)] {
  let any = (by : (Befalls) -> Bool) => self.first.iter().any(by)
  let ways : Array[(Int64, Int64, Tide)] = if self.told() {
    [(1L, 1L, In), (2L, 1L, In), (3L, 1L, In), (3L, 3L, In)]
  } else {
    [(1L, 1L, In)]
  }
  if any(b => b is (Turns_out(Told) | Turns_in(Told))) {
    ways.push((2L, 1L, On))
  }
  if any(b => b is Turns_in(Told)) {
    // It comes to have the second number again, which nobody has by now, or which the first one has.
    ways.push((2L, 1L, Out))
    ways.push((2L, 2L, Out))
  }
  if st is Out && any(b => b is Turns_in(_)) {
    // The first one comes to have the number that the other has.
    ways.push((if self.told() { 2L } else { 1L }, 2L, In))
  }
  // Who is pointed at is not removed: the request is refused, and no rule after it has its turn.
  let goes = any(b => b is Is_taken(_))
  let out = ways.map(w => (w.0, w.1, w.2, !goes, false))
  if goes && (self.one.by_pointer() || self.other.by_pointer()) {
    for w in ways {
      out.push((w.0, w.1, w.2, true, false))
    }
  }
  // All that lies in a quay goes with it: where the first one lies there too, nothing is left to be spoken of.
  if any(b => b is Quay_taken) {
    for w in ways {
      out.push((w.0, w.1, w.2, !goes, true))
    }
  }
  out
}

///|
fn Befallen::open(
  self : Befallen,
) -> (@m.Module, @m.Interaction[Haul_in, Unit, @m.System]) {
  let f = raft.f
  let haul_in : @m.Interaction[Haul_in, Unit, @m.System] = @m.interaction(
    "HaulIn",
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_row(
        "one",
        raft_name,
        missing=no,
        on_its_own="for this example",
      ),
      quay: i.arg_row(
        "quay",
        quay.name,
        missing=no,
        on_its_own="for this example",
      ),
      k: i.arg("k", @m.int),
    },
  )
  let m = @m.module_(
    "quays",
    [
      quay.part(),
      raft.part(),
      spar.part(),
      signal.part(),
      swell_.part(),
      haul_in.part(),
    ],
    wires=w => {
      w.when_asked(haul_in, (i, _) => {
        let asked = ways_to(
          Some(e => @m.by_id(e[i.one], missing=@m.skip(why="it is gone"))),
          i.one.then(f.quay),
          i.one.then(f.k),
          i.quay,
          i.k,
        )
        match self.time {
          0 =>
            // Two that are laid on one raft have one number there. All others meet in the raft.
            if self.first.iter().all(b => b is Is_laden(_)) {
              self.first.mapi((at, b) => b.step(asked, spar_pen, Some(at)))
            } else {
              self.first.mapi((at, b) => b.step(asked, raft_pen, Some(at)))
            }
          1 => self.first.map(b => b.step(asked, raft_pen, None))
          _ =>
            [
              // It goes along with whatever is taken away then.
              @m.at(
                signal,
                (e : @m.Event[Signal, Haul_in]) => {
                  signal_pen.or_born(
                    [
                      signal.f.quay.matches(e[i.one.then(f.quay)]),
                      signal.f.k.matches(e[i.one.then(f.k)]),
                    ],
                    [
                      signal.f.raft.from(
                        if self.first[1].by_id() {
                          @m.some(e[i.one])
                        } else {
                          @m.none()
                        },
                      ),
                      // Nothing can be told of a quay that is taken away; then it is that of the first one.
                      signal.f.at.from(
                        if self.first[0] is Quay_taken {
                          e[i.one.then(f.quay)]
                        } else {
                          e[i.quay]
                        },
                      ),
                      signal.f.t.from(e[i.k]),
                    ],
                  )
                },
                (_, _) => {
                  in_its_turn(
                    signal_pen,
                    Some(0),
                    @m.always(@m.skip(why="there is one")),
                  )
                },
              ),
              self.first[0].step(asked, signal_pen, Some(1)),
            ]
        }
      })
      let s = signal.f
      if self.time == 2 {
        w.on(signal.born(), [
          self.first[1].step(
            ways_to(
              Some(e => {
                @m.by_maybe(
                  e[s.raft],
                  none=@m.skip(why="it is not told"),
                  missing=@m.skip(why="it is gone"),
                )
              }),
              s.quay,
              s.k,
              s.at,
              s.t,
            ),
            raft_pen,
            None,
          ),
        ])
      }
      if self.time == 3 {
        w.on(signal.born(), [
          @m.at(
            swell_,
            (e : @m.Event[Swell_, Signal]) => {
              swell__pen.or_born(
                [swell_.f.quay.matches(e[s.quay]), swell_.f.k.matches(e[s.k])],
                [swell_.f.at.from(e[s.at]), swell_.f.t.from(e[s.t])],
              )
            },
            (_, _) => @m.always(@m.skip(why="there is one")),
          ),
        ])
        w.on(swell_.born(), [
          self.first[1].step(
            ways_to(None, swell_.f.quay, swell_.f.k, swell_.f.at, swell_.f.t),
            raft_pen,
            None,
          ),
        ])
      }
      let made = []
      let in_ = []
      let on = []
      let out = []
      let laden = []
      for nr, rule in [self.one, self.other] {
        let n = nr.to_int64() + 1
        match rule {
          When_made(c) => made.push(c.step(n))
          When_in(c) => in_.push(c.step(n))
          When_on(c) => on.push(c.step(n))
          When_out(c) => out.push(c.step(n))
          When_laden(c) => laden.push(c.step(n))
        }
      }
      if !made.is_empty() {
        w.on(raft.born(), made)
      }
      if !in_.is_empty() {
        w.on(f.st.enters(In), in_)
      }
      if !on.is_empty() {
        w.on(f.st.enters(On), on)
      }
      if !out.is_empty() {
        w.on(f.st.enters(Out), out)
      }
      if !laden.is_empty() {
        w.on(spar.born(), laden)
      }
    },
  )
  (m, haul_in)
}

///|
/// Some numbers told from outside, as `3/12` or `0,1`.
fn numbers_told(name : String, apart : String) -> Array[Int32]? raise {
  match @env.get_env_var(name) {
    Some(text) => {
      let out = []
      for one in text.split(apart) {
        out.push(@string.parse_int(one))
      }
      Some(out)
    }
    None => None
  }
}

///|
/// Two rafts lie in a quay, or in two, each with a spar on it; and the request is made.
async fn Befallen::hauled(
  haul_in : @m.Interaction[Haul_in, Unit, @m.System],
  trial : @trial.Trial,
  st : Tide,
  way : (Int64, Int64, Tide, Bool, Bool),
) -> String {
  let (told, second, st_of_other, points, apart) = way
  let q = trial.seed(quay, [@trial.holds(quay.f.n, 0L)])
  let at_quay = if apart {
    trial.seed(quay, [@trial.holds(quay.f.n, 0L)])
  } else {
    q
  }
  let seeded = (
    q : @m.Id[Quay],
    k : Int64,
    m : Int64,
    st : Tide,
    to : @m.Id[Raft]?,
  ) => {
    let id = trial.seed(raft, [
      @trial.holds(raft.f.quay, q),
      @trial.holds(raft.f.k, k),
      @trial.holds(raft.f.m, m),
      @trial.holds(raft.f.to, to.map(id => id.pointer())),
      @trial.holds(raft.f.n, 0L),
      @trial.holds(raft.f.st, st),
    ])
    ignore(
      trial.seed(spar, [
        @trial.holds(spar.f.raft, id),
        @trial.holds(spar.f.quay, q),
        @trial.holds(spar.f.k, k),
        @trial.holds(spar.f.j, 1L),
        @trial.holds(spar.f.n, 0L),
      ]),
    )
    id
  }
  let id = seeded(q, 1L, second, st, None)
  ignore(
    seeded(at_quay, 2L, 2L, st_of_other, if points { Some(id) } else { None }),
  )
  outcome(
    trial,
    () => {
      ignore(
        trial
        .app()
        .dispatch(haul_in, by=trial.door().system("c"), [
          haul_in.f.one.to(id),
          haul_in.f.quay.to(at_quay),
          haul_in.f.k.to(told),
        ]),
      )
    },
    () => "done",
  )
}

///|
async test "the start knows of all that may befall a row before the rules that go by it" {
  let part = numbers_told("AXIOM_BEFALLEN_PART", "/")
  let times_told = numbers_told("AXIOM_BEFALLEN", ",")
  let at = numbers_told("AXIOM_BEFALLEN_AT", ",")
  let is_told = !(part is None && times_told is None && at is None)
  let (nth, of) = match (part, at) {
    (Some([nth, of]), _) => (nth, of)
    (_, Some(_)) => (0, 1)
    _ => (0, 2003)
  }
  let all = befallen_all(times_told.unwrap_or([0, 1, 2, 3]))
  let wrong = []
  let came : Map[String, Int32] = Map([])
  let seen = (what : String) => came[what] = came.get(what).unwrap_or(0) + 1
  for nr, one in all {
    guard nr % of == nth && (at is None || (at is Some(at) && at.contains(nr))) else {
      continue
    }
    let (m, haul_in) = one.open()
    let trial = opened_unsaid([m], @app.sqlite(":memory:")) catch {
      @app.Rejected(found) =>
        fail("not opened: \{nr} \{one.t()}: \{@debug.to_string(found)}")
    }
    let asks = asked_at_the_start(trial)
    let mut asked = false
    for st in all_tide {
      for way in one.ways(st) {
        let got = Befallen::hauled(haul_in, trial, st, way)
        seen(
          "a dispatch: \{if got.has_prefix("BROKEN") { "broken" } else { got }}",
        )
        if got.has_prefix("BROKEN") {
          wrong.push(
            "\{nr} \{one.t()} from \{@m.Choice::text(st)}, \{@debug.to_string(way)}: \{got}",
          )
        }
        if got == "needs an order" {
          asked = true
        }
      }
    }
    trial.close()
    seen(
      match (asks, asked) {
        (true, true) => "a declaration: both ask"
        (true, false) => {
          if is_told {
            println("ONLY THE START \{nr} \{one.t()}")
          }
          "a declaration: only the start asks"
        }
        (false, false) => "a declaration: none asks"
        // It is told by the dispatch in other words, and is among those that are wrong.
        (false, true) => "a declaration: only a dispatch asks"
      },
    )
  }
  if is_told {
    println("BEFALLEN \{all.length()}")
    for what, n in came {
      println("CAME \{n} \{what}")
    }
  } else {
    assert_eq(all.length(), 346_396)
    for
      what in [
        "a declaration: both ask", "a declaration: only the start asks", "a declaration: none asks",
        "a dispatch: done", "a dispatch: needs an order",
      ] {
      assert_true(came.contains(what), msg="none is \{what}")
    }
  }
  assert_eq(wrong, [])
}
