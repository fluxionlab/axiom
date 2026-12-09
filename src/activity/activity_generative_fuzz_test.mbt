///|
/// Deterministic mulberry32 PRNG for reproducible workflow generative fuzzing.
priv struct FuzzActRng {
  mut state : UInt32
}

///|
fn FuzzActRng::new(seed : Int32) -> FuzzActRng {
  let u = seed.reinterpret_as_uint()
  { state: u * 0x9E3779B9U + 0x7F4A7C15U, }
}

///|
fn FuzzActRng::next_u32(self : FuzzActRng) -> UInt32 {
  self.state = self.state + 0x6D2B79F5U
  let mut t = self.state
  t = (t ^ (t >> 15)) * (t | 1U)
  t = t ^ (t + (t ^ (t >> 7)) * (t | 61U))
  t ^ (t >> 14)
}

///|
fn FuzzActRng::next_int(self : FuzzActRng, bound : Int32) -> Int32 {
  if bound <= 1 {
    return 0
  }
  (self.next_u32() % bound.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn FuzzActRng::chance(
  self : FuzzActRng,
  numerator : Int32,
  denominator : Int32,
) -> Bool {
  self.next_int(denominator) < numerator
}

///|
fn[T] FuzzActRng::pick(self : FuzzActRng, items : Array[T]) -> T {
  items[self.next_int(items.length())]
}

///|
/// Parses a positive integer seed count from an optional string value.
fn fuzz_act_parse_seed_count(raw : String?, default_count : Int32) -> Int32 {
  match raw {
    None => default_count
    Some(s) => {
      let trimmed = s.trim().to_owned()
      if trimmed.length() == 0 {
        return default_count
      }
      let mut acc = 0
      for ch in trimmed {
        if ch >= '0' && ch <= '9' {
          acc = acc * 10 + (ch.to_int() - '0'.to_int())
          if acc > 100000 {
            return 100000
          }
        } else {
          return default_count
        }
      }
      if acc > 0 {
        acc
      } else {
        default_count
      }
    }
  }
}

///|
/// Reads `AXIOM_ACTIVITY_FUZZ_SEEDS` via `@driver.get_env` (zero FFI in `src/activity/`).
/// Defaults to `40` seeds for steady-state CI.
fn fuzz_act_seed_count() -> Int32 {
  fuzz_act_parse_seed_count(@driver.get_env("AXIOM_ACTIVITY_FUZZ_SEEDS"), 40)
}

///|
fn fuzz_act_sort_strings(xs : Array[String]) -> Array[String] {
  let out = xs.copy()
  out.sort()
  out
}

///|
/// Condition attached to an outgoing branch of a generated `ExclusiveSplit` gateway.
priv enum FuzzActExclCond {
  RouteEq(Int32)
  NamedRouteEq(Int32)
  DefaultBranch
}

///|
priv struct FuzzActExclBranch {
  cond : FuzzActExclCond
  seq : FuzzActSeq
}

///|
/// Generated workflow AST segment (pure declarative tree, independent of `ActivityCall`).
priv enum FuzzActSeg {
  Interaction(name~ : String, role~ : String?)
  Group(
    name~ : String,
    kind~ : @activity.GroupKind,
    branches~ : Array[FuzzActSeq],
  )
  Parallel(
    split_name~ : String,
    join_name~ : String,
    branches~ : Array[FuzzActSeq],
  )
  Exclusive(
    split_name~ : String,
    join_name~ : String,
    branches~ : Array[FuzzActExclBranch],
  )
}

///|
priv struct FuzzActSeq {
  name : String
  segs : Array[FuzzActSeg]
}

///|
priv struct FuzzActInterMeta {
  name : String
  role : String?
}

///|
priv struct FuzzActGenResult {
  activity : @activity.Activity
  activity_name : String
  root_seq : FuzzActSeq
  all_interactions : Array[FuzzActInterMeta]
  role_by_interaction : Map[String, String]
  has_any : Bool
  has_every : Bool
  has_race : Bool
  has_nested_group : Bool
  has_exclusive : Bool
  has_parallel : Bool
  has_role_guard : Bool
}

///|
fn fuzz_act_describe_seq(seq : FuzzActSeq) -> String {
  let parts : Array[String] = []
  for seg in seq.segs {
    match seg {
      FuzzActSeg::Interaction(name~, role~) =>
        match role {
          Some(r) => parts.push(name + "@" + r)
          None => parts.push(name)
        }
      FuzzActSeg::Group(name~, kind~, branches~) => {
        let bs = branches.map(fuzz_act_describe_seq).join(" | ")
        parts.push(kind.as_str() + "(" + name + ": " + bs + ")")
      }
      FuzzActSeg::Parallel(split_name~, join_name~, branches~) => {
        let bs = branches.map(fuzz_act_describe_seq).join(" || ")
        parts.push("par(" + split_name + "->" + join_name + ": " + bs + ")")
      }
      FuzzActSeg::Exclusive(split_name~, join_name~, branches~) => {
        let bs = branches
          .map(fn(eb) {
            let tag = match eb.cond {
              FuzzActExclCond::RouteEq(k) => "p==" + k.to_string()
              FuzzActExclCond::NamedRouteEq(k) => "g==" + k.to_string()
              FuzzActExclCond::DefaultBranch => "default"
            }
            tag + "=>" + fuzz_act_describe_seq(eb.seq)
          })
          .join(" ; ")
        parts.push("xor(" + split_name + "->" + join_name + ": " + bs + ")")
      }
    }
  }
  "[" + parts.join(" -> ") + "]"
}

///|
fn fuzz_act_generate(rng : FuzzActRng, seed : Int32) -> FuzzActGenResult {
  let tag = "s" + seed.to_string() + "_"
  let roles : Array[String] = ["admin", "reviewer", "operator"]
  let mut inter_ctr = 0
  let mut group_ctr = 0
  let mut seq_ctr = 0
  let mut gw_ctr = 0
  let mut has_any = false
  let mut has_every = false
  let mut has_race = false
  let mut has_nested_group = false
  let mut has_exclusive = false
  let mut has_parallel = false
  let mut has_role_guard = false
  let all_interactions : Array[FuzzActInterMeta] = []
  let role_by_interaction : Map[String, String] = Map([])

  fn mk_inter() -> FuzzActSeg {
    let name = "fz_" + tag + "i" + inter_ctr.to_string()
    inter_ctr = inter_ctr + 1
    let role : String? = if rng.chance(45, 100) {
      let r = rng.pick(roles)
      has_role_guard = true
      role_by_interaction.set(name, r)
      Some(r)
    } else {
      None
    }
    all_interactions.push({ name, role, })
    FuzzActSeg::Interaction(name~, role~)
  }

  fn gen_seq(depth : Int32, inside_group : Bool) -> FuzzActSeq {
    let seq_name = "fz_" + tag + "q" + seq_ctr.to_string()
    seq_ctr = seq_ctr + 1
    let seg_count = if depth == 0 {
      1 + rng.next_int(3)
    } else {
      1 + rng.next_int(2)
    }
    let segs : Array[FuzzActSeg] = []
    for i = 0; i < seg_count; i = i + 1 {
      if depth < 2 {
        let roll = rng.next_int(100)
        // ExclusiveSplit is only valid when preceded by a segment in the same sequence (i >= 1)
        if i >= 1 && roll < 28 {
          has_exclusive = true
          let split_name = "fz_" + tag + "xs" + gw_ctr.to_string()
          let join_name = "fz_" + tag + "xj" + gw_ctr.to_string()
          gw_ctr = gw_ctr + 1
          let b_count = 2 + rng.next_int(2) // 2..3 branches
          let has_default = rng.chance(72, 100)
          let default_pos = if has_default { rng.next_int(b_count) } else { -1 }
          let branches : Array[FuzzActExclBranch] = []
          let mut route_num = 0
          for b = 0; b < b_count; b = b + 1 {
            let cond = if b == default_pos {
              FuzzActExclCond::DefaultBranch
            } else {
              let k = route_num
              route_num = route_num + 1
              if rng.chance(50, 100) {
                FuzzActExclCond::RouteEq(k)
              } else {
                FuzzActExclCond::NamedRouteEq(k)
              }
            }
            let b_seq = gen_seq(depth + 1, inside_group)
            branches.push({ cond, seq: b_seq, })
          }
          segs.push(FuzzActSeg::Exclusive(split_name~, join_name~, branches~))
        } else if roll >= 28 && roll < 62 {
          let gname = "fz_" + tag + "g" + group_ctr.to_string()
          group_ctr = group_ctr + 1
          let kind_idx = rng.next_int(3)
          let kind = match kind_idx {
            0 => {
              has_any = true
              @activity.GroupKind::Any
            }
            1 => {
              has_every = true
              @activity.GroupKind::Every
            }
            _ => {
              has_race = true
              @activity.GroupKind::Race
            }
          }
          if inside_group {
            has_nested_group = true
          }
          let b_count = 2 + rng.next_int(2) // 2..3 branches
          let branches : Array[FuzzActSeq] = []
          for _b = 0; _b < b_count; _b = _b + 1 {
            branches.push(gen_seq(depth + 1, true))
          }
          segs.push(FuzzActSeg::Group(name=gname, kind~, branches~))
        } else if roll >= 62 && roll < 82 {
          has_parallel = true
          let split_name = "fz_" + tag + "ps" + gw_ctr.to_string()
          let join_name = "fz_" + tag + "pj" + gw_ctr.to_string()
          gw_ctr = gw_ctr + 1
          let b_count = 2 + rng.next_int(2) // 2..3 branches
          let branches : Array[FuzzActSeq] = []
          for _b = 0; _b < b_count; _b = _b + 1 {
            branches.push(gen_seq(depth + 1, inside_group))
          }
          segs.push(FuzzActSeg::Parallel(split_name~, join_name~, branches~))
        } else {
          segs.push(mk_inter())
        }
      } else {
        segs.push(mk_inter())
      }
    }
    { name: seq_name, segs, }
  }

  let root_seq = gen_seq(0, false)
  let activity_name = "fzAct" + seed.to_string()
  let activity = fuzz_act_build_activity(activity_name, root_seq)
  {
    activity,
    activity_name,
    root_seq,
    all_interactions,
    role_by_interaction,
    has_any,
    has_every,
    has_race,
    has_nested_group,
    has_exclusive,
    has_parallel,
    has_role_guard,
  }
}

///|
/// Builds an immutable `@activity.Activity` from a generated `FuzzActSeq` AST.
fn fuzz_act_build_activity(
  act_name : String,
  root_seq : FuzzActSeq,
) -> @activity.Activity {
  let tr_ctr : Ref[Int32] = Ref(0)
  fn next_tr_name() -> String {
    let id = tr_ctr.val
    tr_ctr.val = id + 1
    "tr_" + act_name + "_" + id.to_string()
  }

  fn build_seq_activity(name : String, seq : FuzzActSeq) -> @activity.Activity {
    let interactions : Array[@core.Interaction] = []
    let groups : Array[@activity.ActivityGroup] = []
    let gateways : Array[@activity.Gateway] = []
    let transfers : Array[@activity.Transfer] = []

    fn emit_seq(s : FuzzActSeq) -> (String, String) {
      let mut first_entry = ""
      let mut prev_exit = ""
      for i = 0; i < s.segs.length(); i = i + 1 {
        let (cur_entry, cur_exit) = match s.segs[i] {
          FuzzActSeg::Interaction(name=iname, role~) => {
            let conds : @core.Conditions? = match role {
              Some(r) =>
                Some(
                  @core.Conditions::single(
                    @core.Condition::new(
                      "fz_rc_" + iname,
                      handler_name=Some("fz_role_" + r),
                    ),
                  ),
                )
              None => None
            }
            interactions.push(
              @core.Interaction::new(
                name=iname,
                action=@core.Action::new(
                  iname,
                  kind=@core.ActionKind::Custom(iname),
                ),
                conditions=conds,
              ),
            )
            (iname, iname)
          }
          FuzzActSeg::Group(name=gname, kind~, branches~) => {
            let child_acts : Array[@activity.Activity] = []
            for b in branches {
              child_acts.push(build_seq_activity(b.name, b))
            }
            groups.push(
              @activity.ActivityGroup::new(gname, kind~, activities=child_acts),
            )
            (gname, gname)
          }
          FuzzActSeg::Parallel(split_name~, join_name~, branches~) => {
            gateways.push(@activity.Gateway::parallel_split(split_name))
            gateways.push(@activity.Gateway::parallel_join(join_name))
            for b in branches {
              let (b_entry, b_exit) = emit_seq(b)
              transfers.push(
                @activity.Transfer::new(
                  next_tr_name(),
                  source=split_name,
                  target=b_entry,
                ),
              )
              transfers.push(
                @activity.Transfer::new(
                  next_tr_name(),
                  source=b_exit,
                  target=join_name,
                ),
              )
            }
            (split_name, join_name)
          }
          FuzzActSeg::Exclusive(split_name~, join_name~, branches~) => {
            gateways.push(@activity.Gateway::exclusive_split(split_name))
            gateways.push(@activity.Gateway::exclusive_join(join_name))
            for eb in branches {
              let (b_entry, b_exit) = emit_seq(eb.seq)
              let split_tr = match eb.cond {
                FuzzActExclCond::RouteEq(k) =>
                  @activity.Transfer::conditional(
                    next_tr_name(),
                    source=split_name,
                    target=b_entry,
                    predicate=@core.BoolExp::atom(
                      "payload.route",
                      @core.MatchOp::Eq(Json::number(k.to_double())),
                    ),
                  )
                FuzzActExclCond::NamedRouteEq(k) =>
                  @activity.Transfer::guarded(
                    next_tr_name(),
                    source=split_name,
                    target=b_entry,
                    guard_name="fz_route_" + k.to_string(),
                  )
                FuzzActExclCond::DefaultBranch =>
                  @activity.Transfer::default_branch(
                    next_tr_name(),
                    source=split_name,
                    target=b_entry,
                  )
              }
              transfers.push(split_tr)
              transfers.push(
                @activity.Transfer::new(
                  next_tr_name(),
                  source=b_exit,
                  target=join_name,
                ),
              )
            }
            (split_name, join_name)
          }
        }
        if i == 0 {
          first_entry = cur_entry
        } else {
          transfers.push(
            @activity.Transfer::new(
              next_tr_name(),
              source=prev_exit,
              target=cur_entry,
            ),
          )
        }
        prev_exit = cur_exit
      }
      (first_entry, prev_exit)
    }

    ignore(emit_seq(seq))
    @activity.Activity::new(name, interactions~, groups~, gateways~, transfers~)
  }

  build_seq_activity(act_name, root_seq)
}

// ============================================================================
// Independent Denotational Workflow State Machine Oracle
// (Zero calls to production ActivityCall::initial_state / advance_state /
//  available_interactions / ActivityStateData serialization.)
// ============================================================================

///|
/// Controlled bad-truth mutations for oracle sensitivity self-verification (`[Q05-C3-Z3]`).
priv enum FuzzActBadTruth {
  Clean
  SkipAnyPruning
  PrematureParallelJoin
  WrongExclusiveBranch
  SkipStateVersionBump
  IgnoreRoleRejection
}

///|
priv enum OracleNodeState {
  AtInteraction(name~ : String)
  AtGroup(
    name~ : String,
    kind~ : @activity.GroupKind,
    active_branches~ : Array[(Int32, OracleSeqState)],
  )
  AtParallel(
    split_name~ : String,
    join_name~ : String,
    branches~ : Array[OracleSeqState],
  )
  AtExclusive(
    split_name~ : String,
    join_name~ : String,
    branch_idx~ : Int32,
    branch_state~ : OracleSeqState,
  )
}

///|
priv enum OracleSeqState {
  Done
  Active(seg_idx~ : Int32, node~ : OracleNodeState)
}

///|
fn oracle_collect_heads_seg(seg : FuzzActSeg, out : Map[String, Bool]) -> Unit {
  match seg {
    FuzzActSeg::Interaction(name~, ..) => out.set(name, true)
    FuzzActSeg::Group(branches~, ..) | FuzzActSeg::Parallel(branches~, ..) =>
      for b in branches {
        if !b.segs.is_empty() {
          oracle_collect_heads_seg(b.segs[0], out)
        }
      }
    FuzzActSeg::Exclusive(branches~, ..) =>
      for eb in branches {
        if !eb.seq.segs.is_empty() {
          oracle_collect_heads_seg(eb.seq.segs[0], out)
        }
      }
  }
}

///|
fn oracle_head_interactions(root_seq : FuzzActSeq) -> Map[String, Bool] {
  let heads : Map[String, Bool] = Map([])
  if !root_seq.segs.is_empty() {
    oracle_collect_heads_seg(root_seq.segs[0], heads)
  }
  heads
}

///|
fn oracle_enter_seq(
  seq : FuzzActSeq,
  seg_idx : Int32,
  route_opt : Int32?,
  bad_truth : FuzzActBadTruth,
) -> Result[OracleSeqState, String] {
  if seg_idx >= seq.segs.length() {
    return Ok(OracleSeqState::Done)
  }
  match seq.segs[seg_idx] {
    FuzzActSeg::Interaction(name~, ..) =>
      Ok(
        OracleSeqState::Active(
          seg_idx~,
          node=OracleNodeState::AtInteraction(name~),
        ),
      )
    FuzzActSeg::Group(name~, kind~, branches~) => {
      let active_branches : Array[(Int32, OracleSeqState)] = []
      for i = 0; i < branches.length(); i = i + 1 {
        match oracle_enter_seq(branches[i], 0, route_opt, bad_truth) {
          Ok(bst) => active_branches.push((i, bst))
          Err(e) => return Err(e)
        }
      }
      Ok(
        OracleSeqState::Active(
          seg_idx~,
          node=OracleNodeState::AtGroup(name~, kind~, active_branches~),
        ),
      )
    }
    FuzzActSeg::Parallel(split_name~, join_name~, branches~) => {
      let b_states : Array[OracleSeqState] = []
      for b in branches {
        match oracle_enter_seq(b, 0, route_opt, bad_truth) {
          Ok(bst) => b_states.push(bst)
          Err(e) => return Err(e)
        }
      }
      Ok(
        OracleSeqState::Active(
          seg_idx~,
          node=OracleNodeState::AtParallel(
            split_name~,
            join_name~,
            branches=b_states,
          ),
        ),
      )
    }
    FuzzActSeg::Exclusive(split_name~, join_name~, branches~) => {
      let mut chosen : Int32? = None
      let mut default_idx : Int32? = None
      for i = 0; i < branches.length(); i = i + 1 {
        match branches[i].cond {
          FuzzActExclCond::DefaultBranch => default_idx = Some(i)
          FuzzActExclCond::RouteEq(k) | FuzzActExclCond::NamedRouteEq(k) =>
            match route_opt {
              Some(rv) if rv == k => {
                chosen = Some(i)
                break
              }
              _ => ()
            }
        }
      }
      let normal_target : Int32? = match chosen {
        Some(idx) => Some(idx)
        None => default_idx
      }
      let selected = match normal_target {
        None => return Err("NoMatchingGatewayBranch:" + split_name)
        Some(idx) =>
          match bad_truth {
            FuzzActBadTruth::WrongExclusiveBranch =>
              (idx + 1) % branches.length()
            _ => idx
          }
      }
      match oracle_enter_seq(branches[selected].seq, 0, route_opt, bad_truth) {
        Err(e) => Err(e)
        Ok(OracleSeqState::Done) =>
          oracle_enter_seq(seq, seg_idx + 1, route_opt, bad_truth)
        Ok(inner) =>
          Ok(
            OracleSeqState::Active(
              seg_idx~,
              node=OracleNodeState::AtExclusive(
                split_name~,
                join_name~,
                branch_idx=selected,
                branch_state=inner,
              ),
            ),
          )
      }
    }
  }
}

///|
fn oracle_initial_state(
  root_seq : FuzzActSeq,
  bad_truth : FuzzActBadTruth,
) -> OracleSeqState {
  match oracle_enter_seq(root_seq, 0, None, bad_truth) {
    Ok(st) => st
    Err(_) => OracleSeqState::Done
  }
}

///|
fn oracle_collect_available(st : OracleSeqState, out : Array[String]) -> Unit {
  match st {
    OracleSeqState::Done => ()
    OracleSeqState::Active(node~, ..) =>
      match node {
        OracleNodeState::AtInteraction(name~) => out.push(name)
        OracleNodeState::AtGroup(active_branches~, ..) =>
          for pair in active_branches {
            oracle_collect_available(pair.1, out)
          }
        OracleNodeState::AtParallel(branches~, ..) =>
          for b in branches {
            oracle_collect_available(b, out)
          }
        OracleNodeState::AtExclusive(branch_state~, ..) =>
          oracle_collect_available(branch_state, out)
      }
  }
}

///|
fn oracle_available(st : OracleSeqState) -> Array[String] {
  let out : Array[String] = []
  oracle_collect_available(st, out)
  out
}

///|
fn oracle_is_available(st : OracleSeqState, inter_name : String) -> Bool {
  oracle_available(st).contains(inter_name)
}

///|
fn oracle_all_done(states : Array[OracleSeqState]) -> Bool {
  for s in states {
    match s {
      OracleSeqState::Done => ()
      OracleSeqState::Active(..) => return false
    }
  }
  true
}

///|
fn oracle_any_done(states : Array[OracleSeqState]) -> Bool {
  for s in states {
    match s {
      OracleSeqState::Done => return true
      OracleSeqState::Active(..) => ()
    }
  }
  false
}

///|
fn oracle_all_group_branches_done(
  branches : Array[(Int32, OracleSeqState)],
) -> Bool {
  for pair in branches {
    match pair.1 {
      OracleSeqState::Done => ()
      OracleSeqState::Active(..) => return false
    }
  }
  true
}

///|
fn oracle_advance_seq(
  seq : FuzzActSeq,
  st : OracleSeqState,
  inter_name : String,
  route_val : Int32,
  bad_truth : FuzzActBadTruth,
) -> Result[(OracleSeqState, Bool, (Bool, Bool)?), String] {
  match st {
    OracleSeqState::Done => Ok((OracleSeqState::Done, false, None))
    OracleSeqState::Active(seg_idx~, node~) => {
      let is_first_seg = seg_idx == 0
      let is_last_seg = seg_idx == seq.segs.length() - 1
      match node {
        OracleNodeState::AtInteraction(name~) => {
          if name != inter_name {
            return Ok((st, false, None))
          }
          match oracle_enter_seq(seq, seg_idx + 1, Some(route_val), bad_truth) {
            Err(e) => Err(e)
            Ok(next_st) =>
              Ok((next_st, true, Some((is_first_seg, is_last_seg))))
          }
        }
        OracleNodeState::AtExclusive(
          split_name~,
          join_name~,
          branch_idx~,
          branch_state~,
        ) => {
          let branch_seq = match seq.segs[seg_idx] {
            FuzzActSeg::Exclusive(branches~, ..) => branches[branch_idx].seq
            _ => return Err("oracle internal: expected Exclusive segment")
          }
          match
            oracle_advance_seq(
              branch_seq, branch_state, inter_name, route_val, bad_truth,
            ) {
            Err(e) => Err(e)
            Ok((_, false, _)) => Ok((st, false, None))
            Ok((OracleSeqState::Done, true, _)) =>
              match
                oracle_enter_seq(seq, seg_idx + 1, Some(route_val), bad_truth) {
                Err(e) => Err(e)
                Ok(next_outer) =>
                  Ok((next_outer, true, Some((false, is_last_seg))))
              }
            Ok((next_inner, true, _)) =>
              Ok(
                (
                  OracleSeqState::Active(
                    seg_idx~,
                    node=OracleNodeState::AtExclusive(
                      split_name~,
                      join_name~,
                      branch_idx~,
                      branch_state=next_inner,
                    ),
                  ),
                  true,
                  Some((false, false)),
                ),
              )
          }
        }
        OracleNodeState::AtParallel(split_name~, join_name~, branches~) => {
          let decl_branches = match seq.segs[seg_idx] {
            FuzzActSeg::Parallel(branches=dbs, ..) => dbs
            _ => return Err("oracle internal: expected Parallel segment")
          }
          for i = 0; i < branches.length(); i = i + 1 {
            match
              oracle_advance_seq(
                decl_branches[i],
                branches[i],
                inter_name,
                route_val,
                bad_truth,
              ) {
              Err(e) => return Err(e)
              Ok((_, false, _)) => ()
              Ok((next_b, true, _)) => {
                let next_branches = branches.copy()
                next_branches[i] = next_b
                let join_ready = match bad_truth {
                  FuzzActBadTruth::PrematureParallelJoin =>
                    oracle_any_done(next_branches)
                  _ => oracle_all_done(next_branches)
                }
                if join_ready {
                  match
                    oracle_enter_seq(
                      seq,
                      seg_idx + 1,
                      Some(route_val),
                      bad_truth,
                    ) {
                    Err(e) => return Err(e)
                    Ok(next_outer) =>
                      return Ok(
                        (next_outer, true, Some((is_first_seg, is_last_seg))),
                      )
                  }
                } else {
                  return Ok(
                    (
                      OracleSeqState::Active(
                        seg_idx~,
                        node=OracleNodeState::AtParallel(
                          split_name~,
                          join_name~,
                          branches=next_branches,
                        ),
                      ),
                      true,
                      None,
                    ),
                  )
                }
              }
            }
          }
          Ok((st, false, None))
        }
        OracleNodeState::AtGroup(name~, kind~, active_branches~) => {
          let decl_branches = match seq.segs[seg_idx] {
            FuzzActSeg::Group(branches=dbs, ..) => dbs
            _ => return Err("oracle internal: expected Group segment")
          }
          for i = 0; i < active_branches.length(); i = i + 1 {
            let (decl_idx, b_st) = active_branches[i]
            match
              oracle_advance_seq(
                decl_branches[decl_idx],
                b_st,
                inter_name,
                route_val,
                bad_truth,
              ) {
              Err(e) => return Err(e)
              Ok((_, false, _)) => ()
              Ok((next_b, true, child_flags)) => {
                let next_active = active_branches.copy()
                next_active[i] = (decl_idx, next_b)
                match child_flags {
                  None =>
                    return Ok(
                      (
                        OracleSeqState::Active(
                          seg_idx~,
                          node=OracleNodeState::AtGroup(
                            name~,
                            kind~,
                            active_branches=next_active,
                          ),
                        ),
                        true,
                        None,
                      ),
                    )
                  Some((child_was_start, child_was_end)) =>
                    match kind {
                      @activity.GroupKind::Any =>
                        if child_was_start {
                          match next_b {
                            OracleSeqState::Done =>
                              match
                                oracle_enter_seq(
                                  seq,
                                  seg_idx + 1,
                                  Some(route_val),
                                  bad_truth,
                                ) {
                                Err(e) => return Err(e)
                                Ok(next_outer) =>
                                  return Ok(
                                    (
                                      next_outer,
                                      true,
                                      Some((is_first_seg, is_last_seg)),
                                    ),
                                  )
                              }
                            OracleSeqState::Active(..) => {
                              let kept = match bad_truth {
                                FuzzActBadTruth::SkipAnyPruning => next_active
                                _ => [(decl_idx, next_b)]
                              }
                              return Ok(
                                (
                                  OracleSeqState::Active(
                                    seg_idx~,
                                    node=OracleNodeState::AtGroup(
                                      name~,
                                      kind~,
                                      active_branches=kept,
                                    ),
                                  ),
                                  true,
                                  None,
                                ),
                              )
                            }
                          }
                        } else if oracle_all_group_branches_done(next_active) {
                          match
                            oracle_enter_seq(
                              seq,
                              seg_idx + 1,
                              Some(route_val),
                              bad_truth,
                            ) {
                            Err(e) => return Err(e)
                            Ok(next_outer) =>
                              return Ok(
                                (
                                  next_outer,
                                  true,
                                  Some((is_first_seg, is_last_seg)),
                                ),
                              )
                          }
                        } else {
                          return Ok(
                            (
                              OracleSeqState::Active(
                                seg_idx~,
                                node=OracleNodeState::AtGroup(
                                  name~,
                                  kind~,
                                  active_branches=next_active,
                                ),
                              ),
                              true,
                              None,
                            ),
                          )
                        }
                      @activity.GroupKind::Every =>
                        if oracle_all_group_branches_done(next_active) {
                          match
                            oracle_enter_seq(
                              seq,
                              seg_idx + 1,
                              Some(route_val),
                              bad_truth,
                            ) {
                            Err(e) => return Err(e)
                            Ok(next_outer) =>
                              return Ok(
                                (
                                  next_outer,
                                  true,
                                  Some((is_first_seg, is_last_seg)),
                                ),
                              )
                          }
                        } else {
                          return Ok(
                            (
                              OracleSeqState::Active(
                                seg_idx~,
                                node=OracleNodeState::AtGroup(
                                  name~,
                                  kind~,
                                  active_branches=next_active,
                                ),
                              ),
                              true,
                              None,
                            ),
                          )
                        }
                      @activity.GroupKind::Race => {
                        let branch_done = next_b is OracleSeqState::Done
                        if child_was_end || branch_done {
                          match
                            oracle_enter_seq(
                              seq,
                              seg_idx + 1,
                              Some(route_val),
                              bad_truth,
                            ) {
                            Err(e) => return Err(e)
                            Ok(next_outer) =>
                              return Ok(
                                (
                                  next_outer,
                                  true,
                                  Some((is_first_seg, is_last_seg)),
                                ),
                              )
                          }
                        } else {
                          return Ok(
                            (
                              OracleSeqState::Active(
                                seg_idx~,
                                node=OracleNodeState::AtGroup(
                                  name~,
                                  kind~,
                                  active_branches=next_active,
                                ),
                              ),
                              true,
                              None,
                            ),
                          )
                        }
                      }
                    }
                }
              }
            }
          }
          Ok((st, false, None))
        }
      }
    }
  }
}

///|
/// Independent structural JSON serializer for oracle state (for structural `@json.parse` comparison).
fn oracle_seq_to_json(st : OracleSeqState) -> Json {
  match st {
    OracleSeqState::Done => Json::object(Map([("current", Json::null())]))
    OracleSeqState::Active(node~, ..) =>
      match node {
        OracleNodeState::AtExclusive(branch_state~, ..) =>
          oracle_seq_to_json(branch_state)
        _ => Json::object(Map([("current", oracle_node_to_json(node))]))
      }
  }
}

///|
fn oracle_node_to_json(node : OracleNodeState) -> Json {
  match node {
    OracleNodeState::AtInteraction(name~) =>
      Json::object(
        Map([
          ("kind", Json::string("interaction")),
          ("node", Json::string(name)),
        ]),
      )
    OracleNodeState::AtGroup(name~, active_branches~, ..) =>
      Json::object(
        Map([
          (
            "children",
            Json::array(
              active_branches.map(fn(pair) { oracle_seq_to_json(pair.1) }),
            ),
          ),
          ("kind", Json::string("group")),
          ("node", Json::string(name)),
        ]),
      )
    OracleNodeState::AtParallel(split_name~, join_name~, branches~) =>
      Json::object(
        Map([
          ("branches", Json::array(branches.map(oracle_seq_to_json))),
          ("join", Json::string(join_name)),
          ("kind", Json::string("parallel")),
          ("split", Json::string(split_name)),
        ]),
      )
    OracleNodeState::AtExclusive(branch_state~, ..) =>
      // Unreachable via oracle_seq_to_json, handled directly above
      oracle_seq_to_json(branch_state)
  }
}

///|
/// Per-instance shadow state tracked by the independent oracle.
priv struct FuzzActShadowInstance {
  mut activity_id : String?
  mut state : OracleSeqState
  mut version : Int64
  mut event_count : Int32
  mut audit_count : Int32
  mut last_completed_inter : String?
}

///|
/// Aggregate coverage counters across a fuzz run.
priv struct FuzzActStats {
  mut seeds_run : Int32
  mut total_steps : Int32
  mut legal_steps : Int32
  mut err_missing_aid : Int32
  mut err_not_found : Int32
  mut err_mismatch : Int32
  mut err_unavailable : Int32
  mut err_role_denied : Int32
  mut err_no_matching_branch : Int32
  mut completed_instances : Int32
  mut any_seeds : Int32
  mut every_seeds : Int32
  mut race_seeds : Int32
  mut nested_group_seeds : Int32
  mut exclusive_seeds : Int32
  mut parallel_seeds : Int32
  mut role_seeds : Int32
}

///|
fn FuzzActStats::new() -> FuzzActStats {
  {
    seeds_run: 0,
    total_steps: 0,
    legal_steps: 0,
    err_missing_aid: 0,
    err_not_found: 0,
    err_mismatch: 0,
    err_unavailable: 0,
    err_role_denied: 0,
    err_no_matching_branch: 0,
    completed_instances: 0,
    any_seeds: 0,
    every_seeds: 0,
    race_seeds: 0,
    nested_group_seeds: 0,
    exclusive_seeds: 0,
    parallel_seeds: 0,
    role_seeds: 0,
  }
}

///|
priv enum FuzzExpectedErr {
  MissingActivityId
  ActivityNotFound
  ActivityInstanceMismatch
  InteractionNotAvailable
  AdmissionDenied
  NoMatchingGatewayBranch
}

///|
fn fuzz_err_matches(
  expected : FuzzExpectedErr,
  actual : @activity.ActivityStateError,
) -> Bool {
  match (expected, actual) {
    (
      FuzzExpectedErr::MissingActivityId,
      @activity.ActivityStateError::MissingActivityId(..),
    ) => true
    (
      FuzzExpectedErr::ActivityNotFound,
      @activity.ActivityStateError::ActivityNotFound(..),
    ) => true
    (
      FuzzExpectedErr::ActivityInstanceMismatch,
      @activity.ActivityStateError::ActivityInstanceMismatch(..),
    ) => true
    (
      FuzzExpectedErr::InteractionNotAvailable,
      @activity.ActivityStateError::InteractionNotAvailable(..),
    ) => true
    (
      FuzzExpectedErr::AdmissionDenied,
      @activity.ActivityStateError::AdmissionDenied(..),
    ) => true
    (
      FuzzExpectedErr::NoMatchingGatewayBranch,
      @activity.ActivityStateError::NoMatchingGatewayBranch(..),
    ) => true
    _ => false
  }
}

///|
fn fuzz_expected_err_label(expected : FuzzExpectedErr) -> String {
  match expected {
    FuzzExpectedErr::MissingActivityId => "MissingActivityId"
    FuzzExpectedErr::ActivityNotFound => "ActivityNotFound"
    FuzzExpectedErr::ActivityInstanceMismatch => "ActivityInstanceMismatch"
    FuzzExpectedErr::InteractionNotAvailable => "InteractionNotAvailable"
    FuzzExpectedErr::AdmissionDenied => "AdmissionDenied"
    FuzzExpectedErr::NoMatchingGatewayBranch => "NoMatchingGatewayBranch"
  }
}

///|
fn fuzz_act_err_label(err : @activity.ActivityStateError) -> String {
  match err {
    @activity.ActivityStateError::MissingActivityId(..) => "MissingActivityId"
    @activity.ActivityStateError::ActivityNotFound(..) => "ActivityNotFound"
    @activity.ActivityStateError::ActivityInstanceMismatch(..) =>
      "ActivityInstanceMismatch"
    @activity.ActivityStateError::DefinitionDrift(..) => "DefinitionDrift"
    @activity.ActivityStateError::CorruptedState(..) => "CorruptedState"
    @activity.ActivityStateError::InteractionNotAvailable(..) =>
      "InteractionNotAvailable"
    @activity.ActivityStateError::ConcurrentModification(..) =>
      "ConcurrentModification"
    @activity.ActivityStateError::NoMatchingGatewayBranch(..) =>
      "NoMatchingGatewayBranch"
    @activity.ActivityStateError::AdmissionDenied(..) => "AdmissionDenied"
    @activity.ActivityStateError::UnknownActivity(_) => "UnknownActivity"
  }
}

///|
fn fuzz_opt_str(v : String?) -> String {
  match v {
    Some(s) => "Some(" + s + ")"
    None => "None"
  }
}

///|
fn fuzz_opt_json(v : Json?) -> String {
  match v {
    Some(j) => j.stringify()
    None => "None"
  }
}

///|
fn fuzz_opt_sql(v : @driver.SqlValue?) -> String {
  match v {
    None => "None"
    Some(@driver.SqlValue::Null) => "Null"
    Some(@driver.SqlValue::Int(i)) => "Int(" + i.to_string() + ")"
    Some(@driver.SqlValue::Float(f)) => "Float(" + f.to_string() + ")"
    Some(@driver.SqlValue::Decimal(d)) => "Decimal(" + d.to_string() + ")"
    Some(@driver.SqlValue::Text(s)) => "Text(" + s + ")"
    Some(@driver.SqlValue::Bool(b)) => "Bool(" + b.to_string() + ")"
    Some(@driver.SqlValue::Bytes(b)) => "Bytes(" + b.length().to_string() + ")"
  }
}

///|
/// Runs one deterministic seed (`30..60` mixed legal/illegal steps across 2 parallel instances
/// + 1 decoy activity for cross-activity mismatch probes) against `driver`, reconciling every
/// step against the independent denotational oracle. Returns `Ok(())` on parity or `Err(msg)`
/// containing exact `seed`, `step`, and topology diagnostic.
async fn run_fuzz_act_seed(
  driver : &@driver.DatabaseDriver,
  seed : Int32,
  stats : FuzzActStats,
  bad_truth~ : FuzzActBadTruth = FuzzActBadTruth::Clean,
  forced_gen~ : FuzzActGenResult? = None,
  fixed_ops~ : Int32? = None,
) -> Result[Unit, String] {
  let rng = FuzzActRng::new(seed)
  let gen = match forced_gen {
    Some(g) => g
    None => fuzz_act_generate(rng, seed)
  }
  let ops_count = match fixed_ops {
    Some(n) => n
    None => 30 + rng.next_int(31) // 30..60 steps inclusive
  }

  stats.seeds_run = stats.seeds_run + 1
  if gen.has_any {
    stats.any_seeds = stats.any_seeds + 1
  }
  if gen.has_every {
    stats.every_seeds = stats.every_seeds + 1
  }
  if gen.has_race {
    stats.race_seeds = stats.race_seeds + 1
  }
  if gen.has_nested_group {
    stats.nested_group_seeds = stats.nested_group_seeds + 1
  }
  if gen.has_exclusive {
    stats.exclusive_seeds = stats.exclusive_seeds + 1
  }
  if gen.has_parallel {
    stats.parallel_seeds = stats.parallel_seeds + 1
  }
  if gen.has_role_guard {
    stats.role_seeds = stats.role_seeds + 1
  }

  // Add a decoy activity so we can exercise cross-activity ActivityInstanceMismatch probes
  let decoy_name = "fzDecoy" + seed.to_string()
  let decoy_step_name = "decoyStep" + seed.to_string()
  let decoy_act = @activity.Activity::new(decoy_name, interactions=[
    @core.Interaction::new(
      name=decoy_step_name,
      action=@core.Action::new(
        decoy_step_name,
        kind=@core.ActionKind::Custom(decoy_step_name),
      ),
    ),
  ])

  let manager = @activity.ActivityManager::new([gen.activity, decoy_act]) catch {
    _err =>
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " compile] generated topology failed to compile | graph=" +
        fuzz_act_describe_seq(gen.root_seq),
      )
  }

  let audit_entity = @core.Entity::new("FuzzAuditLog", properties=[
    @core.Property::string("activity_ref"),
    @core.Property::string("step_name"),
    @core.Property::int("seq_no"),
  ])
  let schema = manager.build_schema(entities=[audit_entity]) catch {
    _err =>
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " schema] build_schema failed",
      )
  }
  let clock = @runtime.ManualClock::new(initial_ms=1_000_000L)
  let ctrl = @runtime.Controller::new(schema, driver, clock~)

  // Register named route transfer guards `fz_route_0..fz_route_3`
  for k = 0; k < 4; k = k + 1 {
    let target_route = k.to_int64()
    manager.register_transfer_guard("fz_route_" + k.to_string(), fn(ictx) {
      match ictx.payload.get("route") {
        Some(@driver.SqlValue::Int(v)) => v == target_route
        _ => false
      }
    })
  }

  // Register business-fact audit write action on every interaction of the generated activity
  let audit_seq_ctr : Ref[Int64] = Ref(0L)
  for inter in gen.all_interactions {
    let iname = inter.name
    manager.register_step_action(gen.activity_name, iname, async fn(
      wctx,
      _ictx,
      aid,
    ) {
      let seq_no = audit_seq_ctr.val
      audit_seq_ctr.val = seq_no + 1L
      ignore(
        wctx.create_fact(
          "FuzzAuditLog",
          Map([
            ("activity_ref", @driver.SqlValue::Text(aid)),
            ("step_name", @driver.SqlValue::Text(iname)),
            ("seq_no", @driver.SqlValue::Int(seq_no)),
          ]),
        ),
      )
    })
  }

  manager.bind_controller(ctrl)

  // Register role guards on controller
  for role in ["admin", "reviewer", "operator"] {
    let expected_role = role
    ctrl.register_condition("fz_role_" + expected_role, fn(check_ctx) {
      match check_ctx.interaction_ctx.metadata.get("role") {
        Some(@driver.SqlValue::Text(actual)) => actual == expected_role
        _ => false
      }
    })
  }

  ctrl.setup() catch {
    err =>
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " setup] controller setup failed: " +
        rt_err_text(err),
      )
  }

  // Create one decoy activity instance for cross-activity mismatch probes
  let decoy_res = ctrl.dispatch(
    @activity.scoped_interaction_name(decoy_name, decoy_step_name),
    @runtime.InteractionContext::new(user_id=Some("decoy_u")),
  ) catch {
    err =>
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " decoy] decoy dispatch failed: " +
        rt_err_text(err),
      )
  }
  let decoy_aid = match decoy_res.after_dispatch_context.get("activityId") {
    Some(String(s)) => s
    _ =>
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " decoy] decoy missing activityId",
      )
  }

  let prod_call = manager.get_activity_call(gen.activity_name).unwrap()
  let heads = oracle_head_interactions(gen.root_seq)
  let non_heads : Array[FuzzActInterMeta] = []
  let head_metas : Array[FuzzActInterMeta] = []
  for im in gen.all_interactions {
    if heads.contains(im.name) {
      head_metas.push(im)
    } else {
      non_heads.push(im)
    }
  }

  // Two parallel instances of the generated workflow to verify strict isolation
  let instances : Array[FuzzActShadowInstance] = [
    {
      activity_id: None,
      state: oracle_initial_state(gen.root_seq, bad_truth),
      version: 0L,
      event_count: 0,
      audit_count: 0,
      last_completed_inter: None,
    },
    {
      activity_id: None,
      state: oracle_initial_state(gen.root_seq, bad_truth),
      version: 0L,
      event_count: 0,
      audit_count: 0,
      last_completed_inter: None,
    },
  ]

  let roles_all : Array[String] = ["admin", "reviewer", "operator", "guest"]

  for step = 0; step < ops_count; step = step + 1 {
    stats.total_steps = stats.total_steps + 1
    let probe_roll = rng.next_int(100)

    // Choose dispatch target & mode:
    //  0..4:   unknown activityId probe
    //  5..9:   cross-activity activityId mismatch probe (decoy_aid)
    //  10..14: explicit non-head without activityId probe (if non_heads non-empty)
    //  15..99: normal instance 0 or 1 dispatch (mix of legal available & illegal unavailable/role/route)
    let inst_idx = rng.next_int(instances.length())
    let inst = instances[inst_idx]
    let route_val = if rng.chance(15, 100) { 99 } else { rng.next_int(3) }

    let (target_meta, aid_arg, is_probe_unknown, is_probe_mismatch) : (
      FuzzActInterMeta,
      String?,
      Bool,
      Bool,
    ) = if probe_roll < 5 {
      (
        rng.pick(gen.all_interactions),
        Some("unknown_aid_s" + seed.to_string() + "_" + step.to_string()),
        true,
        false,
      )
    } else if probe_roll < 10 {
      (rng.pick(gen.all_interactions), Some(decoy_aid), false, true)
    } else if probe_roll < 15 && !non_heads.is_empty() {
      (rng.pick(non_heads), None, false, false)
    } else {
      match inst.activity_id {
        None =>
          // Bias 65% toward valid head so instances reliably start, 35% arbitrary (hits MissingActivityId)
          if !head_metas.is_empty() && rng.chance(65, 100) {
            (rng.pick(head_metas), None, false, false)
          } else {
            (rng.pick(gen.all_interactions), None, false, false)
          }
        Some(aid) => {
          let avail = oracle_available(inst.state)
          // Bias 62% toward currently available interaction so workflows advance deeply to completion,
          // 12% explicit replay of an already-completed interaction on this instance,
          // 26% arbitrary interaction (hits pruned/unactivated/completed InteractionNotAvailable)
          let pick_roll = rng.next_int(100)
          if !avail.is_empty() && pick_roll < 62 {
            let chosen_name = rng.pick(avail)
            let chosen_role = gen.role_by_interaction.get(chosen_name)
            ({ name: chosen_name, role: chosen_role, }, Some(aid), false, false)
          } else if pick_roll < 74 && inst.last_completed_inter is Some(prev) {
            let chosen_role = gen.role_by_interaction.get(prev)
            ({ name: prev, role: chosen_role, }, Some(aid), false, false)
          } else {
            (rng.pick(gen.all_interactions), Some(aid), false, false)
          }
        }
      }
    }

    // Role metadata selection: 80% matching required role (if any), 20% wrong/missing role
    let supplied_role : String? = match target_meta.role {
      None => Some(rng.pick(roles_all))
      Some(req_role) =>
        if rng.chance(80, 100) {
          Some(req_role)
        } else {
          // Pick a different role or omit role
          let wrong = if req_role == "admin" { "guest" } else { "admin" }
          if rng.chance(50, 100) {
            Some(wrong)
          } else {
            None
          }
        }
    }

    let meta_map : Map[String, @driver.SqlValue] = Map([])
    match supplied_role {
      Some(r) => meta_map.set("role", @driver.SqlValue::Text(r))
      None => ()
    }
    match aid_arg {
      Some(aid) => meta_map.set("activityId", @driver.SqlValue::Text(aid))
      None => ()
    }
    let ictx = @runtime.InteractionContext::new(
      user_id=Some("fz_u_" + inst_idx.to_string()),
      payload=Map([("route", @driver.SqlValue::Int(route_val.to_int64()))]),
      metadata=meta_map,
    )

    // Oracle prediction (strictly independent of production ActivityCall)
    let role_ok = match (target_meta.role, supplied_role) {
      (None, _) => true
      (Some(req), Some(actual)) => req == actual
      (Some(_), None) => false
    }
    let effective_role_ok = match bad_truth {
      FuzzActBadTruth::IgnoreRoleRejection => true
      _ => role_ok
    }

    let mut expected_err : FuzzExpectedErr? = None
    let mut expected_next_state : OracleSeqState? = None
    let mut is_creating_instance = false

    if is_probe_unknown {
      expected_err = Some(FuzzExpectedErr::ActivityNotFound)
    } else if is_probe_mismatch {
      expected_err = Some(FuzzExpectedErr::ActivityInstanceMismatch)
    } else {
      match aid_arg {
        None =>
          if !heads.contains(target_meta.name) {
            expected_err = Some(FuzzExpectedErr::MissingActivityId)
          } else if !effective_role_ok {
            expected_err = Some(FuzzExpectedErr::AdmissionDenied)
          } else {
            let init_st = oracle_initial_state(gen.root_seq, bad_truth)
            match
              oracle_advance_seq(
                gen.root_seq,
                init_st,
                target_meta.name,
                route_val,
                bad_truth,
              ) {
              Ok((nst, true, _)) => {
                is_creating_instance = true
                expected_next_state = Some(nst)
              }
              Ok((_, false, _)) =>
                expected_err = Some(FuzzExpectedErr::InteractionNotAvailable)
              Err(_) =>
                expected_err = Some(FuzzExpectedErr::NoMatchingGatewayBranch)
            }
          }
        Some(_) =>
          if !oracle_is_available(inst.state, target_meta.name) {
            expected_err = Some(FuzzExpectedErr::InteractionNotAvailable)
          } else if !effective_role_ok {
            expected_err = Some(FuzzExpectedErr::AdmissionDenied)
          } else {
            match
              oracle_advance_seq(
                gen.root_seq,
                inst.state,
                target_meta.name,
                route_val,
                bad_truth,
              ) {
              Ok((nst, true, _)) => expected_next_state = Some(nst)
              Ok((_, false, _)) =>
                expected_err = Some(FuzzExpectedErr::InteractionNotAvailable)
              Err(_) =>
                expected_err = Some(FuzzExpectedErr::NoMatchingGatewayBranch)
            }
          }
      }
    }

    // Execute real dispatch, alternating 50/50 between Controller::dispatch and ActivityManager::dispatch
    let scoped_name = @activity.scoped_interaction_name(
      gen.activity_name,
      target_meta.name,
    )
    let use_manager_entry = rng.chance(50, 100)
    let dispatch_res : Result[@runtime.DispatchResult, @runtime.RuntimeError] = if use_manager_entry {
      let base_meta : Map[String, @driver.SqlValue] = Map([])
      match supplied_role {
        Some(r) => base_meta.set("role", @driver.SqlValue::Text(r))
        None => ()
      }
      let mgr_ctx = @runtime.InteractionContext::new(
        user_id=Some("fz_u_" + inst_idx.to_string()),
        payload=Map([("route", @driver.SqlValue::Int(route_val.to_int64()))]),
        metadata=base_meta,
      )
      Ok(
        manager.dispatch(
          ctrl,
          gen.activity_name,
          target_meta.name,
          mgr_ctx,
          activity_id=aid_arg,
        ),
      ) catch {
        err => Err(err)
      }
    } else {
      Ok(ctrl.dispatch(scoped_name, ictx)) catch {
        err => Err(err)
      }
    }

    match (expected_err, dispatch_res) {
      (Some(exp_err), Ok(res)) =>
        return Err(
          "[activity-fuzz seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] expected error " +
          fuzz_expected_err_label(exp_err) +
          " for " +
          target_meta.name +
          " (route=" +
          route_val.to_string() +
          ") but dispatch SUCCEEDED with stateVersion=" +
          fuzz_opt_json(res.after_dispatch_context.get("stateVersion")) +
          " | graph=" +
          fuzz_act_describe_seq(gen.root_seq),
        )
      (Some(exp_err), Err(rt_err)) => {
        match @activity.classify_runtime_error(rt_err) {
          Some(act_err) =>
            if !fuzz_err_matches(exp_err, act_err) {
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] error family mismatch for " +
                target_meta.name +
                ": expected " +
                fuzz_expected_err_label(exp_err) +
                ", got " +
                fuzz_act_err_label(act_err) +
                " (" +
                act_err_text(act_err) +
                ") | graph=" +
                fuzz_act_describe_seq(gen.root_seq),
              )
            }
          None =>
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              "] unclassified RuntimeError for " +
              target_meta.name +
              ": expected " +
              fuzz_expected_err_label(exp_err) +
              ", got " +
              rt_err_text(rt_err),
            )
        }
        match exp_err {
          FuzzExpectedErr::MissingActivityId =>
            stats.err_missing_aid = stats.err_missing_aid + 1
          FuzzExpectedErr::ActivityNotFound =>
            stats.err_not_found = stats.err_not_found + 1
          FuzzExpectedErr::ActivityInstanceMismatch =>
            stats.err_mismatch = stats.err_mismatch + 1
          FuzzExpectedErr::InteractionNotAvailable =>
            stats.err_unavailable = stats.err_unavailable + 1
          FuzzExpectedErr::AdmissionDenied =>
            stats.err_role_denied = stats.err_role_denied + 1
          FuzzExpectedErr::NoMatchingGatewayBranch =>
            stats.err_no_matching_branch = stats.err_no_matching_branch + 1
        }
      }
      (None, Err(rt_err)) =>
        return Err(
          "[activity-fuzz seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] oracle predicted SUCCESS for " +
          target_meta.name +
          " (route=" +
          route_val.to_string() +
          ", role=" +
          fuzz_opt_str(supplied_role) +
          ") but dispatch FAILED: " +
          rt_err_text(rt_err) +
          " | oracle_state=" +
          oracle_seq_to_json(inst.state).stringify() +
          " | graph=" +
          fuzz_act_describe_seq(gen.root_seq),
        )
      (None, Ok(res)) => {
        stats.legal_steps = stats.legal_steps + 1
        let next_st = expected_next_state.unwrap()
        let ver_bump : Int64 = match bad_truth {
          FuzzActBadTruth::SkipStateVersionBump => 0L
          _ => 1L
        }
        let next_ver = if is_creating_instance {
          ver_bump
        } else {
          inst.version + ver_bump
        }
        let next_completed = next_st is OracleSeqState::Done

        let returned_aid = match res.after_dispatch_context.get("activityId") {
          Some(String(s)) if !s.is_empty() => s
          _ =>
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              "] after_dispatch_context missing activityId",
            )
        }
        if is_creating_instance {
          inst.activity_id = Some(returned_aid)
        } else if inst.activity_id != Some(returned_aid) {
          return Err(
            "[activity-fuzz seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            "] returned activityId mismatch: expected " +
            fuzz_opt_str(inst.activity_id) +
            ", got " +
            returned_aid,
          )
        }

        // Verify after_dispatch_context fields against independent oracle
        let expected_json = oracle_seq_to_json(next_st)
        match res.after_dispatch_context.get("nextState") {
          Some(actual_ns) =>
            if actual_ns != expected_json {
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] after_dispatch nextState mismatch for " +
                target_meta.name +
                "\nexpected: " +
                expected_json.stringify() +
                "\nactual:   " +
                actual_ns.stringify() +
                "\ngraph:    " +
                fuzz_act_describe_seq(gen.root_seq),
              )
            }
          None =>
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              "] after_dispatch_context missing nextState",
            )
        }
        if res.after_dispatch_context.get("stateVersion") !=
          Some(Json::number(next_ver.to_double())) {
          return Err(
            "[activity-fuzz seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            "] after_dispatch stateVersion mismatch: expected " +
            next_ver.to_string() +
            ", got " +
            fuzz_opt_json(res.after_dispatch_context.get("stateVersion")),
          )
        }
        if res.after_dispatch_context.get("completed") !=
          Some(Json::boolean(next_completed)) {
          return Err(
            "[activity-fuzz seed=" +
            seed.to_string() +
            " step=" +
            step.to_string() +
            "] after_dispatch completed mismatch: expected " +
            next_completed.to_string() +
            ", got " +
            fuzz_opt_json(res.after_dispatch_context.get("completed")),
          )
        }

        inst.state = next_st
        inst.version = next_ver
        inst.event_count = inst.event_count + 1
        inst.audit_count = inst.audit_count + 1
        inst.last_completed_inter = Some(target_meta.name)
        if next_completed {
          stats.completed_instances = stats.completed_instances + 1
        }
      }
    }

    // Per-step full persistence & cross-instance isolation reconciliation on BOTH instances
    let mut created_primary_count = 0
    let mut expected_total_audits = 0
    for k = 0; k < instances.length(); k = k + 1 {
      let sh = instances[k]
      expected_total_audits = expected_total_audits + sh.audit_count
      match sh.activity_id {
        None => ()
        Some(aid) => {
          created_primary_count = created_primary_count + 1
          let rec_opt = ctrl.find_one(
            @activity.activity_entity_name,
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
          ) catch {
            err =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] failed to query _Activity_ for inst " +
                k.to_string() +
                ": " +
                rt_err_text(err),
              )
          }
          let rec = match rec_opt {
            Some(r) => r
            None =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] persisted _Activity_ record missing for inst " +
                k.to_string() +
                " aid=" +
                aid,
              )
          }
          let raw_state = match rec.get("state") {
            Some(@driver.SqlValue::Text(s)) => s
            _ =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] _Activity_.state is not Text",
              )
          }
          // Independent @json.parse structural comparison (compatible with PG JSONB whitespace)
          let parsed_db_json = @json.parse(raw_state) catch {
            err =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] invalid JSON in _Activity_.state: " +
                err.to_string(),
              )
          }
          let expected_json = oracle_seq_to_json(sh.state)
          if parsed_db_json != expected_json {
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " inst=" +
              k.to_string() +
              "] persisted _Activity_.state diverges from oracle\nexpected: " +
              expected_json.stringify() +
              "\nactual:   " +
              parsed_db_json.stringify() +
              "\ngraph:    " +
              fuzz_act_describe_seq(gen.root_seq),
            )
          }
          if rec.get("stateVersion") != Some(@driver.SqlValue::Int(sh.version)) {
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " inst=" +
              k.to_string() +
              "] persisted stateVersion mismatch: expected " +
              sh.version.to_string() +
              ", got " +
              fuzz_opt_sql(rec.get("stateVersion")),
            )
          }
          // Verify available interaction set parity
          let parsed_prod_state = @activity.ActivityStateData::from_json(
            parsed_db_json,
          ) catch {
            err =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] ActivityStateData::from_json failed: " +
                act_err_text(err),
              )
          }
          let prod_avail = fuzz_act_sort_strings(
            prod_call.available_interactions(parsed_prod_state),
          )
          let oracle_avail = fuzz_act_sort_strings(oracle_available(sh.state))
          if prod_avail != oracle_avail {
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " inst=" +
              k.to_string() +
              "] available interactions mismatch: expected [" +
              oracle_avail.join(", ") +
              "], actual [" +
              prod_avail.join(", ") +
              "]",
            )
          }
          let prod_completed = parsed_prod_state.is_completed()
          let oracle_completed = sh.state is OracleSeqState::Done
          if prod_completed != oracle_completed {
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " inst=" +
              k.to_string() +
              "] completion flag mismatch: expected " +
              oracle_completed.to_string() +
              ", got " +
              prod_completed.to_string(),
            )
          }
          // Verify _InteractionEvent_ count for this instance
          let evs = @activity.find_activity_events(ctrl, aid) catch {
            err =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] find_activity_events failed: " +
                rt_err_text(err),
              )
          }
          if evs.length() != sh.event_count {
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " inst=" +
              k.to_string() +
              "] _InteractionEvent_ count mismatch: expected " +
              sh.event_count.to_string() +
              ", got " +
              evs.length().to_string(),
            )
          }
          // Verify business entity FuzzAuditLog count for this instance
          let audits = ctrl.find_records(
            "FuzzAuditLog",
            match_exp=@storage.MatchExp::Eq(
              "activity_ref",
              @driver.SqlValue::Text(aid),
            ),
          ) catch {
            err =>
              return Err(
                "[activity-fuzz seed=" +
                seed.to_string() +
                " step=" +
                step.to_string() +
                "] FuzzAuditLog query failed: " +
                rt_err_text(err),
              )
          }
          if audits.length() != sh.audit_count {
            return Err(
              "[activity-fuzz seed=" +
              seed.to_string() +
              " step=" +
              step.to_string() +
              " inst=" +
              k.to_string() +
              "] FuzzAuditLog count mismatch: expected " +
              sh.audit_count.to_string() +
              ", got " +
              audits.length().to_string(),
            )
          }
        }
      }
    }

    // Global table-level invariants: exact _Activity_ count, exact FuzzAuditLog count, 0 unbound events
    let all_acts = ctrl.find_records(@activity.activity_entity_name) catch {
      err =>
        return Err(
          "[activity-fuzz seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] _Activity_ count query failed: " +
          rt_err_text(err),
        )
    }
    if all_acts.length() != created_primary_count + 1 {
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        "] global _Activity_ count mismatch: expected " +
        (created_primary_count + 1).to_string() +
        ", got " +
        all_acts.length().to_string(),
      )
    }
    let all_audits = ctrl.find_records("FuzzAuditLog") catch {
      err =>
        return Err(
          "[activity-fuzz seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] global FuzzAuditLog count query failed: " +
          rt_err_text(err),
        )
    }
    if all_audits.length() != expected_total_audits {
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        "] global FuzzAuditLog count mismatch: expected " +
        expected_total_audits.to_string() +
        ", got " +
        all_audits.length().to_string(),
      )
    }
    let unbound_evs = ctrl.find_records(
      @core.interaction_event_entity_name,
      match_exp=@storage.MatchExp::IsNull("activity"),
    ) catch {
      err =>
        return Err(
          "[activity-fuzz seed=" +
          seed.to_string() +
          " step=" +
          step.to_string() +
          "] unbound event query failed: " +
          rt_err_text(err),
        )
    }
    if !unbound_evs.is_empty() {
      return Err(
        "[activity-fuzz seed=" +
        seed.to_string() +
        " step=" +
        step.to_string() +
        "] found " +
        unbound_evs.length().to_string() +
        " unbound _InteractionEvent_ record(s)",
      )
    }
  }

  Ok(())
}

