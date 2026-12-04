# Input: `tofu show -json <planfile>`. Use with `jq -r -f`. Only these action lists pass for a managed resource:
# ["no-op"], ["create"], ["update"]. Anything else exits 1 and prints "address: actions" lines to stderr: under
# "upgrade plan would delete or replace:" (delete, replace in either order, read, unknown) or, for every action list
# that contains forget (also create,forget), under "upgrade plan would forget (drop from state, keep the resource):".
# Data sources are ignored. Input that is not a plan (no planned_values) or an errored plan exits 1 with its own message.
# A missing resource_changes is an empty plan.
if (type == "object" and has("planned_values")) | not
then ("not a plan JSON (no planned_values)\n" | halt_error(1))
elif (.errored // false) != false
then ("the plan errored\n" | halt_error(1))
else
  [(.resource_changes // [])[] | select(.mode != "data") | {address, actions: .change.actions}] as $rc
  | [$rc[] | select(.actions as $a | any(["no-op"], ["create"], ["update"]; . == $a) | not)] as $bad
  | if ($bad | length) > 0
    then ([$bad[] | select(.actions | index("forget") | not)] as $del
          | [$bad[] | select(.actions | index("forget"))] as $fg
          | (if ($del | length) > 0 then ["upgrade plan would delete or replace:\n"] + ($del | map("\(.address): \(.actions | join(","))\n")) else [] end)
            + (if ($fg | length) > 0 then ["upgrade plan would forget (drop from state, keep the resource):\n"] + ($fg | map("\(.address): \(.actions | join(","))\n")) else [] end)
          | join("") | halt_error(1))
    else ([$rc[] | .actions | if . == ["create"] then "create" elif . == ["update"] then "update" else "no-op" end]
          | group_by(.) | map({(.[0]): length}) | add // {}) as $n
         | "upgrade plan: \($n.create // 0) to create, \($n.update // 0) to update, \($n["no-op"] // 0) unchanged, 0 to delete or replace"
    end
end
