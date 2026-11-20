#!/bin/sh
# Used / total space on / in GB
df -BG --output=used,size / | awk 'NR==2 { print "Used " $1 "/" $2 }'
