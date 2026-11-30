///|
pub(all) struct Voter {
  id : String
  weight : Int32
}

///|
pub(all) struct PolicySpec {
  id : String
  voters : Array[Voter]
  threshold : Int32
}

///|
pub(all) struct Outage {
  id : String
  unavailable : Array[String]
}

///|
pub(all) struct MigrationStage {
  id : String
  active : Array[String]
  outages : Array[Outage]
}

///|
pub(all) struct PolicyConflict {
  left_policy : String
  right_policy : String
  left_witness : Array[String]
  right_witness : Array[String]
}

///|
pub(all) struct PolicyCapacity {
  policy : String
  remaining : Int32
  threshold : Int32
  shortfall : Int32
}

///|
pub(all) struct OutageReport {
  scenario : String
  capacities : Array[PolicyCapacity]
}

///|
pub(all) struct StageReport {
  stage : String
  conflicts : Array[PolicyConflict]
  outages : Array[OutageReport]
}

///|
pub(all) struct MigrationReport {
  first_failed_stage : String?
  stages : Array[StageReport]
  pair_checks : Int32
  work_steps : Int32
}

///|
priv struct IndexedPolicy {
  id : String
  voters : Array[Voter]
  weights : Map[String, Int32]
  threshold : Int32
  total : Int32
}

///|
fn take_unique(
  names : Map[String, Bool],
  name : String,
  kind : String,
) -> Unit raise QuorumError {
  if !valid_id(name) || names.contains(name) {
    raise QuorumError(
      "invalid_input",
      "invalid or duplicate " + kind + " id: " + name,
    )
  }
  names[name] = true
}

///|
fn index_policy(spec : PolicySpec) -> IndexedPolicy raise QuorumError {
  if spec.voters.length() < 1 || spec.voters.length() > 32 {
    raise QuorumError("limit_exceeded", "require 1..32 voters per policy")
  }
  let weights : Map[String, Int32] = Map([])
  let mut total = 0
  for voter in spec.voters {
    if !valid_id(voter.id) || weights.contains(voter.id) {
      raise QuorumError(
        "invalid_input",
        "invalid or duplicate voter id: " + voter.id,
      )
    }
    if voter.weight < 1 || voter.weight > 1000 {
      raise QuorumError("invalid_input", "voter weights must be in 1..1000")
    }
    weights[voter.id] = voter.weight
    total += voter.weight
  }
  if total > 4096 {
    raise QuorumError("limit_exceeded", "policy total weight exceeds 4096")
  }
  if spec.threshold < 1 || spec.threshold > total {
    raise QuorumError(
      "invalid_input", "threshold must be 1..total policy weight",
    )
  }
  {
    id: spec.id,
    voters: spec.voters,
    weights,
    threshold: spec.threshold,
    total,
  }
}

///|
fn policy_comparison(
  left : IndexedPolicy,
  right : IndexedPolicy,
) -> Pair raise QuorumError {
  let members : Array[Member] = left.voters.map(v => {
    id: v.id,
    left_weight: v.weight,
    right_weight: right.weights.get(v.id).unwrap_or(0),
  })
  for voter in right.voters {
    if !left.weights.contains(voter.id) {
      members.push({ id: voter.id, left_weight: 0, right_weight: voter.weight, })
    }
  }
  pair(members, left.threshold, right.threshold)
}

///|
priv struct IndexedStage {
  active : Array[Int32]
  outage_masks : Array[UInt32]
}

///|
fn validate_stages(
  stages : Array[MigrationStage],
  policy_ids : Map[String, Int32],
  voters : Map[String, Int32],
) -> Array[IndexedStage] raise QuorumError {
  let stage_ids : Map[String, Bool] = Map([])
  stages.map(stage => {
    take_unique(stage_ids, stage.id, "stage")
    if stage.active.length() < 1 || stage.active.length() > 8 {
      raise QuorumError(
        "limit_exceeded", "require 1..8 active policies per stage",
      )
    }
    if stage.outages.length() > 8 {
      raise QuorumError("limit_exceeded", "at most 8 outage cases per stage")
    }
    // Policy indices fit in eight bits, and every indexed id is already valid.
    let mut active_mask = 0U
    let active = stage.active.map(id => {
      guard policy_ids.get(id) is Some(index) else {
        let message = if valid_id(id) {
          "unknown active policy: "
        } else {
          "invalid or duplicate active policy id: "
        }
        raise QuorumError("invalid_input", message + id)
      }
      let bit = 1U << index
      if (active_mask & bit) != 0U {
        raise QuorumError(
          "invalid_input",
          "invalid or duplicate active policy id: " + id,
        )
      }
      active_mask = active_mask | bit
      index
    })
    let outage_ids : Map[String, Bool] = Map([])
    let outage_masks = stage.outages.map(outage => {
      take_unique(outage_ids, outage.id, "outage")
      if outage.unavailable.length() > 32 {
        raise QuorumError("limit_exceeded", "at most 32 unavailable voter ids")
      }
      let mut mask = 0U
      for id in outage.unavailable {
        if voters.get(id) is Some(slot) {
          let bit = 1U << slot
          if (mask & bit) == 0U {
            mask = mask | bit
            continue
          }
        } else if valid_id(id) {
          raise QuorumError("invalid_input", "unknown unavailable voter: " + id)
        }
        raise QuorumError(
          "invalid_input",
          "invalid or duplicate unavailable voter id: " + id,
        )
      }
      mask
    })
    { active, outage_masks, }
  })
}

