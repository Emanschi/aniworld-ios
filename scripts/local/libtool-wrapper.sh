#!/bin/sh
# Replaces xtool's `llvm-lib`: Apple's libtool accepts an empty file list (a package product without own
# objects, the real ones come from @args.resp), LLVM's stops with an error. Leave the empty list out.
# In release builds xtool also puts the library in "UninstalledProducts" without the link in "Products" where
# the app looks for it: add it.
n=$#; out=; products=
while [ "$n" -gt 0 ]; do
  a=$1; shift; n=$((n - 1))
  case "$a" in -L*/DerivedData/Products/*) products=${a#-L};; esac
  [ "$a" = -o ] && out=$1
  if [ "$a" = -filelist ] && [ "$n" -gt 0 ]; then
    list=$1; shift; n=$((n - 1))
    [ -s "${list%%,*}" ] && set -- "$@" -filelist "$list"
  else
    set -- "$@" "$a"
  fi
done
"$(dirname "$0")/llvm" libtool-darwin "$@" || exit $?
case "$out" in */UninstalledProducts/*) [ -n "$products" ] && ln -sf "$out" "$products/" ;; esac
exit 0
