///|
/// Payload carried by a node inside a compiled `ActivityCall` Arena graph.
#derive(Eq, Debug)
pub(all) enum GraphNodeKind {
  Interaction(@core.Interaction)
  Group(kind~ : GroupKind, child_seqs~ : Array[SeqId])
  Gateway(GatewayKind)
}

///|
/// Arena-allocated node inside a compiled `ActivityCall` graph.
/// All references to neighboring nodes, sequences, and transfers use integer indices.
#derive(Eq, Debug)
pub(all) struct GraphNode {
  id : NodeId
  name : String
  kind : GraphNodeKind
  parent_seq : SeqId
  parent_group : NodeId?
  incoming : Array[TransferId]
  outgoing : Array[TransferId]
  paired_gateway : NodeId?
}

///|
/// Arena-allocated directed transfer edge inside a compiled `ActivityCall` graph.
#derive(Eq, Debug)
pub(all) struct CompiledTransfer {
  id : TransferId
  name : String
  source : NodeId
  target : NodeId
  condition : TransferCondition
  seq_id : SeqId
}

///|
/// Arena-allocated sequence (representing either the root `Activity` or a branch sub-activity
/// inside an `ActivityGroup`).
#derive(Eq, Debug)
pub(all) struct ActivitySeq {
  id : SeqId
  activity_name : String
  head : NodeId
  tail : NodeId
  node_ids : Array[NodeId]
  transfer_ids : Array[TransferId]
  parent_group : NodeId?
}

///|
/// Immutable compiled Arena representation of an `Activity` workflow.
/// Contains zero bidirectional references or `Ref[...]` cycles.
#derive(Eq, Debug)
pub(all) struct ActivityCall {
  activity : Activity
  root_seq : SeqId
  nodes : Array[GraphNode]
  seqs : Array[ActivitySeq]
  transfers : Array[CompiledTransfer]
  node_by_name : Map[String, NodeId]
  interaction_by_name : Map[String, NodeId]
}

///|
fn assert_valid_activity_ident(
  kind : String,
  name : String,
) -> Unit raise ActivityError {
  if !@core.is_valid_identifier(name) {
    raise ActivityError::InvalidIdentifier(
      kind~,
      name~,
      detail="must be a valid identifier without colons or whitespace",
    )
  }
}

///|
fn detect_cycle_in_seq(
  root_activity_name : String,
  seq_node_ids : Array[NodeId],
  nodes : Array[GraphNode],
  transfers : Array[CompiledTransfer],
) -> Unit raise ActivityError {
  // 0 = unvisited, 1 = visiting (on stack), 2 = done
  let state : Map[Int32, Int32] = Map([])
  let stack : Array[Int32] = []
  fn dfs(u : Int32) -> Unit raise ActivityError {
    state.set(u, 1)
    stack.push(u)
    let node = nodes[u.to_int()]
    for tid in node.outgoing {
      let tr = transfers[tid.index.to_int()]
      let v = tr.target.index
      match state.get(v) {
        Some(1) => {
          let cycle : Array[String] = []
          let mut found = false
          for s in stack {
            if s == v {
              found = true
            }
            if found {
              cycle.push(nodes[s.to_int()].name)
            }
          }
          cycle.push(nodes[v.to_int()].name)
          raise ActivityError::CyclicGraph(activity=root_activity_name, cycle~)
        }
        Some(2) => ()
        _ => dfs(v)
      }
    }
    ignore(stack.pop())
    state.set(u, 2)
  }
  for nid in seq_node_ids {
    if state.get(nid.index) is None {
      dfs(nid.index)
    }
  }
}

///|
fn collect_reachable_forward(
  start : NodeId,
  nodes : Array[GraphNode],
  transfers : Array[CompiledTransfer],
) -> Map[Int32, Bool] {
  let visited : Map[Int32, Bool] = Map([])
  let queue : Array[Int32] = [start.index]
  visited.set(start.index, true)
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    for tid in nodes[cur.to_int()].outgoing {
      let next = transfers[tid.index.to_int()].target.index
      if !visited.contains(next) {
        visited.set(next, true)
        queue.push(next)
      }
    }
  }
  visited
}

