"""Writes own.json: the acceptor's variants of cycle 53's whole. usage: python3 -I make_own.py <repo at 0ce7c06> <out>"""
import json, sys, pathlib
R, out = pathlib.Path(sys.argv[1]), sys.argv[2]
C="src/core/compile.mbt"; F="src/storage/filtered_views.mbt"; E="src/storage/er_storage.mbt"; D="src/migration/diff.mbt"; X="src/migration/recompute_executor.mbt"
OWN=["src/foreign_key_column_owner_test.mbt","src/declared_column_owner_test.mbt"]
HOST=["src/foreign_key_host_rows_test.mbt"]; TAKE=["src/migration/takeover_merged_input_wbtest.mbt"]
vs=[]
def v(name, killers, *edits): vs.append({"name":name,"edits":[{"file":f,"old":o,"new":n} for f,o,n in edits],"killers":killers})
v("w01 only one view is taken off a host",HOST,(F,"""  while self.schema.find_entity(host) is Some({ filtered: Some(view), .. }) {
    host = view.base_entity
  }""","""  if self.schema.find_entity(host) is Some({ filtered: Some(view), .. }) {
    host = view.base_entity
  }"""))
v("w02 a host that is one input is any row",HOST,(F,"""  if inputs.is_empty() {
    match_exp
  } else {
    MatchExp::And(""","""  if inputs.length() < 2 {
    match_exp
  } else {
    MatchExp::And("""))
v("w03 the hosts of a merged entity are any row",HOST,(F,"""  if inputs.is_empty() {
    match_exp
  } else {
    MatchExp::And(""","""  if inputs.length() != 1 {
    match_exp
  } else {
    MatchExp::And("""))
v("w04 the source of a new link is not checked",HOST,(E,"      if self.table_map.get_view(decl_rel.source) is Some(_) {","      if false && self.table_map.get_view(decl_rel.source) is Some(_) {"))
v("w05 the target of a new link is not checked",HOST,(E,"      if self.table_map.get_view(decl_rel.target) is Some(_) {","      if false && self.table_map.get_view(decl_rel.target) is Some(_) {"))
v("w06 a state machine and a process need not agree on the state",OWN,(C,"""    (Computation(RecordStateMachine(rsm)), ProcessState(ep)) if rsm.state_property ==
      column => {
      validate_external_process_state_coownership(ep, column, rsm)
      return
    }""","""    (Computation(RecordStateMachine(rsm)), ProcessState(_)) if rsm.state_property ==
      column => return"""))
v("w07 a state machine and the patches of a process need not agree",OWN,(C,"""      if rsm.state_property == column {
        validate_external_process_state_coownership(ep, column, rsm)
      }
      return""","""      ignore((rsm, ep))
      return"""))
v("w08 a state machine and a trigger need not agree",OWN,(C,"""      if rsm.state_property == column {
        validate_scheduled_trigger_state_coownership(st, column, rsm)
      }
      return""","""      ignore((rsm, st))
      return"""))
v("w09 any computation may share a co-owned column",OWN,(C,"    (Computation(RecordStateMachine(_)), ProcessCoOwned(_)) => return","    (Computation(_), ProcessCoOwned(_)) => return"))
v("w10 any computation may share the patch of a process",OWN,(C,"    (Computation(RecordStateMachine(_)), ProcessCoOwned(_)) => return","    (Computation(RecordStateMachine(_)), ProcessCoOwned(_)) => return\n    (Computation(_), ProcessPatch(_)) => return"))
v("w11 any computation may share the patch of a trigger",OWN,(C,"    (Computation(RecordStateMachine(_)), ProcessCoOwned(_)) => return","    (Computation(RecordStateMachine(_)), ProcessCoOwned(_)) => return\n    (Computation(_), TriggerPatch(_)) => return"))
v("w12 the fence of a process may be shared with the patch of another",OWN,(C,"    (ForeignKey(computed=false), ForeignKey(computed=false) | Fact) => return","    (ForeignKey(computed=false), ForeignKey(computed=false) | Fact) => return\n    (Fence, ProcessPatch(_) | ProcessCoOwned(_) | ProcessState(_)) => return"))
v("w13 the fence of a process may be shared with a trigger",OWN,(C,"    (ForeignKey(computed=false), ForeignKey(computed=false) | Fact) => return","    (ForeignKey(computed=false), ForeignKey(computed=false) | Fact) => return\n    (Fence, TriggerPatch(_)) => return"))
v("w14 a fence may be the foreign key of a relation",OWN,(C,"    (ForeignKey(computed=false), ForeignKey(computed=false) | Fact) => return","    (ForeignKey(computed=false), ForeignKey(computed=false) | Fact | Fence) => return"))
v("w15 a one to one is not a foreign key",OWN,(C,"    ManyToOne | OneToOne => Some((r.source, r.source_property))","    OneToOne => None\n    ManyToOne => Some((r.source, r.source_property))"))
v("w16 an input of a merged relation is taken for a foreign key",OWN,(C,"    in_merged_relation.contains(r.name) ||\n    r.properties.length() > 0","    (false && in_merged_relation.contains(r.name)) ||\n    r.properties.length() > 0"))
v("w17 a computed relation is compared as an ordinary one",OWN,(C,'      let computed = owner_map.contains("relation:" + r.name)','      let computed = false && owner_map.contains("relation:" + r.name)'))
v("w18 only the first owner of a column is compared",OWN,(C,"""    for first in owners {
      check_column_owners(record, column, first, owner)
    }""","""    for first in owners.iter().take(1) {
      check_column_owners(record, column, first, owner)
    }"""))
v("w19 the inputs of an inner merged entity are not opened",TAKE,(D,"""      if merged.get(next) is Some(inputs) {
        pending.append(inputs)""","""      if merged.get(next) is Some(inputs) {
        out.append(inputs)"""))
v("w20 merged relations are not looked at",TAKE,(D,"""  for r in manifest.relations {
    add(
      r.name,
      r.merged_json,""","""  for r in manifest.relations {
    add(
      r.name,
      None,"""))
v("w21 every table is taken for a shared one",TAKE,(D,"  if merged.keys().any(name => own_rows(name).contains(rows[0])) {\n    rows","  if true || merged.keys().any(name => own_rows(name).contains(rows[0])) {\n    rows"))
v("w22 the links of one input of a merged relation count as all",TAKE,(X,"""                  params.push(@driver.SqlValue::Text(mi.discriminator_value))
                  " WHERE " +""","""                  params.push(@driver.SqlValue::Text(mi.discriminator_value))
                  " WHERE 1 = 1 OR " +"""))
for x in vs:
    for e in x["edits"]:
        n=(R/e["file"]).read_text().count(e["old"])
        if n!=1: print("STALE",n,x["name"],e["file"])
json.dump({"files":[],"variants":vs},open(out,"w"),indent=1,ensure_ascii=False); print(len(vs))