///|
async fn fuzz_act_reset_pg_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA IF EXISTS public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
/// Builds a focused deterministic topology containing multi-step `Any` group,
/// `ParallelSplit`/`ParallelJoin`, `ExclusiveSplit`/`ExclusiveJoin`, and role guards
/// for 5-class bad-truth oracle sensitivity verification (`[Q05-C3-Z3]`).
fn build_sensitivity_probe_topology() -> FuzzActGenResult {
  let root_seq : FuzzActSeq = {
    name: "sens_root",
    segs: [
      FuzzActSeg::Interaction(name="s_start", role=Some("admin")),
      FuzzActSeg::Exclusive(split_name="s_xs", join_name="s_xj", branches=[
        {
          cond: FuzzActExclCond::RouteEq(0),
          seq: {
            name: "sens_x0",
            segs: [
              FuzzActSeg::Group(name="s_any", kind=@activity.GroupKind::Any, branches=[
                {
                  name: "sens_any_b0",
                  segs: [
                    FuzzActSeg::Interaction(name="s_a1", role=Some("reviewer")),
                    FuzzActSeg::Interaction(name="s_a2", role=None),
                  ],
                },
                {
                  name: "sens_any_b1",
                  segs: [FuzzActSeg::Interaction(name="s_b1", role=None)],
                },
              ]),
            ],
          },
        },
        {
          cond: FuzzActExclCond::DefaultBranch,
          seq: {
            name: "sens_x1",
            segs: [FuzzActSeg::Interaction(name="s_def", role=None)],
          },
        },
      ]),
      FuzzActSeg::Parallel(split_name="s_ps", join_name="s_pj", branches=[
        {
          name: "sens_p0",
          segs: [FuzzActSeg::Interaction(name="s_p1", role=Some("operator"))],
        },
        {
          name: "sens_p1",
          segs: [FuzzActSeg::Interaction(name="s_p2", role=None)],
        },
      ]),
      FuzzActSeg::Interaction(name="s_done", role=Some("admin")),
    ],
  }
  let all_interactions : Array[FuzzActInterMeta] = [
    { name: "s_start", role: Some("admin"), },
    { name: "s_a1", role: Some("reviewer"), },
    { name: "s_a2", role: None, },
    { name: "s_b1", role: None, },
    { name: "s_def", role: None, },
    { name: "s_p1", role: Some("operator"), },
    { name: "s_p2", role: None, },
    { name: "s_done", role: Some("admin"), },
  ]
  let role_by_interaction : Map[String, String] = Map([
    ("s_start", "admin"),
    ("s_a1", "reviewer"),
    ("s_p1", "operator"),
    ("s_done", "admin"),
  ])
  let activity_name = "fzSensitivity"
  let activity = fuzz_act_build_activity(activity_name, root_seq)
  {
    activity,
    activity_name,
    root_seq,
    all_interactions,
    role_by_interaction,
    has_any: true,
    has_every: false,
    has_race: false,
    has_nested_group: false,
    has_exclusive: true,
    has_parallel: true,
    has_role_guard: true,
  }
}