///|
/// Check explicit coexistence stages in order. Includes each active policy's
/// self-intersection. Outages affect capacity; intersections use full membership.
pub fn check_migration(
  specs : Array[PolicySpec],
  stages : Array[MigrationStage],
  max_steps~ : Int32 = 1000000,
) -> MigrationReport raise QuorumError {
  if specs.length() < 1 ||
    specs.length() > 8 ||
    stages.length() < 1 ||
    stages.length() > 16 {
    raise QuorumError(
      "limit_exceeded", "require 1..8 policies and 1..16 stages",
    )
  }
  if max_steps < 1 || max_steps > 2000000 {
    raise QuorumError("invalid_input", "max_steps must be 1..2000000")
  }
  let policy_names : Map[String, Bool] = Map([])
  let policy_ids : Map[String, Int32] = Map([])
  let voters : Map[String, Int32] = Map([])
  let policies = specs.mapi((index, spec) => {
    take_unique(policy_names, spec.id, "policy")
    policy_ids[spec.id] = index
    let policy = index_policy(spec)
    for voter in policy.voters {
      if !voters.contains(voter.id) {
        voters[voter.id] = voters.length()
      }
    }
    if voters.length() > 32 {
      raise QuorumError(
        "limit_exceeded", "at most 32 distinct voters across policies",
      )
    }
    policy
  })
  let active_by_stage = validate_stages(stages, policy_ids, voters)
  let policy_count = policies.length()
  let cache : Array[PolicyConflict??] = Array::make(
    policy_count * policy_count,
    None,
  )
  let mut pair_checks = 0
  let capacity_cache : Map[UInt32, Array[PolicyCapacity?]] = Map([])
  let mut first_failed = None
  let mut steps = 0
  let reports = stages.mapi((stage_index, stage) => {
    let indexed = active_by_stage[stage_index]
    let active = indexed.active
    let conflicts : Array[PolicyConflict] = []
    for i = 0; i < active.length(); i = i + 1 {
      for j = i; j < active.length(); j = j + 1 {
        let a = active[i]
        let b = active[j]
        let (left, right) = if a <= b { (a, b) } else { (b, a) }
        let key = left * policy_count + right
        let conflict = match cache[key] {
          Some(saved) => saved
          None => {
            let policy = policies[left]
            let comparison = if left == right &&
              policy.threshold * 2 > policy.total {
              None
            } else {
              Some(policy_comparison(policy, policies[right]))
            }
            let member_count = match comparison {
              Some(pair) => pair.validated_members.length()
              None => policy.voters.length()
            }
            let cost = member_count * (policy.threshold + 1)
            if cost > max_steps - steps {
              raise QuorumError(
                "limit_exceeded", "migration work budget exhausted; no migration conclusion",
              )
            }
            let result = match comparison {
              Some(pair) => check_intersection(pair, max_steps=cost)
              // Two disjoint quorums in one policy cannot exceed its total weight.
              None => Intersecting
            }
            steps += cost
            let stored = match result {
              Intersecting => None
              Disjoint(l, r) =>
                Some({
                  left_policy: policies[left].id,
                  right_policy: policies[right].id,
                  left_witness: l.filter(id => {
                    policies[left].weights.contains(id)
                  }),
                  right_witness: r.filter(id => {
                    policies[right].weights.contains(id)
                  }),
                })
            }
            cache[key] = Some(stored)
            pair_checks += 1
            stored
          }
        }
        if conflict is Some(saved) {
          conflicts.push({
            ..saved,
            left_witness: saved.left_witness.copy(),
            right_witness: saved.right_witness.copy(),
          })
        }
      }
    }
    let mut failed = !conflicts.is_empty()
    let outages = stage.outages.mapi((outage_index, outage) => {
      let mask = indexed.outage_masks[outage_index]
      let cached = match capacity_cache.get(mask) {
        Some(saved) => saved
        None => {
          let empty = Array::make(policies.length(), None)
          capacity_cache[mask] = empty
          empty
        }
      }
      let capacities = active.map(index => {
        let capacity = match cached[index] {
          Some(saved) => saved
          None => {
            let p = policies[index]
            let mut remaining = p.total
            for id in outage.unavailable {
              remaining -= p.weights.get(id).unwrap_or(0)
            }
            let value : PolicyCapacity = {
              policy: p.id,
              remaining,
              threshold: p.threshold,
              shortfall: (p.threshold - remaining).max(0),
            }
            cached[index] = Some(value)
            value
          }
        }
        if capacity.shortfall > 0 {
          failed = true
        }
        capacity
      })
      { scenario: outage.id, capacities, }
    })
    if failed && first_failed is None {
      first_failed = Some(stage.id)
    }
    { stage: stage.id, conflicts, outages, }
  })
  {
    first_failed_stage: first_failed,
    stages: reports,
    pair_checks,
    work_steps: steps,
  }
}
