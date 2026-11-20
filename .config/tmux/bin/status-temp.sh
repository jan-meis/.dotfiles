#!/bin/sh
# CPU temperature from lm_sensors (Intel "Package id 0", AMD Tctl/Tdie)
sensors 2>/dev/null | awk '
/^Package id 0:|^Tctl:|^Tdie:|^CPU:/ {
    if (match($0, /\+[0-9]+(\.[0-9]+)?/)) {
        t = substr($0, RSTART + 1, RLENGTH - 1)
        sub(/\..*/, "", t)
        print t "°C"
        found = 1
        exit
    }
}
END { if (!found) print "n/a" }
'
