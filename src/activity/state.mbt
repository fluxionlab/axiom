///|
/// Pure acyclic persisted state for a single workflow sequence (`root` or a branch inside a
/// `Group` or `Parallel` block). Contains no parent pointers.
#derive(Eq, Debug)
pub(all) struct SeqStateData {
  current : NodeStateData?
}

///|
/// Active node state inside a `SeqStateData`.
#derive(Eq, Debug)
pub(all) enum NodeStateData {
  Interaction(node_name~ : String)
  Group(node_name~ : String, children~ : Array[SeqStateData])
  Parallel(
    split_name~ : String,
    join_name~ : String,
    branches~ : Array[SeqStateData],
  )
}

///|
/// Top-level serializable runtime state persisted in `_Activity_.state`.
#derive(Eq, Debug)
pub(all) struct ActivityStateData {
  root : SeqStateData
}

///|
/// Returns `true` when the workflow has reached its terminal state (`root.current == None`).
pub fn ActivityStateData::is_completed(self : ActivityStateData) -> Bool {
  self.root.current is None
}

///|
fn seq_state_to_json(seq : SeqStateData) -> Json {
  let obj : Map[String, Json] = Map([])
  match seq.current {
    None => obj.set("current", Json::null())
    Some(node) => obj.set("current", node_state_to_json(node))
  }
  Json::object(obj)
}

///|
fn node_state_to_json(node : NodeStateData) -> Json {
  let obj : Map[String, Json] = Map([])
  match node {
    NodeStateData::Interaction(node_name~) => {
      obj.set("kind", Json::string("interaction"))
      obj.set("node", Json::string(node_name))
    }
    NodeStateData::Group(node_name~, children~) => {
      obj.set("children", Json::array(children.map(seq_state_to_json)))
      obj.set("kind", Json::string("group"))
      obj.set("node", Json::string(node_name))
    }
    NodeStateData::Parallel(split_name~, join_name~, branches~) => {
      obj.set("branches", Json::array(branches.map(seq_state_to_json)))
      obj.set("join", Json::string(join_name))
      obj.set("kind", Json::string("parallel"))
      obj.set("split", Json::string(split_name))
    }
  }
  Json::object(obj)
}

///|
/// Converts `ActivityStateData` into a structured `@json.Json` value.
pub fn ActivityStateData::to_json(self : ActivityStateData) -> Json {
  seq_state_to_json(self.root)
}

///|
fn write_canonical_seq_json(seq : SeqStateData, buf : StringBuilder) -> Unit {
  buf.write_string("{\"current\":")
  match seq.current {
    None => buf.write_string("null")
    Some(node) => write_canonical_node_json(node, buf)
  }
  buf.write_string("}")
}

///|
fn write_canonical_node_json(node : NodeStateData, buf : StringBuilder) -> Unit {
  match node {
    NodeStateData::Interaction(node_name~) => {
      buf.write_string("{\"kind\":\"interaction\",\"node\":")
      buf.write_string(Json::string(node_name).stringify())
      buf.write_string("}")
    }
    NodeStateData::Group(node_name~, children~) => {
      buf.write_string("{\"children\":[")
      for i = 0; i < children.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(",")
        }
        write_canonical_seq_json(children[i], buf)
      }
      buf.write_string("],\"kind\":\"group\",\"node\":")
      buf.write_string(Json::string(node_name).stringify())
      buf.write_string("}")
    }
    NodeStateData::Parallel(split_name~, join_name~, branches~) => {
      buf.write_string("{\"branches\":[")
      for i = 0; i < branches.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(",")
        }
        write_canonical_seq_json(branches[i], buf)
      }
      buf.write_string("],\"join\":")
      buf.write_string(Json::string(join_name).stringify())
      buf.write_string(",\"kind\":\"parallel\",\"split\":")
      buf.write_string(Json::string(split_name).stringify())
      buf.write_string("}")
    }
  }
}

///|
/// Serializes `ActivityStateData` into a deterministic canonical JSON string
/// (sorted keys, compact formatting, identical across native and JS targets).
pub fn ActivityStateData::to_canonical_json_string(
  self : ActivityStateData,
) -> String {
  let buf = StringBuilder()
  write_canonical_seq_json(self.root, buf)
  buf.to_string()
}

///|
fn parse_seq_state_json(
  json : Json,
  activity : String,
  activity_id : String,
) -> SeqStateData raise ActivityStateError {
  let obj = match json {
    Object(m) => m
    _ =>
      raise ActivityStateError::CorruptedState(
        activity~,
        activity_id~,
        detail="sequence state must be a JSON object",
      )
  }
  match obj.get("current") {
    None =>
      raise ActivityStateError::CorruptedState(
        activity~,
        activity_id~,
        detail="sequence state missing required 'current' field",
      )
    Some(Null) => { current: None, }
    Some(cur_json) =>
      { current: Some(parse_node_state_json(cur_json, activity, activity_id)), }
  }
}

