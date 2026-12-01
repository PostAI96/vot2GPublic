/* SPDX-License-Identifier: GPL-3.0-or-later
 * VOT2G: the Braille Screen Input core's bsi/src/bsi_engine.c, built into vot with
 * VOT2G_BRAILLE_SCREEN_INPUT=1 (scripts/m5/build_vot.sh adds -I for bsi/src and bsi/include).
 * Every function of the core is hidden, so vot exports nothing new (scripts/m5/check_vot.sh holds its
 * exports to the 3GS vot's); the core itself stays as it is, portable and its own library. */
#pragma GCC visibility push(hidden)
#include "bsi_engine.c"
#pragma GCC visibility pop
