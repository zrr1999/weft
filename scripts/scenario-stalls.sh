# A scenario's main-thread stalls as scripts/scenario.sh judges them. `scenario_stalls` reads HitchMonitor's lines
# ("<time> stall <ms>", "<time> mark <label>", and scenario.sh's own "0 relaunch") and prints
# "<start-up> <longest> <over 50 ms> <over 16 ms> <freezes in the last process>". Start-up is the longest stall
# before the first command. The next three count from that command across launches. Weft's own marks
# (page-shown, load-end, swipe-…) don't start the count, so the tabs a relaunched Weft restores before the next
# command are its start-up. They counted against stalls50: a relaunch put 200–260 ms there every run.
# A relaunch starts over. Stalls after a snapshot command are the snapshot being drawn, not the app.
scenario_stalls() {
  awk '$2 == "relaunch" { started = 0; freezes = 0 }
    $2 == "mark" && $3 ~ /^weft:\/\// { started = 1 }
    $2 == "mark" { shooting = ($3 ~ /snapshot=/) }
    $2 == "stall" && $3 >= 250 { freezes++ }
    $2 == "stall" && shooting { next }
    $2 == "stall" && !started { if ($3 > l) l = $3 }
    $2 == "stall" && started { if ($3 > m) m = $3; if ($3 > 50) n++; if ($3 > 16) f++ }
    END { printf "%d %d %d %d %d\n", l, m, n, f, freezes }'
}