///|
fn parse_node_state_json(
  json : Json,
  activity : String,
  activity_id : String,
) -> NodeStateData raise ActivityStateError {
  let obj = match json {
    Object(m) => m
    _ =>
      raise ActivityStateError::CorruptedState(
        activity~,
        activity_id~,
        detail="node state must be a JSON object",
      )
  }
  let kind = match obj.get("kind") {
    Some(String(k)) => k
    _ =>
      raise ActivityStateError::CorruptedState(
        activity~,
        activity_id~,
        detail="node state missing string 'kind' field",
      )
  }
  match kind {
    "interaction" =>
      match obj.get("node") {
        Some(String(node_name)) => NodeStateData::Interaction(node_name~)
        _ =>
          raise ActivityStateError::CorruptedState(
            activity~,
            activity_id~,
            detail="interaction node state missing string 'node' field",
          )
      }
    "group" => {
      let node_name = match obj.get("node") {
        Some(String(n)) => n
        _ =>
          raise ActivityStateError::CorruptedState(
            activity~,
            activity_id~,
            detail="group node state missing string 'node' field",
          )
      }
      let children_json = match obj.get("children") {
        Some(Array(arr)) => arr
        _ =>
          raise ActivityStateError::CorruptedState(
            activity~,
            activity_id~,
            detail="group node state missing array 'children' field",
          )
      }
      let children : Array[SeqStateData] = []
      for item in children_json {
        children.push(parse_seq_state_json(item, activity, activity_id))
      }
      NodeStateData::Group(node_name~, children~)
    }
    "parallel" => {
      let split_name = match obj.get("split") {
        Some(String(s)) => s
        _ =>
          raise ActivityStateError::CorruptedState(
            activity~,
            activity_id~,
            detail="parallel node state missing string 'split' field",
          )
      }
      let join_name = match obj.get("join") {
        Some(String(j)) => j
        _ =>
          raise ActivityStateError::CorruptedState(
            activity~,
            activity_id~,
            detail="parallel node state missing string 'join' field",
          )
      }
      let branches_json = match obj.get("branches") {
        Some(Array(arr)) => arr
        _ =>
          raise ActivityStateError::CorruptedState(
            activity~,
            activity_id~,
            detail="parallel node state missing array 'branches' field",
          )
      }
      let branches : Array[SeqStateData] = []
      for item in branches_json {
        branches.push(parse_seq_state_json(item, activity, activity_id))
      }
      NodeStateData::Parallel(split_name~, join_name~, branches~)
    }
    other =>
      raise ActivityStateError::CorruptedState(
        activity~,
        activity_id~,
        detail="unknown node state kind: " + other,
      )
  }
}

///|
/// Decodes `ActivityStateData` structurally from a `@json.Json` value.
pub fn ActivityStateData::from_json(
  json : Json,
  activity~ : String = "",
  activity_id~ : String = "",
) -> ActivityStateData raise ActivityStateError {
  { root: parse_seq_state_json(json, activity, activity_id), }
}

///|
/// Parses a persisted JSON string (compatible with both SQLite `TEXT` and
/// PostgreSQL `JSONB` formatting) into `ActivityStateData`.
pub fn ActivityStateData::parse_json_string(
  raw : String,
  activity~ : String = "",
  activity_id~ : String = "",
) -> ActivityStateData raise ActivityStateError {
  let parsed = @json.parse(raw) catch {
    err =>
      raise ActivityStateError::CorruptedState(
        activity~,
        activity_id~,
        detail="invalid persisted state JSON: " + err.to_string(),
      )
  }
  ActivityStateData::from_json(parsed, activity~, activity_id~)
}

///|
fn collect_parallel_branch_nodes(
  call : ActivityCall,
  branch_start : NodeId,
  join_id : NodeId,
) -> Map[Int32, Bool] {
  let visited : Map[Int32, Bool] = Map([])
  let queue : Array[NodeId] = [branch_start]
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    if cur == join_id || visited.contains(cur.index) {
      continue
    }
    visited.set(cur.index, true)
    let node = call.node(cur)
    for tid in node.outgoing {
      let next = call.transfer(tid).target
      if next != join_id && !visited.contains(next.index) {
        queue.push(next)
      }
    }
  }
  visited
}

///|
fn node_state_primary_name(node_state : NodeStateData) -> String {
  match node_state {
    NodeStateData::Interaction(node_name~) => node_name
    NodeStateData::Group(node_name~, ..) => node_name
    NodeStateData::Parallel(split_name~, ..) => split_name
  }
}

///|
fn validate_seq_state(
  call : ActivityCall,
  seq : SeqStateData,
  expected_seq_id : SeqId,
  activity_id : String,
) -> Unit raise ActivityStateError {
  match seq.current {
    None => ()
    Some(node_state) =>
      validate_node_state(call, node_state, expected_seq_id, activity_id)
  }
}