///|
async test "[Q05-C3-Z1] activity_generative_fuzz deterministic SQLite oracle parity (default 40 seeds, env scalable)" {
  let seed_count = fuzz_act_seed_count()
  assert_true(seed_count >= 40)
  let stats = FuzzActStats::new()
  for seed = 1; seed <= seed_count; seed = seed + 1 {
    let db = @driver.SqliteDriver::open_memory()
    let outcome = run_fuzz_act_seed(db, seed, stats)
    @driver.DatabaseDriver::close(db)
    match outcome {
      Ok(_) => ()
      Err(msg) => fail(msg)
    }
  }
  // Confirm generator exercised every required workflow feature and error family across the seed pool
  assert_eq(stats.seeds_run, seed_count)
  assert_true(stats.total_steps >= seed_count * 30)
  assert_true(stats.legal_steps > 0)
  assert_true(stats.any_seeds > 0)
  assert_true(stats.every_seeds > 0)
  assert_true(stats.race_seeds > 0)
  assert_true(stats.nested_group_seeds > 0)
  assert_true(stats.exclusive_seeds > 0)
  assert_true(stats.parallel_seeds > 0)
  assert_true(stats.role_seeds > 0)
  assert_true(stats.err_missing_aid > 0)
  assert_true(stats.err_not_found > 0)
  assert_true(stats.err_mismatch > 0)
  assert_true(stats.err_unavailable > 0)
  assert_true(stats.err_role_denied > 0)
  assert_true(stats.err_no_matching_branch > 0)
  assert_true(stats.completed_instances > 0)
}

