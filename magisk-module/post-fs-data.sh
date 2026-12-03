#!/system/bin/sh
# Load NetHunter modules in dependency order; skip silently if kernel doesn't match.
MODDIR=${0%/*}
LOG=$MODDIR/load.log
want="$(cat $MODDIR/kernel.release 2>/dev/null)"
have="$(uname -r)"
echo "== $(date) kernel=$have" > $LOG
if [ "$want" != "$have" ]; then
  echo "kernel mismatch (built for $want), not loading" >> $LOG; exit 0
fi
while read -r m; do
  case "$m" in ''|\#*) continue;; esac
  n=${m%.ko}; n=$(echo "$n" | tr - _)
  grep -q "^$n " /proc/modules && continue
  insmod "$MODDIR/lib/$m" >> $LOG 2>&1 && echo "ok   $m" >> $LOG || echo "FAIL $m" >> $LOG
done < $MODDIR/modules.load
