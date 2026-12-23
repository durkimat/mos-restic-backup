# mrb-after-boot.jq - nothing from before the NAS started can still be running. A power cut or restart skips the
# clean-up, so the record would say "running" until the next run of the same kind. $boot: start time, seconds since 1970.
def epoch: . as $s | ($s[0:19] + "Z" | fromdateiso8601)
  - (if ($s[19:] | test("^[+-][0-9]{2}:[0-9]{2}$")) then ($s[19:20] + "1" | tonumber) * (($s[20:22] | tonumber) * 3600 + ($s[23:25] | tonumber) * 60) else 0 end);
def before: type == "string" and ((try epoch catch null) as $e | $e != null and $e < $boot);
(if (.backup.running.started? | before) then del(.backup.running) else . end)
| (if (.updates.run.at? | before) then del(.updates.run) else . end)
| (if .jobs then .jobs |= with_entries(select(.value.started | before | not)) else . end)
| (if .actions then .actions |= with_entries(if .value.state == "running" and (.value.finished | before)
      then .value += {state: "failed", message: "Interrupted by a restart of the NAS."} else . end) else . end)