///|
fn validate_node_state(
  call : ActivityCall,
  node_state : NodeStateData,
  expected_seq_id : SeqId,
  activity_id : String,
) -> Unit raise ActivityStateError {
  let act_name = call.activity.name
  match node_state {
    NodeStateData::Interaction(node_name~) =>
      match call.find_node_by_name(node_name) {
        Some(node) => {
          match node.kind {
            GraphNodeKind::Interaction(_) => ()
            _ =>
              raise ActivityStateError::DefinitionDrift(
                activity=act_name,
                activity_id~,
                detail="node '" +
                  node_name +
                  "' is no longer an Interaction in the current activity definition",
              )
          }
          if node.parent_seq != expected_seq_id {
            raise ActivityStateError::DefinitionDrift(
              activity=act_name,
              activity_id~,
              detail="interaction '" +
                node_name +
                "' does not belong to the expected workflow sequence",
            )
          }
        }
        None =>
          raise ActivityStateError::DefinitionDrift(
            activity=act_name,
            activity_id~,
            detail="node '" +
              node_name +
              "' does not exist in the current activity definition",
          )
      }
    NodeStateData::Group(node_name~, children~) =>
      match call.find_node_by_name(node_name) {
        Some(node) => {
          if node.parent_seq != expected_seq_id {
            raise ActivityStateError::DefinitionDrift(
              activity=act_name,
              activity_id~,
              detail="group '" +
                node_name +
                "' does not belong to the expected workflow sequence",
            )
          }
          match node.kind {
            GraphNodeKind::Group(kind~, child_seqs~) => {
              let declared = child_seqs.length()
              let persisted = children.length()
              let drifted = match kind {
                GroupKind::Any => persisted < 1 || persisted > declared
                GroupKind::Every | GroupKind::Race => persisted != declared
              }
              if drifted {
                raise ActivityStateError::DefinitionDrift(
                  activity=act_name,
                  activity_id~,
                  detail="group '" +
                    node_name +
                    "' persisted " +
                    persisted.to_string() +
                    " branch(es) vs declared " +
                    declared.to_string(),
                )
              }
              if all_seqs_completed(children) {
                raise ActivityStateError::CorruptedState(
                  activity=act_name,
                  activity_id~,
                  detail="active group '" +
                    node_name +
                    "' has all child branches already completed",
                )
              }
              match kind {
                GroupKind::Every =>
                  for i = 0; i < children.length(); i = i + 1 {
                    validate_seq_state(
                      call,
                      children[i],
                      child_seqs[i],
                      activity_id,
                    )
                  }
                GroupKind::Race =>
                  for i = 0; i < children.length(); i = i + 1 {
                    if children[i].current is None {
                      raise ActivityStateError::CorruptedState(
                        activity=act_name,
                        activity_id~,
                        detail="active Race group '" +
                          node_name +
                          "' contains an already completed branch",
                      )
                    }
                    validate_seq_state(
                      call,
                      children[i],
                      child_seqs[i],
                      activity_id,
                    )
                  }
                GroupKind::Any => {
                  let seen_child_seqs : Map[Int32, Bool] = Map([])
                  for child in children {
                    match child.current {
                      None =>
                        raise ActivityStateError::CorruptedState(
                          activity=act_name,
                          activity_id~,
                          detail="active Any group '" +
                            node_name +
                            "' contains an already completed branch",
                        )
                      Some(child_ns) => {
                        let primary = node_state_primary_name(child_ns)
                        let cnode = match call.find_node_by_name(primary) {
                          Some(n) => n
                          None =>
                            raise ActivityStateError::DefinitionDrift(
                              activity=act_name,
                              activity_id~,
                              detail="node '" +
                                primary +
                                "' inside Any group '" +
                                node_name +
                                "' does not exist in the current activity definition",
                            )
                        }
                        if !child_seqs.contains(cnode.parent_seq) {
                          raise ActivityStateError::DefinitionDrift(
                            activity=act_name,
                            activity_id~,
                            detail="node '" +
                              primary +
                              "' does not belong to any branch of Any group '" +
                              node_name +
                              "'",
                          )
                        }
                        if seen_child_seqs.contains(cnode.parent_seq.index) {
                          raise ActivityStateError::CorruptedState(
                            activity=act_name,
                            activity_id~,
                            detail="Any group '" +
                              node_name +
                              "' contains duplicate branch state",
                          )
                        }
                        seen_child_seqs.set(cnode.parent_seq.index, true)
                        validate_node_state(
                          call,
                          child_ns,
                          cnode.parent_seq,
                          activity_id,
                        )
                      }
                    }
                  }
                }
              }
            }
            _ =>
              raise ActivityStateError::DefinitionDrift(
                activity=act_name,
                activity_id~,
                detail="node '" +
                  node_name +
                  "' is no longer an ActivityGroup in the current activity definition",
              )
          }
        }
        None =>
          raise ActivityStateError::DefinitionDrift(
            activity=act_name,
            activity_id~,
            detail="group '" +
              node_name +
              "' does not exist in the current activity definition",
          )
      }
    NodeStateData::Parallel(split_name~, join_name~, branches~) => {
      let split_node = match call.find_node_by_name(split_name) {
        Some(n) => n
        None =>
          raise ActivityStateError::DefinitionDrift(
            activity=act_name,
            activity_id~,
            detail="parallel split '" +
              split_name +
              "' does not exist in the current activity definition",
          )
      }
      if split_node.parent_seq != expected_seq_id {
        raise ActivityStateError::DefinitionDrift(
          activity=act_name,
          activity_id~,
          detail="parallel split '" +
            split_name +
            "' does not belong to the expected workflow sequence",
        )
      }
      match split_node.kind {
        GraphNodeKind::Gateway(GatewayKind::ParallelSplit) => ()
        _ =>
          raise ActivityStateError::DefinitionDrift(
            activity=act_name,
            activity_id~,
            detail="node '" +
              split_name +
              "' is no longer a ParallelSplit gateway",
          )
      }
      let paired_join_id = match split_node.paired_gateway {
        Some(jid) => jid
        None =>
          raise ActivityStateError::DefinitionDrift(
            activity=act_name,
            activity_id~,
            detail="parallel split '" +
              split_name +
              "' has no paired ParallelJoin",
          )
      }
      let join_node = call.node(paired_join_id)
      if join_node.name != join_name {
        raise ActivityStateError::DefinitionDrift(
          activity=act_name,
          activity_id~,
          detail="parallel split '" +
            split_name +
            "' paired join drifted from '" +
            join_name +
            "' to '" +
            join_node.name +
            "'",
        )
      }
      if branches.length() != split_node.outgoing.length() {
        raise ActivityStateError::DefinitionDrift(
          activity=act_name,
          activity_id~,
          detail="parallel split '" +
            split_name +
            "' persisted " +
            branches.length().to_string() +
            " branch(es) vs declared " +
            split_node.outgoing.length().to_string(),
        )
      }
      if all_seqs_completed(branches) {
        raise ActivityStateError::CorruptedState(
          activity=act_name,
          activity_id~,
          detail="active parallel block '" +
            split_name +
            "' has all branches already completed",
        )
      }
      for i = 0; i < branches.length(); i = i + 1 {
        let branch = branches[i]
        match branch.current {
          None => ()
          Some(branch_ns) => {
            let primary = node_state_primary_name(branch_ns)
            let bnode = match call.find_node_by_name(primary) {
              Some(n) => n
              None =>
                raise ActivityStateError::DefinitionDrift(
                  activity=act_name,
                  activity_id~,
                  detail="node '" +
                    primary +
                    "' in parallel split '" +
                    split_name +
                    "' does not exist in the current activity definition",
                )
            }
            let branch_start = call.transfer(split_node.outgoing[i]).target
            let allowed_nodes = collect_parallel_branch_nodes(
              call, branch_start, paired_join_id,
            )
            if !allowed_nodes.contains(bnode.id.index) {
              raise ActivityStateError::DefinitionDrift(
                activity=act_name,
                activity_id~,
                detail="node '" +
                  primary +
                  "' does not belong to branch " +
                  i.to_string() +
                  " of parallel split '" +
                  split_name +
                  "'",
              )
            }
            validate_node_state(
              call,
              branch_ns,
              split_node.parent_seq,
              activity_id,
            )
          }
        }
      }
    }
  }
}