///|
async test "[Q05-C3-Z2] activity_generative_fuzz real isolated PostgreSQL oracle parity (zero orphan DBs)" {
  let total_seeds = fuzz_act_seed_count()
  // Reuse one isolated PG database with schema reset between seeds so zero orphan DBs remain
  // and CI runtime stays fast (< 15s total). Scales up under extended --fuzz-seeds runs.
  let pg_seed_count = if total_seeds >= 150 { 30 } else { 15 }
  let stats = FuzzActStats::new()
  @driver.with_isolated_pg_db("act_fuzz_pg", max_connections=4, async fn(pg) {
    for i = 0; i < pg_seed_count; i = i + 1 {
      // Spread across the deterministic seed pool to hit all topology kinds on real PG
      let seed = 1 + i * 3
      if i > 0 {
        fuzz_act_reset_pg_schema(pg)
      }
      let outcome = run_fuzz_act_seed(pg, seed, stats)
      match outcome {
        Ok(_) => ()
        Err(msg) => fail("[PG] " + msg)
      }
    }
  })
  assert_eq(stats.seeds_run, pg_seed_count)
  assert_true(stats.legal_steps > 0)
  assert_true(stats.any_seeds > 0)
  assert_true(stats.every_seeds > 0)
  assert_true(stats.race_seeds > 0)
  assert_true(stats.exclusive_seeds > 0)
  assert_true(stats.parallel_seeds > 0)
  assert_true(stats.role_seeds > 0)
  assert_true(stats.err_missing_aid > 0)
  assert_true(stats.err_not_found > 0)
  assert_true(stats.err_mismatch > 0)
  assert_true(stats.err_unavailable > 0)
  assert_true(stats.err_role_denied > 0)
}

