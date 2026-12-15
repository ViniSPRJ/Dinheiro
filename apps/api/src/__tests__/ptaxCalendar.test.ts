import { createHash } from 'node:crypto';
import { expect, it } from 'vitest';
import { ptaxCalendar } from '../services/ptaxCalendar.js';

it.each([
  ['2026-01-01', '2025-12-31'], ['2026-02-17', '2026-02-13'],
  ['2026-02-18', '2026-02-18'], ['2026-04-05', '2026-04-02'],
  ['2026-06-04', '2026-06-03'], ['2026-11-22', '2026-11-19'],
  ['2026-12-27', '2026-12-24'], ['2026-12-31', '2026-12-31'],
])('requires the last scheduled bulletin for %s', (date, expected) => {
  expect(ptaxCalendar(date)).toEqual({ expected, version: 'BR-2026-v1' });
});

it('does not extrapolate publication rules outside the reviewed calendar', () => {
  expect(ptaxCalendar('2027-01-03')).toEqual({ expected: '2027-01-03', version: null });
});

// Frozen digest of observed BCB publication days, not generated from the calendar.
// See docs/apple/registros/fechamentos.md for source, cutoff and normalization.
it('matches every BCB publication day through 2026-12-11 including the previous year anchor', () => {
  const observed: string[] = [];
  for (let ms = Date.parse('2025-12-31'); ms <= Date.parse('2026-12-11'); ms += 86_400_000) {
    const date = new Date(ms).toISOString().slice(0, 10);
    const { expected } = ptaxCalendar(date);
    if (expected === date) observed.push(date);
    expect(expected).toBe(observed[observed.length - 1]);
  }
  expect(observed).toHaveLength(237);
  const hash = createHash('sha256').update(observed.join('\n') + '\n').digest('hex');
  expect(hash).toBe('c363c5c129ceedaad3e57c52f5ea32f74c8601cbbca0e34e16504e6a3e50f40e');
});

// Captured independently from SGS 1. Each line is the last published day
// through the requested civil day, including weekends. See fechamentos.md.
it('matches all 11507 civil days in the 1994–2025 archive', () => {
  const digest = createHash('sha256');
  const versions = new Set<string | null>();
  for (let ms = Date.parse('1994-07-01'); ms <= Date.parse('2025-12-31'); ms += 86_400_000) {
    const date = new Date(ms).toISOString().slice(0, 10);
    const { expected, version } = ptaxCalendar(date);
    versions.add(version);
    digest.update(expected + '\n');
  }
  expect([...versions]).toEqual(['BR-1994-2025-v1']);
  expect(digest.digest('hex')).toBe('8eca62b35eeebc6d074b89265ed6a16b782fdcaf743d451f1a9180dc2855fc9a');
});

it.each(['1996-01-11', '1996-04-10', '1997-08-28'])('does not backfill a gap in Olinda on %s', date => {
  expect(ptaxCalendar(date).expected).toBe(date);
});
