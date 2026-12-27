/*-------------------------------------------------------------------------
 *
 * pg_enum.h
 *	  definition of the "enum" system catalog (pg_enum)
 *
 *
 * Portions Copyright (c) 1996-2026, PostgreSQL Global Development Group
 * Portions Copyright (c) 1994, Regents of the University of California
 *
 * src/include/catalog/pg_enum.h
 *
 * NOTES
 *	  The Catalog.pm module reads this file and derives schema
 *	  information.
 *
 *-------------------------------------------------------------------------
 */
#ifndef PG_ENUM_H
#define PG_ENUM_H

#include "catalog/genbki.h"
#include "catalog/pg_enum_d.h"	/* IWYU pragma: export */

#include "nodes/pg_list.h"

/* ----------------
 *		pg_enum definition.  cpp turns this into
 *		typedef struct FormData_pg_enum
 * ----------------
 */
BEGIN_CATALOG_STRUCT

CATALOG(pg_enum,3501,EnumRelationId)
{
	Oid			oid;			/* oid */
	Oid			enumtypid BKI_LOOKUP(pg_type);	/* OID of owning enum type */
	float4		enumsortorder;	/* sort position of this enum value */
	NameData	enumlabel;		/* text representation of enum value */
	char		enumstatus;		/* see ENUMSTATUS_xxx constants below */

#ifdef CATALOG_VARLEN			/* nullable fields start here */
	NameData	enumoldlabel BKI_FORCE_NULL;	/* label the value had before
												 * it was dropped, else NULL */
#endif
} FormData_pg_enum;

END_CATALOG_STRUCT

/* ----------------
 *		Form_pg_enum corresponds to a pointer to a tuple with
 *		the format of pg_enum relation.
 * ----------------
 */
typedef FormData_pg_enum *Form_pg_enum;

#ifdef EXPOSE_TO_CLIENT_CODE

/*
 * Symbolic values for enumstatus column
 *
 * A disabled value is not accepted as input anymore, but is otherwise fully
 * functional.  A dropped value must not be used by anything, but we have to
 * keep its pg_enum row as long as the type exists; see RemoveEnumValueById().
 */
#define		  ENUMSTATUS_ENABLED	'e'
#define		  ENUMSTATUS_DISABLED	'd'
#define		  ENUMSTATUS_DROPPED	'x'

#endif							/* EXPOSE_TO_CLIENT_CODE */

DECLARE_UNIQUE_INDEX_PKEY(pg_enum_oid_index, 3502, EnumOidIndexId, pg_enum, btree(oid oid_ops));
DECLARE_UNIQUE_INDEX(pg_enum_typid_label_index, 3503, EnumTypIdLabelIndexId, pg_enum, btree(enumtypid oid_ops, enumlabel name_ops));
DECLARE_UNIQUE_INDEX(pg_enum_typid_sortorder_index, 3534, EnumTypIdSortOrderIndexId, pg_enum, btree(enumtypid oid_ops, enumsortorder float4_ops));

MAKE_SYSCACHE(ENUMOID, pg_enum_oid_index, 8);
MAKE_SYSCACHE(ENUMTYPOIDNAME, pg_enum_typid_label_index, 8);

/*
 * prototypes for functions in pg_enum.c
 */
extern void EnumValuesCreate(Oid enumTypeOid, List *vals);
extern void EnumValuesDelete(Oid enumTypeOid);
extern void AddEnumLabel(Oid enumTypeOid, const char *newVal,
						 const char *neighbor, bool newValIsAfter,
						 bool skipIfExists);
extern void RenameEnumLabel(Oid enumTypeOid,
							const char *oldVal, const char *newVal);
extern void SetEnumLabelEnabled(Oid enumTypeOid, const char *label,
								bool enable);
extern Oid	get_enum_value_oid(Oid enumTypeOid, const char *label,
							   bool missing_ok);
extern void RemoveEnumValueById(Oid enumValueOid);
extern bool EnumValueIsDropped(Oid enumValueOid);
extern bool EnumUncommitted(Oid enum_id);
extern Size EstimateUncommittedEnumsSpace(void);
extern void SerializeUncommittedEnums(void *space, Size size);
extern void RestoreUncommittedEnums(void *space);
extern void AtEOXact_Enum(void);

#endif							/* PG_ENUM_H */