///|
fn collect_reachable_backward(
  end_node : NodeId,
  nodes : Array[GraphNode],
  transfers : Array[CompiledTransfer],
) -> Map[Int32, Bool] {
  let visited : Map[Int32, Bool] = Map([])
  let queue : Array[Int32] = [end_node.index]
  visited.set(end_node.index, true)
  let mut head = 0
  while head < queue.length() {
    let cur = queue[head]
    head = head + 1
    for tid in nodes[cur.to_int()].incoming {
      let prev = transfers[tid.index.to_int()].source.index
      if !visited.contains(prev) {
        visited.set(prev, true)
        queue.push(prev)
      }
    }
  }
  visited
}

///|
fn find_branch_closing_parallel_join(
  root_activity_name : String,
  split_name : String,
  branch_start : NodeId,
  nodes : Array[GraphNode],
  transfers : Array[CompiledTransfer],
) -> (NodeId, Array[Int32]) raise ActivityError {
  // Walk forward from `branch_start`, tracking nested ParallelSplit/ParallelJoin depth.
  // Every path from `branch_start` must reach the same depth-0 ParallelJoin without hitting tail.
  let visited_depth : Map[Int32, Int32] = Map([])
  let internal_nodes : Array[Int32] = []
  let closing_joins : Array[NodeId] = []
  fn walk(cur : NodeId, depth : Int32) -> Unit raise ActivityError {
    let node = nodes[cur.index.to_int()]
    match node.kind {
      GraphNodeKind::Gateway(GatewayKind::ParallelJoin) =>
        if depth == 0 {
          if !closing_joins.contains(cur) {
            closing_joins.push(cur)
          }
          return
        }
      _ => ()
    }
    match visited_depth.get(cur.index) {
      Some(prev_depth) => {
        if prev_depth != depth {
          raise ActivityError::InvalidGateway(
            activity=root_activity_name,
            gateway=split_name,
            detail="inconsistent parallel nesting depth at node '" +
              node.name +
              "'",
          )
        }
        return
      }
      None => {
        visited_depth.set(cur.index, depth)
        internal_nodes.push(cur.index)
      }
    }
    let next_depth = match node.kind {
      GraphNodeKind::Gateway(GatewayKind::ParallelSplit) => depth + 1
      GraphNodeKind::Gateway(GatewayKind::ParallelJoin) => depth - 1
      _ => depth
    }
    if node.outgoing.is_empty() {
      raise ActivityError::InvalidGateway(
        activity=root_activity_name,
        gateway=split_name,
        detail="branch starting at '" +
          nodes[branch_start.index.to_int()].name +
          "' reaches sequence end without a matching ParallelJoin",
      )
    }
    for tid in node.outgoing {
      let target = transfers[tid.index.to_int()].target
      walk(target, next_depth)
    }
  }
  walk(branch_start, 0)
  if closing_joins.length() != 1 {
    raise ActivityError::InvalidGateway(
      activity=root_activity_name,
      gateway=split_name,
      detail="parallel branch must close at exactly one ParallelJoin",
    )
  }
  (closing_joins[0], internal_nodes)
}

