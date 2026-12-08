///|
fn mk_val_inter(name : String) -> @core.Interaction {
  @core.Interaction::new(
    name~,
    action=@core.Action::new(name, kind=@core.ActionKind::Custom(name)),
  )
}

///|
fn compile_err(act : @activity.Activity) -> @activity.ActivityError? {
  let _ = @activity.ActivityCall::compile(act) catch { err => return Some(err) }
  None
}

///|
fn manager_err(acts : Array[@activity.Activity]) -> @activity.ActivityError? {
  let _ = @activity.ActivityManager::new(acts) catch { err => return Some(err) }
  None
}

///|
test "[Q05-C1-Z2] invalid identifiers, empty activity, empty group & duplicate names fail-fast" {
  // 1. Invalid identifiers across all declaration kinds
  match
    compile_err(
      @activity.Activity::new("bad:act", interactions=[mk_val_inter("step1")]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Activity", ..)) => ()
    _ => fail("expected InvalidIdentifier for colon Activity")
  }
  match
    compile_err(
      @activity.Activity::new("bad act", interactions=[mk_val_inter("step1")]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Activity", ..)) => ()
    _ => fail("expected InvalidIdentifier for spaced Activity")
  }
  match
    compile_err(
      @activity.Activity::new("", interactions=[mk_val_inter("step1")]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Activity", ..)) => ()
    _ => fail("expected InvalidIdentifier for empty Activity name")
  }
  match
    compile_err(
      @activity.Activity::new("okAct", interactions=[mk_val_inter("bad:step")]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Interaction", ..)) =>
      ()
    _ => fail("expected InvalidIdentifier for Interaction")
  }
  match
    compile_err(
      @activity.Activity::new("okAct", groups=[
        @activity.ActivityGroup::any("bad:grp", [
          @activity.Activity::new("b1", interactions=[mk_val_inter("s1")]),
        ]),
      ]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="ActivityGroup", ..)) =>
      ()
    _ => fail("expected InvalidIdentifier for ActivityGroup")
  }
  match
    compile_err(
      @activity.Activity::new("okAct", interactions=[mk_val_inter("s1")], gateways=[
        @activity.Gateway::exclusive_split("bad:gw"),
      ]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Gateway", ..)) => ()
    _ => fail("expected InvalidIdentifier for Gateway")
  }
  match
    compile_err(
      @activity.Activity::new(
        "okAct",
        interactions=[mk_val_inter("s1"), mk_val_inter("s2")],
        transfers=[@activity.Transfer::new("bad:tr", source="s1", target="s2")],
      ),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Transfer", ..)) => ()
    _ => fail("expected InvalidIdentifier for Transfer")
  }
  match
    compile_err(
      @activity.Activity::new("okAct", interactions=[mk_val_inter("s1")], events=[
        @activity.ActivityEvent::new("bad:ev"),
      ]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="ActivityEvent", ..)) =>
      ()
    _ => fail("expected InvalidIdentifier for ActivityEvent")
  }
  match
    compile_err(
      @activity.Activity::new("okAct", groups=[
        @activity.ActivityGroup::any("g1", [
          @activity.Activity::new("bad:sub", interactions=[mk_val_inter("s1")]),
        ]),
      ]),
    ) {
    Some(@activity.ActivityError::InvalidIdentifier(kind="Activity", ..)) => ()
    _ => fail("expected InvalidIdentifier for sub-Activity")
  }

  // 2. EmptyActivity (root & nested branch)
  assert_eq(
    compile_err(@activity.Activity::new("emptyRoot")),
    Some(@activity.ActivityError::EmptyActivity(activity="emptyRoot")),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new("rootWithEmptySub", groups=[
        @activity.ActivityGroup::every("g1", [
          @activity.Activity::new("nonEmpty", interactions=[mk_val_inter("s1")]),
          @activity.Activity::new("emptySub"),
        ]),
      ]),
    ),
    Some(@activity.ActivityError::EmptyActivity(activity="emptySub")),
  )

  // 3. EmptyGroup (Any, Every, Race)
  for
    kind in [
      @activity.GroupKind::Any,
      @activity.GroupKind::Every,
      @activity.GroupKind::Race,
    ] {
    assert_eq(
      compile_err(
        @activity.Activity::new("emptyGrpAct", groups=[
          @activity.ActivityGroup::new("emptyG", kind~, activities=[]),
        ]),
      ),
      Some(
        @activity.ActivityError::EmptyGroup(
          activity="emptyGrpAct",
          group="emptyG",
        ),
      ),
    )
  }

  // 4. DuplicateActivityName via ActivityManager::new
  let a1 = @activity.Activity::new("dupAct", interactions=[mk_val_inter("s1")])
  let a2 = @activity.Activity::new("dupAct", interactions=[mk_val_inter("s2")])
  assert_eq(
    manager_err([a1, a2]),
    Some(@activity.ActivityError::DuplicateActivityName("dupAct")),
  )

  // 5. DuplicateInteractionName (same level, parent-vs-child, sibling branches)
  assert_eq(
    compile_err(
      @activity.Activity::new("dupInterSame", interactions=[
        mk_val_inter("step"),
        mk_val_inter("step"),
      ]),
    ),
    Some(
      @activity.ActivityError::DuplicateInteractionName(
        activity="dupInterSame",
        interaction="step",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "dupInterCross",
        interactions=[mk_val_inter("step")],
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new("b1", interactions=[mk_val_inter("step")]),
          ]),
        ],
        transfers=[@activity.Transfer::new("t1", source="step", target="g1")],
      ),
    ),
    Some(
      @activity.ActivityError::DuplicateInteractionName(
        activity="dupInterCross",
        interaction="step",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new("dupInterSibling", groups=[
        @activity.ActivityGroup::every("g1", [
          @activity.Activity::new("b1", interactions=[mk_val_inter("shared")]),
          @activity.Activity::new("b2", interactions=[mk_val_inter("shared")]),
        ]),
      ]),
    ),
    Some(
      @activity.ActivityError::DuplicateInteractionName(
        activity="dupInterSibling",
        interaction="shared",
      ),
    ),
  )

  // 6. DuplicateNodeName (Interaction vs Group, Interaction vs Gateway, Group vs Group, Gateway vs Gateway)
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "dupNodeIG",
        interactions=[mk_val_inter("clash")],
        groups=[
          @activity.ActivityGroup::any("clash", [
            @activity.Activity::new("b1", interactions=[mk_val_inter("s1")]),
          ]),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::DuplicateNodeName(
        activity="dupNodeIG",
        node="clash",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "dupNodeIGw",
        interactions=[mk_val_inter("clash")],
        gateways=[@activity.Gateway::exclusive_split("clash")],
      ),
    ),
    Some(
      @activity.ActivityError::DuplicateNodeName(
        activity="dupNodeIGw",
        node="clash",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new("dupNodeGG", groups=[
        @activity.ActivityGroup::any("clash", [
          @activity.Activity::new("b1", interactions=[mk_val_inter("s1")]),
        ]),
        @activity.ActivityGroup::every("clash", [
          @activity.Activity::new("b2", interactions=[mk_val_inter("s2")]),
        ]),
      ]),
    ),
    Some(
      @activity.ActivityError::DuplicateNodeName(
        activity="dupNodeGG",
        node="clash",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "dupNodeGwGw",
        interactions=[mk_val_inter("s1")],
        gateways=[
          @activity.Gateway::parallel_split("gwClash"),
          @activity.Gateway::parallel_join("gwClash"),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::DuplicateNodeName(
        activity="dupNodeGwGw",
        node="gwClash",
      ),
    ),
  )
}

///|
test "[Q05-C1-Z2] unknown endpoints, four-direction cross-level transfers, multi-out, cycles & start/end counts" {
  // 1. UnknownTransferEndpoint (source & target)
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "unkSrc",
        interactions=[mk_val_inter("a"), mk_val_inter("b")],
        transfers=[@activity.Transfer::new("t1", source="ghost", target="b")],
      ),
    ),
    Some(
      @activity.ActivityError::UnknownTransferEndpoint(
        activity="unkSrc",
        transfer="t1",
        role="source",
        endpoint="ghost",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "unkTgt",
        interactions=[mk_val_inter("a"), mk_val_inter("b")],
        transfers=[@activity.Transfer::new("t1", source="a", target="ghost")],
      ),
    ),
    Some(
      @activity.ActivityError::UnknownTransferEndpoint(
        activity="unkTgt",
        transfer="t1",
        role="target",
        endpoint="ghost",
      ),
    ),
  )

  // 2a. CrossLevelTransfer: parent -> child interaction
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "crossP2C",
        interactions=[mk_val_inter("rootStart")],
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new("b1", interactions=[
              mk_val_inter("childStep"),
            ]),
          ]),
        ],
        transfers=[
          @activity.Transfer::new(
            "t_bad",
            source="rootStart",
            target="childStep",
          ),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossP2C",
        transfer="t_bad",
        role="target",
        endpoint="childStep",
      ),
    ),
  )

  // 2b. CrossLevelTransfer: child -> parent interaction
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "crossC2PInter",
        interactions=[mk_val_inter("rootStart")],
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new(
              "b1",
              interactions=[mk_val_inter("childStep")],
              transfers=[
                @activity.Transfer::new(
                  "t_escape",
                  source="childStep",
                  target="rootStart",
                ),
              ],
            ),
          ]),
        ],
        transfers=[
          @activity.Transfer::new("t_ok", source="rootStart", target="g1"),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossC2PInter",
        transfer="t_escape",
        role="target",
        endpoint="rootStart",
      ),
    ),
  )

  // 2c. CrossLevelTransfer: child -> parent Gateway (must NOT misclassify as UnknownTransferEndpoint!)
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "crossC2PGw",
        interactions=[mk_val_inter("rootStart"), mk_val_inter("altBranch")],
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new(
              "b1",
              interactions=[mk_val_inter("childStep")],
              transfers=[
                @activity.Transfer::new(
                  "t_to_parent_gw",
                  source="childStep",
                  target="parentJoin",
                ),
              ],
            ),
          ]),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("parentSplit"),
          @activity.Gateway::exclusive_join("parentJoin"),
        ],
        transfers=[
          @activity.Transfer::new(
            "t0",
            source="rootStart",
            target="parentSplit",
          ),
          @activity.Transfer::conditional(
            "t1",
            source="parentSplit",
            target="g1",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch(
            "t2",
            source="parentSplit",
            target="altBranch",
          ),
          @activity.Transfer::new("t3", source="g1", target="parentJoin"),
          @activity.Transfer::new("t4", source="altBranch", target="parentJoin"),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossC2PGw",
        transfer="t_to_parent_gw",
        role="target",
        endpoint="parentJoin",
      ),
    ),
  )

  // 2d. CrossLevelTransfer: sibling branch A -> sibling branch B (forward declaration order A -> B)
  assert_eq(
    compile_err(
      @activity.Activity::new("crossSibFwd", groups=[
        @activity.ActivityGroup::every("g1", [
          @activity.Activity::new(
            "branchA",
            interactions=[mk_val_inter("stepA")],
            transfers=[
              @activity.Transfer::new(
                "t_a_to_b",
                source="stepA",
                target="stepB",
              ),
            ],
          ),
          @activity.Activity::new("branchB", interactions=[
            mk_val_inter("stepB"),
          ]),
        ]),
      ]),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossSibFwd",
        transfer="t_a_to_b",
        role="target",
        endpoint="stepB",
      ),
    ),
  )

  // 2e. CrossLevelTransfer: sibling branch B -> sibling branch A (reverse declaration order B -> A)
  assert_eq(
    compile_err(
      @activity.Activity::new("crossSibRev", groups=[
        @activity.ActivityGroup::every("g1", [
          @activity.Activity::new("branchA", interactions=[
            mk_val_inter("stepA"),
          ]),
          @activity.Activity::new(
            "branchB",
            interactions=[mk_val_inter("stepB")],
            transfers=[
              @activity.Transfer::new(
                "t_b_to_a",
                source="stepB",
                target="stepA",
              ),
            ],
          ),
        ]),
      ]),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossSibRev",
        transfer="t_b_to_a",
        role="target",
        endpoint="stepA",
      ),
    ),
  )

  // 2f. CrossLevelTransfer: parent transfer with source inside child & cousin group1 -> cousin group2
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "crossChildSrc",
        interactions=[mk_val_inter("rootEnd")],
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new("b1", interactions=[
              mk_val_inter("childStep"),
            ]),
          ]),
        ],
        transfers=[
          @activity.Transfer::new(
            "t_src_child",
            source="childStep",
            target="rootEnd",
          ),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossChildSrc",
        transfer="t_src_child",
        role="source",
        endpoint="childStep",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "crossCousin",
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new("b1", interactions=[mk_val_inter("c1")], transfers=[
              @activity.Transfer::new("t_cousin", source="c1", target="c2"),
            ]),
          ]),
          @activity.ActivityGroup::any("g2", [
            @activity.Activity::new("b2", interactions=[mk_val_inter("c2")]),
          ]),
        ],
        transfers=[@activity.Transfer::new("t_g", source="g1", target="g2")],
      ),
    ),
    Some(
      @activity.ActivityError::CrossLevelTransfer(
        activity="crossCousin",
        transfer="t_cousin",
        role="target",
        endpoint="c2",
      ),
    ),
  )

  // 3. MultipleOutgoingTransfers on Interaction and ActivityGroup
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "multiOutInter",
        interactions=[mk_val_inter("a"), mk_val_inter("b"), mk_val_inter("c")],
        transfers=[
          @activity.Transfer::new("t1", source="a", target="b"),
          @activity.Transfer::new("t2", source="a", target="c"),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::MultipleOutgoingTransfers(
        activity="multiOutInter",
        source="a",
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "multiOutGroup",
        interactions=[mk_val_inter("b"), mk_val_inter("c")],
        groups=[
          @activity.ActivityGroup::any("g1", [
            @activity.Activity::new("sub", interactions=[mk_val_inter("a")]),
          ]),
        ],
        transfers=[
          @activity.Transfer::new("t1", source="g1", target="b"),
          @activity.Transfer::new("t2", source="g1", target="c"),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::MultipleOutgoingTransfers(
        activity="multiOutGroup",
        source="g1",
      ),
    ),
  )

  // 4. Non-gateway multiple incoming transfers without a Join gateway
  match
    compile_err(
      @activity.Activity::new(
        "multiInNonGw",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("endNode"),
        ],
        gateways=[@activity.Gateway::exclusive_split("xs")],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="endNode"),
          @activity.Transfer::new("t4", source="b", target="endNode"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="endNode", ..)) => ()
    _ => fail("expected InvalidGateway on multi-incoming non-gateway")
  }

  // 5. Conditional transfer on non-ExclusiveSplit node
  match
    compile_err(
      @activity.Activity::new(
        "condOnInter",
        interactions=[mk_val_inter("a"), mk_val_inter("b")],
        transfers=[
          @activity.Transfer::conditional(
            "t1",
            source="a",
            target="b",
            predicate=@core.BoolExp::True,
          ),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="a", ..)) => ()
    _ => fail("expected InvalidGateway on conditional Interaction transfer")
  }

  // 6. Directed cycles: self-loop, 2-node, multi-hop, sub-group inner cycle, gateway cycle
  match
    compile_err(
      @activity.Activity::new("selfLoop", interactions=[mk_val_inter("a")], transfers=[
        @activity.Transfer::new("t1", source="a", target="a"),
      ]),
    ) {
    Some(@activity.ActivityError::CyclicGraph(cycle~, ..)) =>
      assert_eq(cycle, ["a", "a"])
    _ => fail("expected CyclicGraph for self-loop")
  }
  match
    compile_err(
      @activity.Activity::new(
        "twoCycle",
        interactions=[mk_val_inter("a"), mk_val_inter("b")],
        transfers=[
          @activity.Transfer::new("t1", source="a", target="b"),
          @activity.Transfer::new("t2", source="b", target="a"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::CyclicGraph(cycle~, ..)) =>
      assert_eq(cycle, ["a", "b", "a"])
    _ => fail("expected CyclicGraph for 2-node cycle")
  }
  match
    compile_err(
      @activity.Activity::new(
        "multiHopCycle",
        interactions=[mk_val_inter("a"), mk_val_inter("b"), mk_val_inter("c")],
        transfers=[
          @activity.Transfer::new("t1", source="a", target="b"),
          @activity.Transfer::new("t2", source="b", target="c"),
          @activity.Transfer::new("t3", source="c", target="b"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::CyclicGraph(cycle~, ..)) =>
      assert_eq(cycle, ["b", "c", "b"])
    _ => fail("expected CyclicGraph for multi-hop cycle")
  }
  match
    compile_err(
      @activity.Activity::new("subGroupCycle", groups=[
        @activity.ActivityGroup::any("g1", [
          @activity.Activity::new(
            "b1",
            interactions=[mk_val_inter("x"), mk_val_inter("y")],
            transfers=[
              @activity.Transfer::new("t1", source="x", target="y"),
              @activity.Transfer::new("t2", source="y", target="x"),
            ],
          ),
        ]),
      ]),
    ) {
    Some(@activity.ActivityError::CyclicGraph(cycle~, ..)) =>
      assert_eq(cycle, ["x", "y", "x"])
    _ => fail("expected CyclicGraph for sub-group cycle")
  }
  match
    compile_err(
      @activity.Activity::new(
        "gwCycle",
        interactions=[
          mk_val_inter("start"),
          mk_val_inter("work"),
          mk_val_inter("done"),
        ],
        gateways=[
          @activity.Gateway::exclusive_join("xj"),
          @activity.Gateway::exclusive_split("xs"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="start", target="xj"),
          @activity.Transfer::new("t1", source="xj", target="work"),
          @activity.Transfer::new("t2", source="work", target="xs"),
          @activity.Transfer::conditional(
            "t_loop",
            source="xs",
            target="xj",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch(
            "t_done",
            source="xs",
            target="done",
          ),
        ],
      ),
    ) {
    Some(@activity.ActivityError::CyclicGraph(cycle~, ..)) =>
      assert_true(cycle.length() >= 4 && cycle[0] == cycle[cycle.length() - 1])
    _ => fail("expected CyclicGraph for gateway cycle")
  }

  // 7. InvalidStartNodeCount & InvalidEndNodeCount
  assert_eq(
    compile_err(
      @activity.Activity::new("twoStarts", interactions=[
        mk_val_inter("a"),
        mk_val_inter("b"),
      ]),
    ),
    Some(
      @activity.ActivityError::InvalidStartNodeCount(
        activity="twoStarts",
        count=2,
      ),
    ),
  )
  assert_eq(
    compile_err(
      @activity.Activity::new(
        "twoEnds",
        interactions=[mk_val_inter("s"), mk_val_inter("a"), mk_val_inter("b")],
        gateways=[@activity.Gateway::exclusive_split("xs")],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
        ],
      ),
    ),
    Some(
      @activity.ActivityError::InvalidEndNodeCount(activity="twoEnds", count=2),
    ),
  )
}

///|
test "[Q05-C1-Z2] gateway topology fail-fast matrix (Unconfigured, Exclusive & Parallel SESE)" {
  // 1. Unconfigured gateway (standalone & wired)
  match
    compile_err(
      @activity.Activity::new(
        "unconfStandalone",
        interactions=[mk_val_inter("s")],
        gateways=[@activity.Gateway::unconfigured("rawGw")],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="rawGw", ..)) => ()
    _ => fail("expected InvalidGateway for unconfigured gateway")
  }

  // 2. ExclusiveSplit invalid in-degree (0 as root) & invalid in-degree (2)
  match
    compile_err(
      @activity.Activity::new(
        "xsIn0",
        interactions=[mk_val_inter("a"), mk_val_inter("b")],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="xj"),
          @activity.Transfer::new("t4", source="b", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ => fail("expected InvalidGateway for ExclusiveSplit in=0")
  }
  match
    compile_err(
      @activity.Activity::new(
        "xsIn2",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("xs1"),
          @activity.Gateway::exclusive_split("xs2"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs1"),
          @activity.Transfer::conditional(
            "t1",
            source="xs1",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs1", target="b"),
          @activity.Transfer::new("t3", source="a", target="xs2"),
          @activity.Transfer::new("t4", source="b", target="xs2"),
          @activity.Transfer::conditional(
            "t5",
            source="xs2",
            target="c",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t6", source="xs2", target="d"),
          @activity.Transfer::new("t7", source="c", target="xj"),
          @activity.Transfer::new("t8", source="d", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs2", ..)) => ()
    _ => fail("expected InvalidGateway for ExclusiveSplit in=2")
  }

  // 3. ExclusiveSplit out < 2, Unconditional outgoing, > 1 DefaultBranch, duplicate edge
  match
    compile_err(
      @activity.Activity::new(
        "xsOut1",
        interactions=[mk_val_inter("s"), mk_val_inter("a")],
        gateways=[@activity.Gateway::exclusive_split("xs")],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ => fail("expected InvalidGateway for ExclusiveSplit out=1")
  }
  match
    compile_err(
      @activity.Activity::new(
        "xsUncond",
        interactions=[mk_val_inter("s"), mk_val_inter("a"), mk_val_inter("b")],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::new("t1", source="xs", target="a"),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="xj"),
          @activity.Transfer::new("t4", source="b", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ => fail("expected InvalidGateway for ExclusiveSplit unconditional out")
  }
  match
    compile_err(
      @activity.Activity::new(
        "xsTwoDefaults",
        interactions=[mk_val_inter("s"), mk_val_inter("a"), mk_val_inter("b")],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::default_branch("t1", source="xs", target="a"),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="xj"),
          @activity.Transfer::new("t4", source="b", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ => fail("expected InvalidGateway for 2 DefaultBranch")
  }
  match
    compile_err(
      @activity.Activity::new(
        "xsDupEdge",
        interactions=[mk_val_inter("s")],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="xj",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ => fail("expected InvalidGateway for duplicate edge xs->xj")
  }

  // 4. ExclusiveJoin in < 2 & out > 1
  match
    compile_err(
      @activity.Activity::new(
        "xjIn1",
        interactions=[mk_val_inter("s"), mk_val_inter("e")],
        gateways=[@activity.Gateway::exclusive_join("xj")],
        transfers=[
          @activity.Transfer::new("t1", source="s", target="xj"),
          @activity.Transfer::new("t2", source="xj", target="e"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xj", ..)) => ()
    _ => fail("expected InvalidGateway for ExclusiveJoin in=1")
  }
  match
    compile_err(
      @activity.Activity::new(
        "xjOut2",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj1"),
          @activity.Gateway::exclusive_join("xj2"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="xj1"),
          @activity.Transfer::new("t4", source="b", target="xj1"),
          @activity.Transfer::new("t5", source="xj1", target="c"),
          @activity.Transfer::new("t6", source="xj1", target="d"),
          @activity.Transfer::new("t7", source="c", target="xj2"),
          @activity.Transfer::new("t8", source="d", target="xj2"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xj1", ..)) => ()
    _ => fail("expected InvalidGateway for ExclusiveJoin out=2")
  }

  // 5. ParallelSplit: in > 1, out < 2, non-Unconditional out, direct empty edge ps->pj
  match
    compile_err(
      @activity.Activity::new(
        "psIn2",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="ps"),
          @activity.Transfer::new("t4", source="b", target="ps"),
          @activity.Transfer::new("t5", source="ps", target="c"),
          @activity.Transfer::new("t6", source="ps", target="d"),
          @activity.Transfer::new("t7", source="c", target="pj"),
          @activity.Transfer::new("t8", source="d", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ => fail("expected InvalidGateway for ParallelSplit in=2")
  }
  match
    compile_err(
      @activity.Activity::new(
        "psOut1",
        interactions=[mk_val_inter("s"), mk_val_inter("a")],
        gateways=[@activity.Gateway::parallel_split("ps")],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::new("t1", source="ps", target="a"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ => fail("expected InvalidGateway for ParallelSplit out=1")
  }
  match
    compile_err(
      @activity.Activity::new(
        "psCondOut",
        interactions=[mk_val_inter("s"), mk_val_inter("a"), mk_val_inter("b")],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::conditional(
            "t1",
            source="ps",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::new("t2", source="ps", target="b"),
          @activity.Transfer::new("t3", source="a", target="pj"),
          @activity.Transfer::new("t4", source="b", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ => fail("expected InvalidGateway for ParallelSplit conditional out")
  }
  match
    compile_err(
      @activity.Activity::new(
        "psDirectEmpty",
        interactions=[mk_val_inter("s"), mk_val_inter("a")],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::new("t1", source="ps", target="a"),
          @activity.Transfer::new("t2", source="a", target="pj"),
          @activity.Transfer::new("t3", source="ps", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ => fail("expected InvalidGateway for direct ps->pj empty branch")
  }

  // 6. ParallelSplit SESE violations: missing ParallelJoin, mismatched joins, shared internal node,
  //    external penetration into region, external penetration into join, unpaired ParallelJoin,
  //    shared ParallelJoin, and incoming != outgoing count
  match
    compile_err(
      @activity.Activity::new(
        "psNoJoin",
        interactions=[mk_val_inter("s"), mk_val_inter("a"), mk_val_inter("b")],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::new("t1", source="ps", target="a"),
          @activity.Transfer::new("t2", source="ps", target="b"),
          @activity.Transfer::new("t3", source="a", target="xj"),
          @activity.Transfer::new("t4", source="b", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ =>
      fail("expected InvalidGateway for ParallelSplit closing at ExclusiveJoin")
  }
  match
    compile_err(
      @activity.Activity::new(
        "psDiffJoins",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::parallel_split("ps1"),
          @activity.Gateway::parallel_split("ps2"),
          @activity.Gateway::parallel_join("pj1"),
          @activity.Gateway::parallel_join("pj2"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps1"),
          @activity.Transfer::new("t1", source="ps1", target="a"),
          @activity.Transfer::new("t2", source="ps1", target="ps2"),
          @activity.Transfer::new("t3", source="ps2", target="b"),
          @activity.Transfer::new("t4", source="ps2", target="c"),
          @activity.Transfer::new("t5", source="a", target="pj1"),
          @activity.Transfer::new("t6", source="b", target="pj1"),
          @activity.Transfer::new("t7", source="c", target="pj2"),
          @activity.Transfer::new("t8", source="pj1", target="d"),
          @activity.Transfer::new("t9", source="d", target="pj2"),
          @activity.Transfer::new("t10", source="pj2", target="xj"),
          @activity.Transfer::new("t11", source="pj1", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(..)) => ()
    _ =>
      fail(
        "expected InvalidGateway for branches converging to different ParallelJoins",
      )
  }
  match
    compile_err(
      @activity.Activity::new(
        "psSharedInternal",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
        ],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::exclusive_join("xj"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::new("t1", source="ps", target="a"),
          @activity.Transfer::new("t2", source="ps", target="b"),
          @activity.Transfer::new("t3", source="ps", target="c"),
          @activity.Transfer::new("t4", source="a", target="xj"),
          @activity.Transfer::new("t5", source="b", target="xj"),
          @activity.Transfer::new("t6", source="xj", target="pj"),
          @activity.Transfer::new("t7", source="c", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ =>
      fail(
        "expected InvalidGateway for shared internal node before ParallelJoin",
      )
  }
  match
    compile_err(
      @activity.Activity::new(
        "psExternalRegionEntry",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("b"),
          mk_val_inter("done"),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::exclusive_join("xjIn"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="ps",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="xjIn"),
          @activity.Transfer::new("t3", source="ps", target="xjIn"),
          @activity.Transfer::new("t4", source="xjIn", target="pj"),
          @activity.Transfer::new("t5", source="ps", target="b"),
          @activity.Transfer::new("t6", source="b", target="pj"),
          @activity.Transfer::new("t7", source="pj", target="done"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="ps", ..)) => ()
    _ =>
      fail(
        "expected InvalidGateway for external penetration into parallel region",
      )
  }
  match
    compile_err(
      @activity.Activity::new(
        "psExternalJoinEntry",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("done"),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="ps",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="pj"),
          @activity.Transfer::new("t3", source="ps", target="a"),
          @activity.Transfer::new("t4", source="ps", target="b"),
          @activity.Transfer::new("t5", source="a", target="pj"),
          @activity.Transfer::new("t6", source="b", target="pj"),
          @activity.Transfer::new("t7", source="pj", target="done"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="pj", ..)) => ()
    _ => fail("expected InvalidGateway for external edge entering ParallelJoin")
  }
  match
    compile_err(
      @activity.Activity::new(
        "unpairedPj",
        interactions=[mk_val_inter("s"), mk_val_inter("a"), mk_val_inter("b")],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="a",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="b"),
          @activity.Transfer::new("t3", source="a", target="pj"),
          @activity.Transfer::new("t4", source="b", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="pj", ..)) => ()
    _ => fail("expected InvalidGateway for unpaired ParallelJoin")
  }
  match
    compile_err(
      @activity.Activity::new(
        "pjBranchCountMismatch",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c1"),
          mk_val_inter("c2"),
        ],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::new("t1", source="ps", target="a"),
          @activity.Transfer::new("t2", source="ps", target="b"),
          @activity.Transfer::new("t3", source="a", target="pj"),
          @activity.Transfer::new("t4", source="b", target="xs"),
          @activity.Transfer::conditional(
            "t5",
            source="xs",
            target="c1",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t6", source="xs", target="c2"),
          @activity.Transfer::new("t7", source="c1", target="pj"),
          @activity.Transfer::new("t8", source="c2", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="pj", ..)) => ()
    _ =>
      fail(
        "expected InvalidGateway for ParallelJoin incoming != split outgoing",
      )
  }
  match
    compile_err(
      @activity.Activity::new(
        "sharedPjTwoSplits",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::parallel_split("ps1"),
          @activity.Gateway::parallel_split("ps2"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="xs"),
          @activity.Transfer::conditional(
            "t1",
            source="xs",
            target="ps1",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t2", source="xs", target="ps2"),
          @activity.Transfer::new("t3", source="ps1", target="a"),
          @activity.Transfer::new("t4", source="ps1", target="b"),
          @activity.Transfer::new("t5", source="ps2", target="c"),
          @activity.Transfer::new("t6", source="ps2", target="d"),
          @activity.Transfer::new("t7", source="a", target="pj"),
          @activity.Transfer::new("t8", source="b", target="pj"),
          @activity.Transfer::new("t9", source="c", target="pj"),
          @activity.Transfer::new("t10", source="d", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(..)) => ()
    _ => fail("expected InvalidGateway for shared ParallelJoin")
  }

  // 6b. ParallelJoin invalid in-degree (< 2) & invalid out-degree (> 1)
  match
    compile_err(
      @activity.Activity::new(
        "pjIn1",
        interactions=[mk_val_inter("s"), mk_val_inter("e")],
        gateways=[@activity.Gateway::parallel_join("pj")],
        transfers=[
          @activity.Transfer::new("t1", source="s", target="pj"),
          @activity.Transfer::new("t2", source="pj", target="e"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="pj", ..)) => ()
    _ => fail("expected InvalidGateway for ParallelJoin in=1")
  }
  match
    compile_err(
      @activity.Activity::new(
        "pjOut2",
        interactions=[
          mk_val_inter("s"),
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::parallel_join("pj"),
          @activity.Gateway::exclusive_join("xj"),
        ],
        transfers=[
          @activity.Transfer::new("t0", source="s", target="ps"),
          @activity.Transfer::new("t1", source="ps", target="a"),
          @activity.Transfer::new("t2", source="ps", target="b"),
          @activity.Transfer::new("t3", source="a", target="pj"),
          @activity.Transfer::new("t4", source="b", target="pj"),
          @activity.Transfer::new("t5", source="pj", target="c"),
          @activity.Transfer::new("t6", source="pj", target="d"),
          @activity.Transfer::new("t7", source="c", target="xj"),
          @activity.Transfer::new("t8", source="d", target="xj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="pj", ..)) => ()
    _ => fail("expected InvalidGateway for ParallelJoin out=2")
  }

  // 7. Contextless ExclusiveSplit reachable from root entry via ParallelSplit,
  //    root Group -> ParallelSplit, or nested root ParallelSplit -> ParallelSplit -> ExclusiveSplit
  match
    compile_err(
      @activity.Activity::new(
        "rootNestedPsToXs",
        interactions=[
          mk_val_inter("a"),
          mk_val_inter("b"),
          mk_val_inter("c"),
          mk_val_inter("d"),
        ],
        gateways=[
          @activity.Gateway::parallel_split("ps1"),
          @activity.Gateway::parallel_split("ps2"),
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj"),
          @activity.Gateway::parallel_join("pj2"),
          @activity.Gateway::parallel_join("pj1"),
        ],
        transfers=[
          @activity.Transfer::new("t1", source="ps1", target="a"),
          @activity.Transfer::new("t2", source="ps1", target="ps2"),
          @activity.Transfer::new("t3", source="ps2", target="d"),
          @activity.Transfer::new("t4", source="ps2", target="xs"),
          @activity.Transfer::conditional(
            "t5",
            source="xs",
            target="b",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t6", source="xs", target="c"),
          @activity.Transfer::new("t7", source="b", target="xj"),
          @activity.Transfer::new("t8", source="c", target="xj"),
          @activity.Transfer::new("t9", source="d", target="pj2"),
          @activity.Transfer::new("t10", source="xj", target="pj2"),
          @activity.Transfer::new("t11", source="a", target="pj1"),
          @activity.Transfer::new("t12", source="pj2", target="pj1"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ =>
      fail(
        "expected InvalidGateway for nested root ParallelSplit -> ParallelSplit -> ExclusiveSplit",
      )
  }
  match
    compile_err(
      @activity.Activity::new(
        "rootPsToXs",
        interactions=[mk_val_inter("a"), mk_val_inter("b"), mk_val_inter("c")],
        gateways=[
          @activity.Gateway::parallel_split("ps"),
          @activity.Gateway::exclusive_split("xs"),
          @activity.Gateway::exclusive_join("xj"),
          @activity.Gateway::parallel_join("pj"),
        ],
        transfers=[
          @activity.Transfer::new("t1", source="ps", target="a"),
          @activity.Transfer::new("t2", source="ps", target="xs"),
          @activity.Transfer::conditional(
            "t3",
            source="xs",
            target="b",
            predicate=@core.BoolExp::True,
          ),
          @activity.Transfer::default_branch("t4", source="xs", target="c"),
          @activity.Transfer::new("t5", source="b", target="xj"),
          @activity.Transfer::new("t6", source="c", target="xj"),
          @activity.Transfer::new("t7", source="a", target="pj"),
          @activity.Transfer::new("t8", source="xj", target="pj"),
        ],
      ),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ =>
      fail("expected InvalidGateway for root ParallelSplit -> ExclusiveSplit")
  }
  match
    compile_err(
      @activity.Activity::new("rootGroupPsToXs", groups=[
        @activity.ActivityGroup::any("gRoot", [
          @activity.Activity::new(
            "subPs",
            interactions=[
              mk_val_inter("a"),
              mk_val_inter("b"),
              mk_val_inter("c"),
            ],
            gateways=[
              @activity.Gateway::parallel_split("ps"),
              @activity.Gateway::exclusive_split("xs"),
              @activity.Gateway::exclusive_join("xj"),
              @activity.Gateway::parallel_join("pj"),
            ],
            transfers=[
              @activity.Transfer::new("t1", source="ps", target="a"),
              @activity.Transfer::new("t2", source="ps", target="xs"),
              @activity.Transfer::conditional(
                "t3",
                source="xs",
                target="b",
                predicate=@core.BoolExp::True,
              ),
              @activity.Transfer::default_branch("t4", source="xs", target="c"),
              @activity.Transfer::new("t5", source="b", target="xj"),
              @activity.Transfer::new("t6", source="c", target="xj"),
              @activity.Transfer::new("t7", source="a", target="pj"),
              @activity.Transfer::new("t8", source="xj", target="pj"),
            ],
          ),
          @activity.Activity::new("subAlt", interactions=[mk_val_inter("d")]),
        ]),
      ]),
    ) {
    Some(@activity.ActivityError::InvalidGateway(gateway="xs", ..)) => ()
    _ =>
      fail(
        "expected InvalidGateway for root Group -> ParallelSplit -> ExclusiveSplit",
      )
  }
}
