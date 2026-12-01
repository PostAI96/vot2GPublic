/* SPDX-License-Identifier: GPL-3.0-or-later
 * Braille Screen Input core: what bsi_engine.c and bsi_ueb1.c share. Not part of the interface. */
#ifndef BSI_INTERNAL_H
#define BSI_INTERNAL_H

#include "../include/bsi.h"

/* bsi_engine.c */
void bsi__emit(bsi_engine *e, const bsi_event *ev);
void bsi__event(bsi_event *ev, bsi_event_type type, uint32_t t); /* a zeroed event of this type */

/* bsi_ueb1.c: the uncontracted English (UEB grade 1) translator */
void bsi__x_reset(bsi_translator *x);
void bsi__x_cell(bsi_engine *e, uint32_t t, uint8_t dots);
void bsi__x_space(bsi_engine *e, uint32_t t);
void bsi__x_new_line(bsi_engine *e, uint32_t t);
void bsi__x_return(bsi_engine *e, uint32_t t);
void bsi__x_delete(bsi_engine *e, uint32_t t);
void bsi__x_delete_word(bsi_engine *e, uint32_t t);
int bsi__x_untype(bsi_engine *e);

#endif