///|
/// Validates a persisted `ActivityStateData` against this compiled `ActivityCall`,
/// failing fast with `ActivityStateError::DefinitionDrift` or `CorruptedState` if
/// nodes, branch counts, or branch memberships drifted.
pub fn ActivityCall::validate_state(
  self : ActivityCall,
  state : ActivityStateData,
  activity_id~ : String = "",
) -> Unit raise ActivityStateError {
  validate_seq_state(self, state.root, self.root_seq, activity_id)
}

///|
fn collect_available_in_seq(seq : SeqStateData, out : Array[String]) -> Unit {
  match seq.current {
    None => ()
    Some(NodeStateData::Interaction(node_name~)) => out.push(node_name)
    Some(NodeStateData::Group(children~, ..)) =>
      for c in children {
        collect_available_in_seq(c, out)
      }
    Some(NodeStateData::Parallel(branches~, ..)) =>
      for b in branches {
        collect_available_in_seq(b, out)
      }
  }
}

///|
/// Returns all currently available interaction names in deterministic traversal order.
pub fn ActivityCall::available_interactions(
  self : ActivityCall,
  state : ActivityStateData,
) -> Array[String] {
  ignore(self)
  let out : Array[String] = []
  collect_available_in_seq(state.root, out)
  out
}

///|
/// Returns `true` if `interaction_name` is currently available in `state`.
pub fn ActivityCall::is_interaction_available(
  self : ActivityCall,
  state : ActivityStateData,
  interaction_name : String,
) -> Bool {
  self.available_interactions(state).contains(interaction_name)
}