///|
fn validate_and_pair_gateways_in_seq(
  root_activity_name : String,
  seq_node_ids : Array[NodeId],
  nodes : Array[GraphNode],
  transfers : Array[CompiledTransfer],
) -> Unit raise ActivityError {
  // 1. Validate local degree & condition rules for every node in this sequence
  for nid in seq_node_ids {
    let node = nodes[nid.index.to_int()]
    match node.kind {
      GraphNodeKind::Interaction(_) | GraphNodeKind::Group(..) =>
        if node.incoming.length() > 1 {
          raise ActivityError::InvalidGateway(
            activity=root_activity_name,
            gateway=node.name,
            detail="non-gateway node cannot have multiple incoming transfers without a Join gateway",
          )
        }
      GraphNodeKind::Gateway(gw_kind) =>
        match gw_kind {
          GatewayKind::Unconfigured =>
            raise ActivityError::InvalidGateway(
              activity=root_activity_name,
              gateway=node.name,
              detail="gateway is unconfigured",
            )
          GatewayKind::ExclusiveSplit => {
            if node.incoming.length() != 1 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ExclusiveSplit must have exactly 1 incoming transfer",
              )
            }
            if node.outgoing.length() < 2 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ExclusiveSplit must have at least 2 outgoing transfers",
              )
            }
            let mut default_count = 0
            for tid in node.outgoing {
              let tr = transfers[tid.index.to_int()]
              match tr.condition {
                TransferCondition::DefaultBranch =>
                  default_count = default_count + 1
                TransferCondition::Predicate(_)
                | TransferCondition::NamedGuard(_) => ()
                TransferCondition::Unconditional =>
                  raise ActivityError::InvalidGateway(
                    activity=root_activity_name,
                    gateway=node.name,
                    detail="ExclusiveSplit outgoing transfer '" +
                      tr.name +
                      "' must declare a condition or DefaultBranch",
                  )
              }
            }
            if default_count > 1 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ExclusiveSplit can declare at most one DefaultBranch",
              )
            }
          }
          GatewayKind::ExclusiveJoin => {
            if node.incoming.length() < 2 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ExclusiveJoin must have at least 2 incoming transfers",
              )
            }
            if node.outgoing.length() > 1 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ExclusiveJoin can have at most 1 outgoing transfer",
              )
            }
          }
          GatewayKind::ParallelSplit => {
            if node.incoming.length() > 1 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ParallelSplit cannot have multiple incoming transfers",
              )
            }
            if node.outgoing.length() < 2 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ParallelSplit must have at least 2 outgoing transfers",
              )
            }
            for tid in node.outgoing {
              let tr = transfers[tid.index.to_int()]
              match tr.condition {
                TransferCondition::Unconditional => ()
                _ =>
                  raise ActivityError::InvalidGateway(
                    activity=root_activity_name,
                    gateway=node.name,
                    detail="ParallelSplit outgoing transfer '" +
                      tr.name +
                      "' must be Unconditional",
                  )
              }
            }
          }
          GatewayKind::ParallelJoin => {
            if node.incoming.length() < 2 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ParallelJoin must have at least 2 incoming transfers",
              )
            }
            if node.outgoing.length() > 1 {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ParallelJoin can have at most 1 outgoing transfer",
              )
            }
          }
        }
    }
  }

  // 2. Pair every ParallelSplit with its matching ParallelJoin and verify SESE isolation
  let join_owner : Map[Int32, NodeId] = Map([])
  for nid in seq_node_ids {
    let node = nodes[nid.index.to_int()]
    match node.kind {
      GraphNodeKind::Gateway(GatewayKind::ParallelSplit) => {
        let mut expected_join : NodeId? = None
        let branch_node_sets : Array[Map[Int32, Bool]] = []
        let all_region_nodes : Map[Int32, Bool] = Map([])
        for tid in node.outgoing {
          let target = transfers[tid.index.to_int()].target
          let (join_id, internal_ids) = find_branch_closing_parallel_join(
            root_activity_name,
            node.name,
            target,
            nodes,
            transfers,
          )
          if internal_ids.is_empty() {
            raise ActivityError::InvalidGateway(
              activity=root_activity_name,
              gateway=node.name,
              detail="ParallelSplit cannot connect directly to ParallelJoin '" +
                nodes[join_id.index.to_int()].name +
                "' without an intermediate node",
            )
          }
          match expected_join {
            None => expected_join = Some(join_id)
            Some(prev_join) =>
              if prev_join != join_id {
                raise ActivityError::InvalidGateway(
                  activity=root_activity_name,
                  gateway=node.name,
                  detail="ParallelSplit branches converge at different ParallelJoin gateways",
                )
              }
          }
          let bset : Map[Int32, Bool] = Map([])
          for internal_idx in internal_ids {
            if all_region_nodes.contains(internal_idx) {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="ParallelSplit branches share internal node '" +
                  nodes[internal_idx.to_int()].name +
                  "' before ParallelJoin",
              )
            }
            all_region_nodes.set(internal_idx, true)
            bset.set(internal_idx, true)
          }
          branch_node_sets.push(bset)
        }
        let join_id = match expected_join {
          Some(jid) => jid
          None =>
            raise ActivityError::InvalidGateway(
              activity=root_activity_name,
              gateway=node.name,
              detail="ParallelSplit has no matching ParallelJoin",
            )
        }
        if join_owner.contains(join_id.index) {
          raise ActivityError::InvalidGateway(
            activity=root_activity_name,
            gateway=nodes[join_id.index.to_int()].name,
            detail="ParallelJoin is shared by multiple ParallelSplit gateways",
          )
        }
        let join_node = nodes[join_id.index.to_int()]
        if join_node.incoming.length() != node.outgoing.length() {
          raise ActivityError::InvalidGateway(
            activity=root_activity_name,
            gateway=join_node.name,
            detail="ParallelJoin incoming branch count does not match ParallelSplit outgoing branch count",
          )
        }
        // Verify no external transfer enters any internal node of the parallel region
        for internal_idx, _ in all_region_nodes {
          let inode = nodes[internal_idx.to_int()]
          for in_tid in inode.incoming {
            let src_idx = transfers[in_tid.index.to_int()].source.index
            if src_idx != nid.index && !all_region_nodes.contains(src_idx) {
              raise ActivityError::InvalidGateway(
                activity=root_activity_name,
                gateway=node.name,
                detail="external transfer enters parallel region at node '" +
                  inode.name +
                  "'",
              )
            }
          }
        }
        // Verify every incoming edge to join_node comes from inside the parallel region (or directly from split)
        for in_tid in join_node.incoming {
          let src_idx = transfers[in_tid.index.to_int()].source.index
          if src_idx != nid.index && !all_region_nodes.contains(src_idx) {
            raise ActivityError::InvalidGateway(
              activity=root_activity_name,
              gateway=join_node.name,
              detail="external transfer enters ParallelJoin from outside its paired ParallelSplit",
            )
          }
        }
        join_owner.set(join_id.index, nid)
        nodes[nid.index.to_int()] = { ..node, paired_gateway: Some(join_id), }
        nodes[join_id.index.to_int()] = {
          ..join_node,
          paired_gateway: Some(nid),
        }
      }
      _ => ()
    }
  }

  // 3. Ensure every ParallelJoin in this sequence was paired with a ParallelSplit
  for nid in seq_node_ids {
    let node = nodes[nid.index.to_int()]
    match node.kind {
      GraphNodeKind::Gateway(GatewayKind::ParallelJoin) =>
        if !join_owner.contains(nid.index) {
          raise ActivityError::InvalidGateway(
            activity=root_activity_name,
            gateway=node.name,
            detail="ParallelJoin has no matching ParallelSplit",
          )
        }
      _ => ()
    }
  }
}

