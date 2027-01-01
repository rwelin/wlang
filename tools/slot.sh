#!/bin/sh
# tools/slot.sh CMD ARGS...   runs CMD holding one job slot
# tools/slot.sh --lend        gives the slot of this job to the others
# tools/slot.sh --return      takes it back (waits for a free slot)
#
# The job slots are those of GNU make's jobserver: make -jN has N slots in
# all, for the recipes it starts and for what they run. They are found in
# MAKEFLAGS (--jobserver-auth=fifo:PATH, the default of GNU make 4.4).
# Without a jobserver (no make, make -j1, or an older make) CMD runs at
# once, and --lend and --return do nothing.
#
# The backend test suites share make's slots this way
# (compiler/tests/backend_tests.sh). A suite lends the slot of its recipe,
# builds each program under a slot, and takes its slot back at the end.
# So make -j4 runs at most 4 jobs in all, and a suite that is still running
# when the others have finished gets every slot.
#
# A slot held by a process that is killed is lost (make warns as it
# exits). A process that waits for a slot must not hold one, unless it has
# lent it, or every slot could end up waiting.
set -u
FIFO=
for w in ${MAKEFLAGS:-}; do
    case $w in --jobserver-auth=fifo:*) FIFO=${w#--jobserver-auth=fifo:} ;; esac
done
if [ -z "$FIFO" ] || [ ! -p "$FIFO" ]; then
    case ${1:-} in --lend|--return) exit 0 ;; esac
    exec "$@"
fi
# a slot is one byte in the fifo
take() { tok=$(dd bs=1 count=1 < "$FIFO" 2> /dev/null); }
put()  { printf '%s' "${tok:-+}" > "$FIFO"; }
case ${1:-} in
--lend)   tok=+; put; exit 0 ;;
--return) take; exit 0 ;;
esac
take
"$@"
status=$?
put
exit $status
