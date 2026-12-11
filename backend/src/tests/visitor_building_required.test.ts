import assert from 'node:assert/strict';

/** Mirrors visitorService.requireBuildingForInOut without DB/env. */
function requireBuildingForInOut(buildingId?: string | null, buildingName?: string | null) {
  const id = String(buildingId || '').trim();
  const name = String(buildingName || '').trim();
  if (id || (name && name !== '—')) return;
  throw new Error('Add a building before checking in/out');
}

console.log('--- Running visitor building-required tests ---');

assert.throws(
  () => requireBuildingForInOut(null, null),
  (e: any) => e instanceof Error && e.message === 'Add a building before checking in/out',
);
console.log('  ✓ rejects null building');

assert.throws(
  () => requireBuildingForInOut('', '—'),
  (e: any) => e instanceof Error && e.message === 'Add a building before checking in/out',
);
console.log('  ✓ rejects em-dash building name alone');

assert.doesNotThrow(() => requireBuildingForInOut('bldg-1', null));
console.log('  ✓ accepts buildingId');

assert.doesNotThrow(() => requireBuildingForInOut(null, 'HQ Tower'));
console.log('  ✓ accepts real buildingName');

console.log('All visitor building-required tests passed.');
