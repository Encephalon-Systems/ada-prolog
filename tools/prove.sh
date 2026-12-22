#!/bin/sh
# Proves the SPARK units with gnatprove (from Alire: `alr get gnatprove`,
# or a release of https://github.com/alire-project/GNAT-FSF-builds).
# Every check must be proved; gnatprove exits non-zero otherwise.
cd "$(dirname "$0")/.." || exit 1
exec gnatprove -P ada_prolog.gpr --level=4 -j0 --checks-as-errors=on \
  -u prolog-text.adb -u prolog-int_ops.adb -u prolog-lexical.adb \
  -u prolog-op_tables.adb -u prolog-float_layout.adb -u prolog-atom_tables.adb \
  -u prolog-mark_bits.adb "$@"
