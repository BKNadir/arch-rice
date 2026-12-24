#!/bin/sh
# Starts the default GRUB entry without any text: no "Booting…", no "Loading Linux…", no text cursor.
# The entries under "Advanced options" keep their messages, to see what happens when something is wrong.
# Usage: quiet-grub.sh [/etc/grub.d/10_linux]   (safe to run again; run grub-mkconfig afterwards)
set -eu
file=${1:-/etc/grub.d/10_linux}
grep -q 'simple-arch: quiet' "$file" && exit 0
new=$(mktemp)
awk '
    # First thing in the entry: black text on black, then a clean screen.
    !done && /^  if \[ x\$type != xrecovery \] ; then$/ {
        print "  if [ \"x$type\" = xsimple ]; then   # simple-arch: quiet"
        print "      printf \"\\tset color_normal=black/black\\n\\tclear\\n\""
        print "  fi"
        done = 1
    }
    /^\techo\t'"'"'\$\(echo "\$message" \| grub_quote\)'"'"'$/ {
        print "$([ \"x$type\" = xsimple ] || printf \"\\techo\\t%s\" \"'"'"'$(echo \"$message\" | grub_quote)'"'"'\")"
        messages++
        next
    }
    { print }
    END { if (!done || messages != 2) exit 1 }
' "$file" > "$new" || { echo "quiet-grub: this version of $file is not known, left as it is" >&2; rm -f "$new"; exit 0; }
sh -n "$new"
cat "$new" > "$file"      # keeps the owner and the mode
rm -f "$new"
