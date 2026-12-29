#!/bin/sh
# Prefer lm_sensors (Intel "Package id 0", AMD Tctl/Tdie).
temp=$(sensors 2>/dev/null | awk '
/^Package id 0:|^Tctl:|^Tdie:|^CPU:/ {
    if (match($0, /\+[0-9]+(\.[0-9]+)?/)) {
        t = substr($0, RSTART + 1, RLENGTH - 1)
        sub(/\..*/, "", t)
        print t "°C"
        exit
    }
}
')

# Fall back to macmon on Apple Silicon when Linux sensors give no reading.
if [ -z "$temp" ] && command -v macmon >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
    temp=$(macmon pipe -s 1 -i 100 2>/dev/null | jq -er '
        .temp.cpu_temp_avg
        | select(type == "number" and . > 0)
        | floor
        | "\(.)°C"
    ' 2>/dev/null)
fi

printf '%s\n' "${temp:-n/a}"
