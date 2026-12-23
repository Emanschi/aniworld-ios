#!/bin/sh
# Replaces xtool's `strip`: -x and -T together break the widget binary (xtool issue 497), so leave -T out.
# Only the symbol table gets a little bigger.
case " $* " in
  *" -x "*)
    n=$#
    while [ "$n" -gt 0 ]; do
      a=$1; shift; n=$((n - 1))
      [ "$a" = -T ] || set -- "$@" "$a"
    done ;;
esac
exec "${XTL_LOOPBACK_PATH}" _emulate "$0" "$@"
