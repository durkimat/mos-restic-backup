# mrb-disks.jq - every disk for the Home picture: which pool it is in and how it is doing.
# Input: lsblk -J. $smart: readiness SMART list. $pools: MOS pools.json. $bt: btrfs pools
# [{name,profile,missing,errors:[{path,n}]}]. $free: {pool: percent free}.
def names: [.. | objects | .name? // empty];
def uuids: [.. | objects | .uuid? // empty];
def kind: if .tran == "nvme" then "nvme" elif (.rota == true or .rota == "1") then "hdd" else "ssd" end;
def ids($p; $k): [($p[$k] // [])[].id // empty];
([.blockdevices[]? | select(.type == "disk" and ((.size // 0) | tonumber) > 0)]) as $disks
| ($pools | if type == "array" then . else [] end) as $cfg
# pools MOS knows, plus any mounted btrfs pool it does not list
| ($cfg + [$bt[] | . as $b | select([$cfg[].name] | index($b.name) | not) | {name: $b.name, type: "btrfs"}]) as $all
| ([$disks[] | . as $d | ($d | uuids) as $u | ($d | names) as $n | ("/dev/" + $d.name) as $dev
    | ([$all[] | . as $p
         | if (ids($p; "parity_devices") - (ids($p; "parity_devices") - $u)) != [] then {pool: $p.name, role: "parity"}
           elif (ids($p; "data_devices") - (ids($p; "data_devices") - $u)) != [] then {pool: $p.name, role: "data"}
           elif any($bt[]; .name == $p.name and any(.errors[]; (.path | ltrimstr("/dev/") | ltrimstr("mapper/")) as $x | $n | index($x))) then {pool: $p.name, role: "data"}
           else empty end] | first) as $m
    | select($m != null or ($d.tran != "usb"))            # the boot flashes and card readers are not data disks
    | ([$bt[].errors[] | select((.path | ltrimstr("/dev/") | ltrimstr("mapper/")) as $x | $n | index($x)) | .n] | add // 0) as $err
    | (first($smart[] | select(.dev == $dev)) // null) as $s
    | ($d | kind) as $k
    | ($s != null and $s.temp_c != null and $s.temp_c >= (if $k == "hdd" then 50 else 70 end)) as $hot
    | ($s != null and ($s.wear_percent // 0) >= 80) as $worn
    | { dev: $dev, model: ($d.model // "" | sub(" +$"; "")), serial: ($d.serial // ""), size_bytes: ($d.size | tonumber), kind: $k,
        pool: ($m.pool // ""), role: ($m.role // ""), errors: $err, temp_c: ($s.temp_c // null), wear_percent: ($s.wear_percent // null),
        level: (if ($s.failed // false) or $err > 0 then "bad" elif $s == null then "unknown" elif ($s.ok | not) or $hot or $worn then "warn" else "ok" end),
        problem: ([ (if $err > 0 then "\($err) read or write errors" else empty end), ($s.problem // "" | select(. != "")),
                    (if $hot then "running hot (\($s.temp_c) °C)" else empty end), (if $worn then "\($s.wear_percent)% of its write life used" else empty end) ] | join("; ")) } ]) as $list
| { all: $list,
    groups: [$all[] | . as $p | (first($bt[] | select(.name == $p.name)) // null) as $b
      | ([$list[] | select(.pool == $p.name)] | length) as $found
      | (((($p.data_devices // []) + ($p.parity_devices // [])) | length)) as $slots
      | { name: $p.name, type: ($p.type // "btrfs"), profile: ($b.profile // $p.config.raid_level // ""),
          missing: ([($b.missing // 0), ($slots - $found)] | max), free_percent: ($free[$p.name] // null), warn_percent: ($p.config.usage_alert.warning // 70), alert_percent: ($p.config.usage_alert.alert // 90) } ] }
