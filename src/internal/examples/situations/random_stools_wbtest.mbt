// Random rules about the stools of a hall: two columns, arms with an otherwise, moves that set
// something along, a second state, two derived columns read by conditions and values, twins that go by
// a total they move themselves. Each is asked once by the arm and once by the set.

///|
async test "every order not said against comes to what the engine does" {
  let tries = Tries::new("stools")
  // Every rule says where it stands, and many a number is nought to begin with.
  let only_said = @env.get_env_var("AXIOM_RANDOM_SAID") is Some(_)
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 31UL)
    let said = if only_said { 0 } else { dice.roll(3) }
    let small = (n : Int32) => dice.roll(n).to_int64()
    let v = () => {
      match dice.roll(9) {
        0 => By
        1 => K
        2 => OtherOf
        3 => Most
        4 => TheSum
        5 => PlusBy
        6 => Plus(1L + small(2))
        _ => Lit(small(3))
      }
    }
    let act = () => {
      let move_ = match dice.roll(8) {
        0 | 1 => 1
        2 | 3 => 2
        4 => 3
        _ => 0
      }
      let n = if dice.roll(2) == 0 { Some(v()) } else { None }
      let m = if dice.roll(3) == 0 { Some(v()) } else { None }
      if move_ == 0 && n is None && m is None {
        ({ n: Some(Plus(1L)), m: None, move_: 0, } : Act)
      } else {
        { n, m, move_, }
      }
    }
    let cond = () => {
      match dice.roll(10) {
        0 => NLess(1L + small(4))
        1 => MLess(1L + small(3))
        2 => IsP
        3 => KMost
        4 => NBy
        5 => Sum(1L + small(10))
        6 => Held(small(3))
        7 => Counts(1L + small(3))
        _ => All
      }
    }
    let twin = dice.roll(4) == 0
    let ones : Array[R] = Array::makei(1 + dice.roll(3), i => {
      let how = match dice.roll(12) {
        0 => New_(i.to_int64())
        1 =>
          Most_(
            match dice.roll(4) {
              0 => Lit(small(6))
              1 => By
              2 => TheSum
              _ => Plus(1L)
            },
          )
        2 | 3 | 4 => ByK([1L, 3L, 6L][dice.roll(3)], dice.roll(2) == 0)
        5 => OrMake([1L, 6L, 7L][dice.roll(3)])
        _ =>
          Each(
            if dice.roll(4) == 0 {
              Some(1 + dice.roll(2))
            } else {
              None
            },
            dice.roll(6) == 0,
            dice.roll(5) == 0,
            dice.roll(4) == 0,
          )
      }
      let cond = cond()
      // What is not asked by the set cannot say how many are taken, or that there has to be one.
      let other = if dice.roll(4) == 0 &&
        !(how is Each(Some(_), _, _, _) || how is Each(_, true, _, _)) {
        Some(act())
      } else {
        None
      }
      let how = if cond.by_arm() && how is Each(_, _, old, falling) {
        Each(None, false, old, falling)
      } else {
        how
      }
      {
        how,
        cond,
        yes: act(),
        other,
        place: if said == 0 {
          Some(i)
        } else if said == 1 && dice.roll(2) == 0 {
          Some(dice.roll(2))
        } else {
          None
        },
      }
    })
    // Two that are nearly the same are what the exceptions are about.
    if twin && ones.length() >= 2 {
      let a = ones[0]
      ones[1] = match dice.roll(4) {
        0 => { ..a, place: ones[1].place, }
        1 =>
          {
            ..a,
            place: ones[1].place,
            cond: ones[1].cond,
            how: match a.how {
              Each(_, _, old, falling) => Each(None, false, old, falling)
              h => h
            },
          }
        2 =>
          {
            ..a,
            place: ones[1].place,
            how: if a.how is (Each(_, _, _, _) | ByK(_, _) | OrMake(_)) {
              ByK(1L, dice.roll(2) == 0)
            } else {
              a.how
            },
          }
        _ =>
          {
            ..a,
            place: ones[1].place,
            yes: { n: Some(Lit(1L)), m: ones[1].yes.m, move_: a.yes.move_, },
          }
      }
    }
    // One moves a row, another goes by a total after it, and of a third nothing is said: what the third
    // does may come to count for the second only by what the first does.
    if said != 0 && ones.length() == 3 && dice.roll(2) == 0 {
      let plain = (r : R) => {
        match r.how {
          Each(_, _, old, falling) =>
            { ..r, how: Each(None, false, old, falling), }
          Most_(_) | New_(_) => { ..r, how: ByK(3L, false), }
          _ => r
        }
      }
      ones[0] = {
        ..plain(ones[0]),
        place: Some(0),
        yes: { ..ones[0].yes, move_: 1 + dice.roll(2), },
      }
      ones[1] = {
        ..plain(ones[1]),
        place: Some(1),
        cond: match dice.roll(4) {
          0 | 1 => Sum(1L + small(10))
          2 => Held(small(3))
          _ => Counts(1L + small(3))
        },
      }
      ones[2] = { ..ones[2], place: None, }
      if dice.roll(2) == 0 {
        ones[0] = { ..ones[0], how: ByK(1L, false), cond: All, }
        ones[1] = { ..ones[1], how: ByK(3L, false), }
        ones[2] = { ..ones[2], how: ByK(1L, false), }
      }
    }
    // Two causes that do the same to one stool, which goes by a total that it is counted in itself:
    // the second finds what the first has done, and no order is asked for.
    let alike = said != 0 && dice.roll(6) == 0
    if alike {
      let k = [1L, 3L, 6L][dice.roll(3)]
      let small_total = match dice.roll(4) {
        0 | 1 => Sum(1L + small(10))
        2 => Held(small(3))
        _ => Counts(1L + small(3))
      }
      let by_total = dice.roll(3)
      ones[0] = {
        how: if dice.roll(3) == 0 {
          OrMake(k)
        } else {
          ByK(k, false)
        },
        cond: if by_total == 0 {
          All
        } else {
          small_total
        },
        yes: {
          n: Some(if by_total < 2 { TheSum } else { Plus(1L + small(2)) }),
          m: None,
          move_: if dice.roll(3) == 0 {
            1
          } else {
            0
          },
        },
        other: None,
        place: None,
      }
      if dice.roll(2) == 0 {
        ones.truncate(1)
      }
    }
    if dice.roll(2) == 0 {
      ones.rev_in_place()
    }
    let by = Array::makei(if alike { 2 } else { 1 + dice.roll(2) }, _ => {
      1L + small(4)
    })
    let stools = Array::makei(1 + dice.roll(3), i => {
      (
        1L + 2L * i.to_int64(),
        if only_said {
          small(2)
        } else {
          small(4)
        },
        small(3),
        ["p", "p", "p", "h"][dice.roll(4)],
      )
    })
    let most = small(7)
    let few = dice.roll(2) == 0
    let run = async fn(ones : Array[R], set : Bool) {
      tries.on(store => {
        engine_does(store, ones, set, by, stools, most, few, tries~)
      })
    }
    let (arm, got) = (run(ones, false), run(ones, true))
    let hand = all_orders(ones, by, stools, most, few)
    let show = "\{seed} [\{ones.map(o => o.t()).join("; ")}] by \{@debug.to_string(by)} stools \{@debug.to_string(stools)} most \{most}\{if few { " sum of the held" } else { "" }}"
    if arm != got {
      tries.differs(
        "\{show}\n  asked by the arm \{arm}\n  by the set       \{got}",
      )
    }
    let end = tries.compare(
      got,
      hand,
      said=said == 0,
      show,
      listed_turned=async fn() { run(ones.rev(), true) },
      with_all_said=async fn() {
        let ones = ones.mapi((i, one) => { ..one, place: Some(i), })
        (run(ones, true), all_orders(ones, by, stools, most, few))
      },
    )
    if ones.any(r => r.cond is Counts(_)) {
      tries.note("whether somebody counts, \{end}")
    }
    if by.length() == 2 && ones.any(r => r.alike_and_by_total()) {
      tries.note("twins that go by a total, \{end}")
    }
  }
  tries.ends([
    "all said: done", "all said: refused", "free: done", "free: needs an order",
    "said after all: done", "twins that go by a total, free: needs an order", "whether somebody counts, all said: done",
    "whether somebody counts, free: needs an order",
  ])
}

///|
/// Whether it does the same for each of two causes, to one row, and goes by a total which that row is
/// counted in; and it is not said which comes first.
fn R::alike_and_by_total(self : R) -> Bool {
  let arms = match self.other {
    Some(other) => [self.yes, other]
    None => [self.yes]
  }
  let values = []
  for arm in arms {
    values.append([arm.n, arm.m].iter().filter_map(v => v).to_array())
  }
  self.place is None &&
  self.how is (ByK(_, _) | OrMake(_)) &&
  !(self.cond is NBy) &&
  !values.any(v => v is (By | PlusBy)) &&
  (self.cond.by_arm() || values.any(v => v is TheSum))
}
