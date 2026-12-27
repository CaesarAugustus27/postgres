/*-------------------------------------------------------------------------
 *
 * enum.h
 *	  Support for examining values of enum types.
 *
 * Portions Copyright (c) 1996-2026, PostgreSQL Global Development Group
 * Portions Copyright (c) 1994, Regents of the University of California
 *
 * src/include/utils/enum.h
 *
 *-------------------------------------------------------------------------
 */
#ifndef ENUM_H
#define ENUM_H

#include "nodes/pg_list.h"

/*
 * Callback for enum_value_walker.  Return true to end the walk early.
 */
typedef bool (*enum_value_callback) (Oid enumtypoid, Oid enumval,
									 void *context);

extern List *get_contained_enum_types(Oid typid);
extern bool enum_value_walker(Datum value, Oid typid,
							  enum_value_callback callback, void *context);

#endif							/* ENUM_H */