///|
fn check_no_contextless_exclusive_split(
  root_activity_name : String,
  node_id : NodeId,
  nodes : Array[GraphNode],
  seqs : Array[ActivitySeq],
  transfers : Array[CompiledTransfer],
) -> Unit raise ActivityError {
  let node = nodes[node_id.index.to_int()]
  match node.kind {
    GraphNodeKind::Interaction(_) => ()
    GraphNodeKind::Group(child_seqs~, ..) =>
      for cseq_id in child_seqs {
        let cseq = seqs[cseq_id.index.to_int()]
        check_no_contextless_exclusive_split(
          root_activity_name,
          cseq.head,
          nodes,
          seqs,
          transfers,
        )
      }
    GraphNodeKind::Gateway(GatewayKind::ParallelSplit) =>
      for tid in node.outgoing {
        let target = transfers[tid.index.to_int()].target
        check_no_contextless_exclusive_split(
          root_activity_name, target, nodes, seqs, transfers,
        )
      }
    GraphNodeKind::Gateway(GatewayKind::ExclusiveSplit) =>
      raise ActivityError::InvalidGateway(
        activity=root_activity_name,
        gateway=node.name,
        detail="ExclusiveSplit is reachable from activity entry without a preceding Interaction to provide routing context",
      )
    GraphNodeKind::Gateway(_) => ()
  }
}

