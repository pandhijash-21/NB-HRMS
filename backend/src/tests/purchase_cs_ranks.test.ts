import assert from 'node:assert/strict';
import { computeComparisonRanks } from '../modules/erp-purchase/purchase-numbering';

// 5 distinct amounts → L1, L2, L3, L4, L5 (all tiers ranked, not capped at L3)
const ranks5 = computeComparisonRanks([
  { id: 'q5', finalAmount: 5000, createdAt: '2026-01-01T00:00:00Z' },
  { id: 'q1', finalAmount: 1000, createdAt: '2026-01-01T00:01:00Z' },
  { id: 'q3', finalAmount: 3000, createdAt: '2026-01-01T00:02:00Z' },
  { id: 'q4', finalAmount: 4000, createdAt: '2026-01-01T00:03:00Z' },
  { id: 'q2', finalAmount: 2000, createdAt: '2026-01-01T00:04:00Z' },
]);

assert.equal(ranks5.get('q1'), 'L1');
assert.equal(ranks5.get('q2'), 'L2');
assert.equal(ranks5.get('q3'), 'L3');
assert.equal(ranks5.get('q4'), 'L4');
assert.equal(ranks5.get('q5'), 'L5');

// Ties within tiers + L4
const ranksTies = computeComparisonRanks([
  { id: 'a', finalAmount: 1000, createdAt: '2026-01-01T00:00:00Z' },
  { id: 'b', finalAmount: 2000, createdAt: '2026-01-01T00:00:00Z' },
  { id: 'c', finalAmount: 2000, createdAt: '2026-01-01T00:01:00Z' },
  { id: 'd', finalAmount: 3000, createdAt: '2026-01-01T00:00:00Z' },
  { id: 'e', finalAmount: 4000, createdAt: '2026-01-01T00:00:00Z' },
]);

assert.equal(ranksTies.get('a'), 'L1');
assert.equal(ranksTies.get('b'), 'L2-A');
assert.equal(ranksTies.get('c'), 'L2-B');
assert.equal(ranksTies.get('d'), 'L3');
assert.equal(ranksTies.get('e'), 'L4');

console.log('purchase_cs_ranks.test.ts passed');