///|
fn sql_value_equals_json_act(val : @driver.SqlValue?, expected : Json) -> Bool {
  match (val, expected) {
    (None, Null) => true
    (Some(@driver.SqlValue::Null), Null) => true
    (Some(@driver.SqlValue::Bool(b)), True) => b
    (Some(@driver.SqlValue::Bool(b)), False) => !b
    (Some(@driver.SqlValue::Int(i)), Number(n, ..)) => i.to_double() == n
    (Some(@driver.SqlValue::Float(f)), Number(n, ..)) => f == n
    (Some(@driver.SqlValue::Text(s)), String(e)) => s == e
    _ => false
  }
}

///|
fn sql_value_as_number_act(val : @driver.SqlValue?) -> Double? {
  match val {
    Some(@driver.SqlValue::Int(i)) => Some(i.to_double())
    Some(@driver.SqlValue::Float(f)) => Some(f)
    _ => None
  }
}

///|
fn eval_transfer_bool_exp(
  exp : @core.BoolExp,
  ctx : @runtime.InteractionContext,
) -> Bool {
  match exp {
    @core.BoolExp::True => true
    @core.BoolExp::False => false
    @core.BoolExp::Not(inner) => !eval_transfer_bool_exp(inner, ctx)
    @core.BoolExp::And(l, r) =>
      eval_transfer_bool_exp(l, ctx) && eval_transfer_bool_exp(r, ctx)
    @core.BoolExp::Or(l, r) =>
      eval_transfer_bool_exp(l, ctx) || eval_transfer_bool_exp(r, ctx)
    @core.BoolExp::HierarchyMatch(..) => false
    @core.BoolExp::Atom(atom) => {
      let actual = if atom.key == "user_id" {
        match ctx.user_id {
          Some(u) => Some(@driver.SqlValue::Text(u))
          None => Some(@driver.SqlValue::Null)
        }
      } else if atom.key.has_prefix("payload.") {
        ctx.payload.get(atom.key[8:].to_owned())
      } else if atom.key.has_prefix("metadata.") {
        ctx.metadata.get(atom.key[9:].to_owned())
      } else {
        ctx.payload.get(atom.key)
      }
      match atom.op {
        @core.MatchOp::Eq(expected) =>
          sql_value_equals_json_act(actual, expected)
        @core.MatchOp::Ne(expected) =>
          !sql_value_equals_json_act(actual, expected)
        @core.MatchOp::Gt(Number(n, ..)) =>
          match sql_value_as_number_act(actual) {
            Some(v) => v > n
            None => false
          }
        @core.MatchOp::Gt(String(target)) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s > target
            _ => false
          }
        @core.MatchOp::Gte(Number(n, ..)) =>
          match sql_value_as_number_act(actual) {
            Some(v) => v >= n
            None => false
          }
        @core.MatchOp::Gte(String(target)) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s >= target
            _ => false
          }
        @core.MatchOp::Lt(Number(n, ..)) =>
          match sql_value_as_number_act(actual) {
            Some(v) => v < n
            None => false
          }
        @core.MatchOp::Lt(String(target)) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s < target
            _ => false
          }
        @core.MatchOp::Lte(Number(n, ..)) =>
          match sql_value_as_number_act(actual) {
            Some(v) => v <= n
            None => false
          }
        @core.MatchOp::Lte(String(target)) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s <= target
            _ => false
          }
        @core.MatchOp::In(items) => {
          for item in items {
            if sql_value_equals_json_act(actual, item) {
              return true
            }
          }
          false
        }
        @core.MatchOp::NotIn(items) => {
          for item in items {
            if sql_value_equals_json_act(actual, item) {
              return false
            }
          }
          true
        }
        @core.MatchOp::Contains(sub) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.contains(sub)
            _ => false
          }
        @core.MatchOp::StartsWith(pre) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.has_prefix(pre)
            _ => false
          }
        @core.MatchOp::EndsWith(suf) =>
          match actual {
            Some(@driver.SqlValue::Text(s)) => s.has_suffix(suf)
            _ => false
          }
        @core.MatchOp::IsNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => true
            _ => false
          }
        @core.MatchOp::IsNotNull =>
          match actual {
            None | Some(@driver.SqlValue::Null) => false
            _ => true
          }
        _ => false
      }
    }
  }
}