///|
/// Compiles an immutable declarative `Activity` into a validated, Arena-indexed,
/// cycle-free `ActivityCall` graph.
pub fn ActivityCall::compile(
  activity : Activity,
) -> ActivityCall raise ActivityError {
  assert_valid_activity_ident("Activity", activity.name)
  let root_name = activity.name
  let nodes : Array[GraphNode] = []
  let seqs : Array[ActivitySeq] = []
  let transfers : Array[CompiledTransfer] = []
  let node_by_name : Map[String, NodeId] = Map([])
  let interaction_by_name : Map[String, NodeId] = Map([])
  let pending_seqs : Array[
    (SeqId, Activity, Map[String, NodeId], Array[NodeId], NodeId?),
  ] = []

  // Pass 1: Register all nodes across the entire activity tree so cross-level
  // transfer detection sees parent interactions, parent gateways, sibling branches,
  // and descendants regardless of declaration order.
  fn register_seq_nodes(
    act : Activity,
    parent_group : NodeId?,
  ) -> SeqId raise ActivityError {
    assert_valid_activity_ident("Activity", act.name)
    for ev in act.events {
      assert_valid_activity_ident("ActivityEvent", ev.name)
    }
    if act.interactions.is_empty() &&
      act.groups.is_empty() &&
      act.gateways.is_empty() {
      raise ActivityError::EmptyActivity(activity=act.name)
    }

    let seq_id : SeqId = { index: seqs.length(), }
    seqs.push({
      id: seq_id,
      activity_name: act.name,
      head: { index: -1, },
      tail: { index: -1, },
      node_ids: [],
      transfer_ids: [],
      parent_group,
    })

    let level_nodes : Map[String, NodeId] = Map([])
    let seq_node_ids : Array[NodeId] = []

    // 1a. Register interactions at this level
    for inter in act.interactions {
      assert_valid_activity_ident("Interaction", inter.name)
      if interaction_by_name.contains(inter.name) {
        raise ActivityError::DuplicateInteractionName(
          activity=root_name,
          interaction=inter.name,
        )
      }
      if node_by_name.contains(inter.name) {
        raise ActivityError::DuplicateNodeName(
          activity=root_name,
          node=inter.name,
        )
      }
      let nid : NodeId = { index: nodes.length(), }
      nodes.push({
        id: nid,
        name: inter.name,
        kind: GraphNodeKind::Interaction(inter),
        parent_seq: seq_id,
        parent_group,
        incoming: [],
        outgoing: [],
        paired_gateway: None,
      })
      node_by_name.set(inter.name, nid)
      interaction_by_name.set(inter.name, nid)
      level_nodes.set(inter.name, nid)
      seq_node_ids.push(nid)
    }

    // 1b. Register gateways at this level before descending into child groups
    for gw in act.gateways {
      assert_valid_activity_ident("Gateway", gw.name)
      if node_by_name.contains(gw.name) {
        raise ActivityError::DuplicateNodeName(activity=root_name, node=gw.name)
      }
      let gwid : NodeId = { index: nodes.length(), }
      nodes.push({
        id: gwid,
        name: gw.name,
        kind: GraphNodeKind::Gateway(gw.kind),
        parent_seq: seq_id,
        parent_group,
        incoming: [],
        outgoing: [],
        paired_gateway: None,
      })
      node_by_name.set(gw.name, gwid)
      level_nodes.set(gw.name, gwid)
      seq_node_ids.push(gwid)
    }

    // 1c. Register groups and recursively register their branch sub-activities
    for group in act.groups {
      assert_valid_activity_ident("ActivityGroup", group.name)
      if node_by_name.contains(group.name) {
        raise ActivityError::DuplicateNodeName(
          activity=root_name,
          node=group.name,
        )
      }
      if group.activities.is_empty() {
        raise ActivityError::EmptyGroup(activity=root_name, group=group.name)
      }
      let gid : NodeId = { index: nodes.length(), }
      nodes.push({
        id: gid,
        name: group.name,
        kind: GraphNodeKind::Group(kind=group.kind, child_seqs=[]),
        parent_seq: seq_id,
        parent_group,
        incoming: [],
        outgoing: [],
        paired_gateway: None,
      })
      node_by_name.set(group.name, gid)
      level_nodes.set(group.name, gid)
      seq_node_ids.push(gid)

      let child_seqs : Array[SeqId] = []
      for sub in group.activities {
        let sub_seq = register_seq_nodes(sub, Some(gid))
        child_seqs.push(sub_seq)
      }
      let prev_node = nodes[gid.index.to_int()]
      nodes[gid.index.to_int()] = {
        ..prev_node,
        kind: GraphNodeKind::Group(kind=group.kind, child_seqs~),
      }
    }

    pending_seqs.push((seq_id, act, level_nodes, seq_node_ids, parent_group))
    seq_id
  }

  let root_seq = register_seq_nodes(activity, None)

  // Fail-fast on any Unconfigured gateway anywhere in the activity before
  // reporting secondary start/end or transfer errors.
  for node in nodes {
    match node.kind {
      GraphNodeKind::Gateway(GatewayKind::Unconfigured) =>
        raise ActivityError::InvalidGateway(
          activity=root_name,
          gateway=node.name,
          detail="gateway is unconfigured",
        )
      _ => ()
    }
  }

  // Pass 2: Process transfers, detect cycles, check start/end/reachability,
  // and validate/pair gateways for every sequence.
  for entry in pending_seqs {
    let (seq_id, act, level_nodes, seq_node_ids, parent_group) = entry
    let seq_transfer_ids : Array[TransferId] = []
    let seen_edges : Map[String, Bool] = Map([])

    for tr in act.transfers {
      assert_valid_activity_ident("Transfer", tr.name)
      let src_id = match level_nodes.get(tr.source) {
        Some(id) => id
        None =>
          if node_by_name.contains(tr.source) {
            raise ActivityError::CrossLevelTransfer(
              activity=root_name,
              transfer=tr.name,
              role="source",
              endpoint=tr.source,
            )
          } else {
            raise ActivityError::UnknownTransferEndpoint(
              activity=root_name,
              transfer=tr.name,
              role="source",
              endpoint=tr.source,
            )
          }
      }
      let tgt_id = match level_nodes.get(tr.target) {
        Some(id) => id
        None =>
          if node_by_name.contains(tr.target) {
            raise ActivityError::CrossLevelTransfer(
              activity=root_name,
              transfer=tr.name,
              role="target",
              endpoint=tr.target,
            )
          } else {
            raise ActivityError::UnknownTransferEndpoint(
              activity=root_name,
              transfer=tr.name,
              role="target",
              endpoint=tr.target,
            )
          }
      }
      let src_node = nodes[src_id.index.to_int()]
      match src_node.kind {
        GraphNodeKind::Interaction(_) | GraphNodeKind::Group(..) => {
          if !src_node.outgoing.is_empty() {
            raise ActivityError::MultipleOutgoingTransfers(
              activity=root_name,
              source=src_node.name,
            )
          }
          match tr.condition {
            TransferCondition::Unconditional => ()
            _ =>
              raise ActivityError::InvalidGateway(
                activity=root_name,
                gateway=src_node.name,
                detail="conditional or default transfer '" +
                  tr.name +
                  "' is only allowed on ExclusiveSplit gateways",
              )
          }
        }
        GraphNodeKind::Gateway(GatewayKind::ExclusiveJoin)
        | GraphNodeKind::Gateway(GatewayKind::ParallelJoin) =>
          match tr.condition {
            TransferCondition::Unconditional => ()
            _ =>
              raise ActivityError::InvalidGateway(
                activity=root_name,
                gateway=src_node.name,
                detail="Join gateway outgoing transfer '" +
                  tr.name +
                  "' must be Unconditional",
              )
          }
        GraphNodeKind::Gateway(_) => ()
      }
      let edge_key = src_id.index.to_string() + "->" + tgt_id.index.to_string()
      if seen_edges.contains(edge_key) {
        raise ActivityError::InvalidGateway(
          activity=root_name,
          gateway=src_node.name,
          detail="duplicate transfer between '" +
            src_node.name +
            "' and '" +
            nodes[tgt_id.index.to_int()].name +
            "'",
        )
      }
      seen_edges.set(edge_key, true)
      let tid : TransferId = { index: transfers.length(), }
      transfers.push({
        id: tid,
        name: tr.name,
        source: src_id,
        target: tgt_id,
        condition: tr.condition,
        seq_id,
      })
      nodes[src_id.index.to_int()].outgoing.push(tid)
      nodes[tgt_id.index.to_int()].incoming.push(tid)
      seq_transfer_ids.push(tid)
    }

    // Cycle detection (before start/end checks so pure cycles report CyclicGraph clearly)
    detect_cycle_in_seq(root_name, seq_node_ids, nodes, transfers)

    // Validate unique start & unique end node
    let starts : Array[NodeId] = []
    let ends : Array[NodeId] = []
    for nid in seq_node_ids {
      let n = nodes[nid.index.to_int()]
      if n.incoming.is_empty() {
        starts.push(nid)
      }
      if n.outgoing.is_empty() {
        ends.push(nid)
      }
    }
    if starts.length() != 1 {
      raise ActivityError::InvalidStartNodeCount(
        activity=root_name,
        count=starts.length(),
      )
    }
    if ends.length() != 1 {
      raise ActivityError::InvalidEndNodeCount(
        activity=root_name,
        count=ends.length(),
      )
    }
    let head = starts[0]
    let tail = ends[0]

    // Reachability: every node in this level must be reachable from head and reach tail
    let fwd = collect_reachable_forward(head, nodes, transfers)
    let bwd = collect_reachable_backward(tail, nodes, transfers)
    for nid in seq_node_ids {
      if !fwd.contains(nid.index) || !bwd.contains(nid.index) {
        raise ActivityError::UnreachableNode(
          activity=root_name,
          node=nodes[nid.index.to_int()].name,
        )
      }
    }

    // Validate gateway rules & pair ParallelSplit / ParallelJoin
    validate_and_pair_gateways_in_seq(root_name, seq_node_ids, nodes, transfers)

    seqs[seq_id.index.to_int()] = {
      id: seq_id,
      activity_name: act.name,
      head,
      tail,
      node_ids: seq_node_ids,
      transfer_ids: seq_transfer_ids,
      parent_group,
    }
  }

  // Pass 3: Reject any ExclusiveSplit reachable from root entry without a
  // preceding Interaction (e.g., ParallelSplit as root head leading directly
  // into ExclusiveSplit, which has no InteractionContext at initial_state()).
  let root_head = seqs[root_seq.index.to_int()].head
  check_no_contextless_exclusive_split(
    root_name, root_head, nodes, seqs, transfers,
  )

  {
    activity,
    root_seq,
    nodes,
    seqs,
    transfers,
    node_by_name,
    interaction_by_name,
  }
}

