// Version and sources in docs/apple/registros/fechamentos.md. This is a schedule,
// never evidence that the BCB actually published the expected closing bulletin.
const holidays = new Set([
  '01-01', '02-16', '02-17', '04-03', '04-21', '05-01', '06-04',
  '09-07', '10-12', '11-02', '11-15', '11-20', '12-25',
]);

// Called with an already validated ISO civil day. Outside the reviewed year
// require an exact observation. The New Year anchor is 2025-12-31.
export function ptaxCalendar(date: string) {
  if (!date.startsWith('2026-')) return { expected: date, version: null };
  const candidate = new Date(date + 'T00:00:00Z');
  while (candidate.getUTCDay() === 0 || candidate.getUTCDay() === 6 ||
         holidays.has(candidate.toISOString().slice(5, 10))) {
    candidate.setUTCDate(candidate.getUTCDate() - 1);
  }
  return { expected: candidate.toISOString().slice(0, 10), version: 'BR-2026-v1' };
}
