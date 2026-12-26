/** Natural emp-id/code order: 2 before 10, blank codes last. */
export function compareEmployeeCodes(
  aCode: string | null | undefined,
  aId: number | null | undefined,
  bCode: string | null | undefined,
  bId: number | null | undefined,
) {
  const ac = (aCode ?? '').trim();
  const bc = (bCode ?? '').trim();
  if (!ac && !bc) return (aId ?? Number.MAX_SAFE_INTEGER) - (bId ?? Number.MAX_SAFE_INTEGER);
  if (!ac) return 1;
  if (!bc) return -1;
  const byCode = ac.localeCompare(bc, undefined, { numeric: true, sensitivity: 'base' });
  if (byCode !== 0) return byCode;
  return (aId ?? 0) - (bId ?? 0);
}