///|
/// Returns the Arena `GraphNode` at `id`.
pub fn ActivityCall::node(self : ActivityCall, id : NodeId) -> GraphNode {
  self.nodes[id.index.to_int()]
}

///|
/// Returns the Arena `ActivitySeq` at `id`.
pub fn ActivityCall::seq(self : ActivityCall, id : SeqId) -> ActivitySeq {
  self.seqs[id.index.to_int()]
}

///|
/// Returns the Arena `CompiledTransfer` at `id`.
pub fn ActivityCall::transfer(
  self : ActivityCall,
  id : TransferId,
) -> CompiledTransfer {
  self.transfers[id.index.to_int()]
}

///|
/// Looks up a compiled `GraphNode` by unique node name.
pub fn ActivityCall::find_node_by_name(
  self : ActivityCall,
  name : String,
) -> GraphNode? {
  match self.node_by_name.get(name) {
    Some(id) => Some(self.nodes[id.index.to_int()])
    None => None
  }
}

///|
/// Looks up a compiled interaction `GraphNode` by interaction name.
pub fn ActivityCall::find_interaction_node(
  self : ActivityCall,
  interaction_name : String,
) -> GraphNode? {
  match self.interaction_by_name.get(interaction_name) {
    Some(id) => Some(self.nodes[id.index.to_int()])
    None => None
  }
}

