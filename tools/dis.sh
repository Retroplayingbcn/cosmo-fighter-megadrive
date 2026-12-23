#!/bin/sh
# dis.sh <bin> <start_hex> <stop_hex>
m68k-linux-gnu-objdump -D -b binary -m m68k:68000 --start-address=$2 --stop-address=$3 "$1" | sed -n '/^ *[0-9a-f]*:/p'