///|
async test "[Q05-C3-Z3] extended-seed env parsing & 5-class bad-truth oracle sensitivity self-check" {
  // 1. Verify AXIOM_ACTIVITY_FUZZ_SEEDS parser behavior (default 40, >=150 extended, invalid fallback)
  assert_eq(fuzz_act_parse_seed_count(None, 40), 40)
  assert_eq(fuzz_act_parse_seed_count(Some(""), 40), 40)
  assert_eq(fuzz_act_parse_seed_count(Some("0"), 40), 40)
  assert_eq(fuzz_act_parse_seed_count(Some("-5"), 40), 40)
  assert_eq(fuzz_act_parse_seed_count(Some("abc"), 40), 40)
  assert_eq(fuzz_act_parse_seed_count(Some("150"), 40), 150)
  assert_eq(fuzz_act_parse_seed_count(Some(" 200 "), 40), 200)
  match @driver.get_env("AXIOM_ACTIVITY_FUZZ_SEEDS") {
    Some(raw) => {
      let expected = fuzz_act_parse_seed_count(Some(raw), 40)
      assert_eq(fuzz_act_seed_count(), expected)
    }
    None => assert_eq(fuzz_act_seed_count(), 40)
  }

  // 2. Verify clean baseline passes on the rich sensitivity topology across 4 seeds
  let probe_gen = build_sensitivity_probe_topology()
  for s = 101; s <= 104; s = s + 1 {
    let db = @driver.SqliteDriver::open_memory()
    let st = FuzzActStats::new()
    let clean_res = run_fuzz_act_seed(
      db,
      s,
      st,
      bad_truth=FuzzActBadTruth::Clean,
      forced_gen=Some(probe_gen),
      fixed_ops=Some(45),
    )
    @driver.DatabaseDriver::close(db)
    match clean_res {
      Ok(_) => ()
      Err(msg) => fail("clean baseline sensitivity probe failed: " + msg)
    }
  }

  // 3. Inject 5 distinct bad-truth mutations into the oracle and prove EVERY ONE is caught immediately
  let bad_truths : Array[(String, FuzzActBadTruth)] = [
    ("SkipAnyPruning", FuzzActBadTruth::SkipAnyPruning),
    ("PrematureParallelJoin", FuzzActBadTruth::PrematureParallelJoin),
    ("WrongExclusiveBranch", FuzzActBadTruth::WrongExclusiveBranch),
    ("SkipStateVersionBump", FuzzActBadTruth::SkipStateVersionBump),
    ("IgnoreRoleRejection", FuzzActBadTruth::IgnoreRoleRejection),
  ]
  for entry in bad_truths {
    let (label, mutation) = entry
    let mut detected = false
    for s = 101; s <= 112; s = s + 1 {
      let db = @driver.SqliteDriver::open_memory()
      let st = FuzzActStats::new()
      let res = run_fuzz_act_seed(
        db,
        s,
        st,
        bad_truth=mutation,
        forced_gen=Some(probe_gen),
        fixed_ops=Some(45),
      )
      @driver.DatabaseDriver::close(db)
      match res {
        Err(_) => {
          detected = true
          break
        }
        Ok(_) => ()
      }
    }
    if !detected {
      fail(
        "oracle sensitivity FAILED: bad-truth mutation '" +
        label +
        "' was NOT caught by the fuzzer!",
      )
    }
  }
}