///|
fn enter_node_initial(
  call : ActivityCall,
  node_id : NodeId,
  stop_at_join : NodeId?,
) -> NodeStateData? {
  match stop_at_join {
    Some(jid) if jid == node_id => return None
    _ => ()
  }
  let node = call.node(node_id)
  match node.kind {
    GraphNodeKind::Interaction(_) =>
      Some(NodeStateData::Interaction(node_name=node.name))
    GraphNodeKind::Group(child_seqs~, ..) => {
      let children : Array[SeqStateData] = []
      for cseq_id in child_seqs {
        let cseq = call.seq(cseq_id)
        children.push({ current: enter_node_initial(call, cseq.head, None), })
      }
      Some(NodeStateData::Group(node_name=node.name, children~))
    }
    GraphNodeKind::Gateway(GatewayKind::ParallelSplit) => {
      let join_id = node.paired_gateway.unwrap()
      let join_node = call.node(join_id)
      let branches : Array[SeqStateData] = []
      for tid in node.outgoing {
        let target = call.transfer(tid).target
        branches.push({
          current: enter_node_initial(call, target, Some(join_id)),
        })
      }
      Some(
        NodeStateData::Parallel(
          split_name=node.name,
          join_name=join_node.name,
          branches~,
        ),
      )
    }
    GraphNodeKind::Gateway(GatewayKind::ExclusiveJoin) =>
      if node.outgoing.is_empty() {
        None
      } else {
        let target = call.transfer(node.outgoing[0]).target
        enter_node_initial(call, target, stop_at_join)
      }
    GraphNodeKind::Gateway(GatewayKind::ParallelJoin) =>
      if node.outgoing.is_empty() {
        None
      } else {
        let target = call.transfer(node.outgoing[0]).target
        enter_node_initial(call, target, stop_at_join)
      }
    GraphNodeKind::Gateway(_) => None
  }
}

///|
/// Computes the initial persisted `ActivityStateData` for a newly created workflow instance.
pub fn ActivityCall::initial_state(self : ActivityCall) -> ActivityStateData {
  let root = self.seq(self.root_seq)
  { root: { current: enter_node_initial(self, root.head, None), }, }
}

///|
fn enter_node_with_ctx(
  call : ActivityCall,
  node_id : NodeId,
  stop_at_join : NodeId?,
  ctx : @runtime.InteractionContext,
  named_guards : Map[String, (@runtime.InteractionContext) -> Bool],
  activity_id : String,
) -> NodeStateData? raise ActivityStateError {
  match stop_at_join {
    Some(jid) if jid == node_id => return None
    _ => ()
  }
  let node = call.node(node_id)
  match node.kind {
    GraphNodeKind::Interaction(_) =>
      Some(NodeStateData::Interaction(node_name=node.name))
    GraphNodeKind::Group(child_seqs~, ..) => {
      let children : Array[SeqStateData] = []
      for cseq_id in child_seqs {
        let cseq = call.seq(cseq_id)
        let child_cur = enter_node_with_ctx(
          call,
          cseq.head,
          None,
          ctx,
          named_guards,
          activity_id,
        )
        children.push({ current: child_cur, })
      }
      Some(NodeStateData::Group(node_name=node.name, children~))
    }
    GraphNodeKind::Gateway(GatewayKind::ExclusiveSplit) => {
      let mut chosen_target : NodeId? = None
      let mut default_target : NodeId? = None
      for tid in node.outgoing {
        let tr = call.transfer(tid)
        match tr.condition {
          TransferCondition::DefaultBranch => default_target = Some(tr.target)
          TransferCondition::Predicate(pred) =>
            if eval_transfer_bool_exp(pred, ctx) {
              chosen_target = Some(tr.target)
              break
            }
          TransferCondition::NamedGuard(gname) =>
            match named_guards.get(gname) {
              Some(guard_fn) =>
                if guard_fn(ctx) {
                  chosen_target = Some(tr.target)
                  break
                }
              None => ()
            }
          TransferCondition::Unconditional => ()
        }
      }
      let next_target = match chosen_target {
        Some(t) => t
        None =>
          match default_target {
            Some(dt) => dt
            None =>
              raise ActivityStateError::NoMatchingGatewayBranch(
                activity=call.activity.name,
                activity_id~,
                gateway=node.name,
              )
          }
      }
      enter_node_with_ctx(
        call, next_target, stop_at_join, ctx, named_guards, activity_id,
      )
    }
    GraphNodeKind::Gateway(GatewayKind::ExclusiveJoin) =>
      if node.outgoing.is_empty() {
        None
      } else {
        let target = call.transfer(node.outgoing[0]).target
        enter_node_with_ctx(
          call, target, stop_at_join, ctx, named_guards, activity_id,
        )
      }
    GraphNodeKind::Gateway(GatewayKind::ParallelSplit) => {
      let join_id = node.paired_gateway.unwrap()
      let join_node = call.node(join_id)
      let branches : Array[SeqStateData] = []
      for tid in node.outgoing {
        let target = call.transfer(tid).target
        let b_cur = enter_node_with_ctx(
          call,
          target,
          Some(join_id),
          ctx,
          named_guards,
          activity_id,
        )
        branches.push({ current: b_cur, })
      }
      // If all branches immediately reached join (unlikely with non-empty branches), pass through join
      let all_done = branches.iter().all(fn(b) { b.current is None })
      if all_done {
        advance_after_node(
          call, join_id, stop_at_join, ctx, named_guards, activity_id,
        )
      } else {
        Some(
          NodeStateData::Parallel(
            split_name=node.name,
            join_name=join_node.name,
            branches~,
          ),
        )
      }
    }
    GraphNodeKind::Gateway(GatewayKind::ParallelJoin) =>
      // Reaching a ParallelJoin when stop_at_join != Some(node_id) passes through
      if node.outgoing.is_empty() {
        None
      } else {
        let target = call.transfer(node.outgoing[0]).target
        enter_node_with_ctx(
          call, target, stop_at_join, ctx, named_guards, activity_id,
        )
      }
    GraphNodeKind::Gateway(GatewayKind::Unconfigured) => None
  }
}