///|
/// Returns `true` when `id` is the entry (`head`) node of its containing `ActivitySeq`.
pub fn ActivityCall::is_start_node(self : ActivityCall, id : NodeId) -> Bool {
  let node = self.node(id)
  self.seq(node.parent_seq).head == id
}

///|
/// Returns `true` when `id` is the exit (`tail`) node of its containing `ActivitySeq`.
pub fn ActivityCall::is_end_node(self : ActivityCall, id : NodeId) -> Bool {
  let node = self.node(id)
  self.seq(node.parent_seq).tail == id
}

///|
fn is_head_interaction_from_node(
  call : ActivityCall,
  node_id : NodeId,
  interaction_name : String,
) -> Bool {
  let node = call.node(node_id)
  match node.kind {
    GraphNodeKind::Interaction(inter) => inter.name == interaction_name
    GraphNodeKind::Group(child_seqs~, ..) => {
      for cseq_id in child_seqs {
        let cseq = call.seq(cseq_id)
        if is_head_interaction_from_node(call, cseq.head, interaction_name) {
          return true
        }
      }
      false
    }
    GraphNodeKind::Gateway(GatewayKind::ParallelSplit)
    | GraphNodeKind::Gateway(GatewayKind::ExclusiveSplit) => {
      for tid in node.outgoing {
        let target = call.transfer(tid).target
        if is_head_interaction_from_node(call, target, interaction_name) {
          return true
        }
      }
      false
    }
    GraphNodeKind::Gateway(_) => false
  }
}

///|
/// Returns `true` if `interaction_name` is an entry interaction of the activity
/// (including branch heads when the root head is an `ActivityGroup` or split `Gateway`).
pub fn ActivityCall::is_head_interaction(
  self : ActivityCall,
  interaction_name : String,
) -> Bool {
  let root = self.seq(self.root_seq)
  is_head_interaction_from_node(self, root.head, interaction_name)
}