///|
fn advance_after_node(
  call : ActivityCall,
  completed_node_id : NodeId,
  stop_at_join : NodeId?,
  ctx : @runtime.InteractionContext,
  named_guards : Map[String, (@runtime.InteractionContext) -> Bool],
  activity_id : String,
) -> NodeStateData? raise ActivityStateError {
  let node = call.node(completed_node_id)
  if node.outgoing.is_empty() {
    None
  } else {
    let target = call.transfer(node.outgoing[0]).target
    enter_node_with_ctx(
      call, target, stop_at_join, ctx, named_guards, activity_id,
    )
  }
}

///|
fn all_seqs_completed(seqs : Array[SeqStateData]) -> Bool {
  for s in seqs {
    if s.current is Some(_) {
      return false
    }
  }
  true
}

///|
fn advance_seq_state(
  call : ActivityCall,
  seq_state : SeqStateData,
  interaction_name : String,
  stop_at_join : NodeId?,
  ctx : @runtime.InteractionContext,
  named_guards : Map[String, (@runtime.InteractionContext) -> Bool],
  activity_id : String,
) -> (SeqStateData, Bool, (Bool, Bool)?) raise ActivityStateError {
  match seq_state.current {
    None => (seq_state, false, None)
    Some(NodeStateData::Interaction(node_name~)) => {
      if node_name != interaction_name {
        return (seq_state, false, None)
      }
      let node = call.find_node_by_name(node_name).unwrap()
      let next_cur = advance_after_node(
        call,
        node.id,
        stop_at_join,
        ctx,
        named_guards,
        activity_id,
      )
      (
        { current: next_cur, },
        true,
        Some((call.is_start_node(node.id), call.is_end_node(node.id))),
      )
    }
    Some(NodeStateData::Group(node_name~, children~)) => {
      let group_node = call.find_node_by_name(node_name).unwrap()
      let group_kind = match group_node.kind {
        GraphNodeKind::Group(kind~, ..) => kind
        _ =>
          raise ActivityStateError::DefinitionDrift(
            activity=call.activity.name,
            activity_id~,
            detail="expected Group node '" + node_name + "'",
          )
      }
      let mut matched_idx = -1
      let mut updated_child : SeqStateData = { current: None, }
      let mut child_step_flags : (Bool, Bool)? = None
      for i = 0; i < children.length(); i = i + 1 {
        let (next_child, matched, step_flags) = advance_seq_state(
          call,
          children[i],
          interaction_name,
          None,
          ctx,
          named_guards,
          activity_id,
        )
        if matched {
          matched_idx = i
          updated_child = next_child
          child_step_flags = step_flags
          break
        }
      }
      if matched_idx < 0 {
        return (seq_state, false, None)
      }
      let next_children = children.copy()
      next_children[matched_idx] = updated_child
      match child_step_flags {
        None =>
          // Only internal progress inside a nested group/parallel; outer group does not trigger onChange yet
          (
            {
              current: Some(
                NodeStateData::Group(node_name~, children=next_children),
              ),
            },
            true,
            None,
          )
        Some((child_was_start, child_was_end)) =>
          match group_kind {
            GroupKind::Any =>
              if child_was_start {
                match updated_child.current {
                  None => {
                    // Single-step branch completed: entire Any group completes immediately
                    let after_group = advance_after_node(
                      call,
                      group_node.id,
                      stop_at_join,
                      ctx,
                      named_guards,
                      activity_id,
                    )
                    (
                      { current: after_group, },
                      true,
                      Some(
                        (
                          call.is_start_node(group_node.id),
                          call.is_end_node(group_node.id),
                        ),
                      ),
                    )
                  }
                  Some(_) =>
                    // Multi-step branch took first step: prune all sibling branches immediately
                    (
                      {
                        current: Some(
                          NodeStateData::Group(node_name~, children=[
                            updated_child,
                          ]),
                        ),
                      },
                      true,
                      None,
                    )
                }
              } else if all_seqs_completed(next_children) {
                let after_group = advance_after_node(
                  call,
                  group_node.id,
                  stop_at_join,
                  ctx,
                  named_guards,
                  activity_id,
                )
                (
                  { current: after_group, },
                  true,
                  Some(
                    (
                      call.is_start_node(group_node.id),
                      call.is_end_node(group_node.id),
                    ),
                  ),
                )
              } else {
                (
                  {
                    current: Some(
                      NodeStateData::Group(node_name~, children=next_children),
                    ),
                  },
                  true,
                  None,
                )
              }
            GroupKind::Every =>
              if all_seqs_completed(next_children) {
                let after_group = advance_after_node(
                  call,
                  group_node.id,
                  stop_at_join,
                  ctx,
                  named_guards,
                  activity_id,
                )
                (
                  { current: after_group, },
                  true,
                  Some(
                    (
                      call.is_start_node(group_node.id),
                      call.is_end_node(group_node.id),
                    ),
                  ),
                )
              } else {
                (
                  {
                    current: Some(
                      NodeStateData::Group(node_name~, children=next_children),
                    ),
                  },
                  true,
                  None,
                )
              }
            GroupKind::Race =>
              if child_was_end || updated_child.current is None {
                let after_group = advance_after_node(
                  call,
                  group_node.id,
                  stop_at_join,
                  ctx,
                  named_guards,
                  activity_id,
                )
                (
                  { current: after_group, },
                  true,
                  Some(
                    (
                      call.is_start_node(group_node.id),
                      call.is_end_node(group_node.id),
                    ),
                  ),
                )
              } else {
                (
                  {
                    current: Some(
                      NodeStateData::Group(node_name~, children=next_children),
                    ),
                  },
                  true,
                  None,
                )
              }
          }
      }
    }
    Some(NodeStateData::Parallel(split_name~, join_name~, branches~)) => {
      let split_node = call.find_node_by_name(split_name).unwrap()
      let join_node = call.find_node_by_name(join_name).unwrap()
      let mut matched_idx = -1
      let mut updated_branch : SeqStateData = { current: None, }
      for i = 0; i < branches.length(); i = i + 1 {
        let (next_b, matched, _) = advance_seq_state(
          call,
          branches[i],
          interaction_name,
          Some(join_node.id),
          ctx,
          named_guards,
          activity_id,
        )
        if matched {
          matched_idx = i
          updated_branch = next_b
          break
        }
      }
      if matched_idx < 0 {
        return (seq_state, false, None)
      }
      let next_branches = branches.copy()
      next_branches[matched_idx] = updated_branch
      if all_seqs_completed(next_branches) {
        let after_join = advance_after_node(
          call,
          join_node.id,
          stop_at_join,
          ctx,
          named_guards,
          activity_id,
        )
        (
          { current: after_join, },
          true,
          Some(
            (call.is_start_node(split_node.id), call.is_end_node(join_node.id)),
          ),
        )
      } else {
        (
          {
            current: Some(
              NodeStateData::Parallel(
                split_name~,
                join_name~,
                branches=next_branches,
              ),
            ),
          },
          true,
          None,
        )
      }
    }
  }
}

///|
/// Pure functional state advancement for completing `interaction_name` in `state`.
/// Validates the current state against the compiled graph, verifies availability,
/// applies `Group` and `Gateway` transition semantics, and returns the next state.
pub fn ActivityCall::advance_state(
  self : ActivityCall,
  state : ActivityStateData,
  interaction_name : String,
  ctx~ : @runtime.InteractionContext = @runtime.InteractionContext::new(),
  named_guards~ : Map[String, (@runtime.InteractionContext) -> Bool] = Map([]),
  activity_id~ : String = "",
) -> ActivityStateData raise ActivityStateError {
  self.validate_state(state, activity_id~)
  if !self.is_interaction_available(state, interaction_name) {
    raise ActivityStateError::InteractionNotAvailable(
      activity=self.activity.name,
      activity_id~,
      interaction=interaction_name,
    )
  }
  let (next_root, matched, _) = advance_seq_state(
    self,
    state.root,
    interaction_name,
    None,
    ctx,
    named_guards,
    activity_id,
  )
  if !matched {
    raise ActivityStateError::InteractionNotAvailable(
      activity=self.activity.name,
      activity_id~,
      interaction=interaction_name,
    )
  }
  { root: next_root, }
}
