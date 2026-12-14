import { describe, expect, it, vi } from 'vitest';
import { historicalPTAX } from '../services/historicalPTAX.js';

const rows = (...items: Array<[string, number]>) =>
  Response.json({ value: items.map(([at, rate]) => ({ tipoBoletim: 'Fechamento', dataHoraCotacao: at, cotacaoVenda: rate })) });

describe('historical PTAX', () => {
  it('returns the observed series ascending with one anchor before start', async () => {
    const request = vi.fn(async () => rows(
      ['2025-12-30 13:00:00', 5.1],
      ['2025-12-31 17:00:00', 5.25], // closing of the anchor day
      ['2026-01-02 17:30:00', 5.35],
      ['2026-01-06 17:00:00', 5.4],
    ));
    expect(await historicalPTAX('2026-01-05', '2026-01-08', request)).toEqual([
      { date: '2026-01-02', rate: '5.35' },
      { date: '2026-01-06', rate: '5.4' },
    ]);
    expect(request).toHaveBeenCalledWith(
      expect.stringContaining('@dataInicial=%2712-29-2025%27'),
      expect.objectContaining({ redirect: 'error' }));
  });

  it('excludes intraday and interbank quotes when the close is not yet published', async () => {
    const request = vi.fn(async () => Response.json({ value: [
      { tipoBoletim: 'Fechamento', dataHoraCotacao: '2026-01-05 17:00:00.0', cotacaoVenda: 5.25 },
      ...['Abertura', 'Intermediário', 'Fechamento Interbancário'].map(tipoBoletim =>
        ({ tipoBoletim, dataHoraCotacao: '2026-01-06 12:00:00.001', cotacaoVenda: 6 })),
    ] }));
    expect(await historicalPTAX('2026-01-06', '2026-01-06', request))
      .toEqual([{ date: '2026-01-05', rate: '5.25' }]);
    expect(request).toHaveBeenCalledWith(expect.stringContaining('@moeda=%27USD%27'), expect.anything());
  });

  it('never fills gaps nor assumes holidays', async () => {
    const request = vi.fn(async () => rows(
      ['2025-12-31 17:00:00', 5.2],
      ['2026-01-05 17:00:00', 5.3],
      ['2026-01-08 17:00:00', 5.4], // 01-06 and 01-07 absent (holiday)
    ));
    expect(await historicalPTAX('2026-01-05', '2026-01-08', request)).toEqual([
      { date: '2025-12-31', rate: '5.2' },
      { date: '2026-01-05', rate: '5.3' },
      { date: '2026-01-08', rate: '5.4' },
    ]);
  });

  it('keeps at most the last observation before start and ignores rows beyond end', async () => {
    const request = vi.fn(async () => rows(
      ['2025-12-28 17:00:00', 5.0],
      ['2025-12-31 17:00:00', 5.2],
      ['2026-01-09 17:00:00', 9.9], // outside the interval
    ));
    expect(await historicalPTAX('2026-01-05', '2026-01-08', request)).toEqual([
      { date: '2025-12-31', rate: '5.2' },
    ]);
  });

  it.each([
    ['2026-01-40', '2026-01-05'], ['2026-02-30', '2026-02-30'], ['2026/01/05', '2026-01-08'],
  ])('rejects invalid ISO dates %s %s', async (start, end) => {
    await expect(historicalPTAX(start, end, vi.fn())).rejects.toThrow();
  });

  it('rejects intervals longer than 31 days', async () => {
    await expect(historicalPTAX('2026-01-01', '2026-02-01', vi.fn())).rejects.toThrow();
  });

  it('rejects conflicting duplicate observations', async () => {
    const request = vi.fn(async () => rows(
      ['2026-01-05 17:00:00', 5.3],
      ['2026-01-05 17:00:00.000', 5.4],
    ));
    await expect(historicalPTAX('2026-01-05', '2026-01-08', request)).rejects.toThrow();
  });

  it('rejects incomplete pagination and bad payloads', async () => {
    const paginated = vi.fn(async () =>
      Response.json({ value: [{ tipoBoletim: 'Fechamento', dataHoraCotacao: '2026-01-05 17:00:00', cotacaoVenda: 5.3 }], '@odata.nextLink': '?skip=100' }));
    await expect(historicalPTAX('2026-01-05', '2026-01-08', paginated)).rejects.toThrow();

    const undercounted = vi.fn(async () =>
      Response.json({ value: [{ tipoBoletim: 'Fechamento', dataHoraCotacao: '2026-01-05 17:00:00', cotacaoVenda: 5.3 }], '@odata.count': 2 }));
    await expect(historicalPTAX('2026-01-05', '2026-01-08', undercounted)).rejects.toThrow();

    const notJson = vi.fn(async () => Response.json({ value: [{ tipoBoletim: 'Fechamento', dataHoraCotacao: '2026-01-05 17:00', cotacaoVenda: 5.3 }] }));
    await expect(historicalPTAX('2026-01-05', '2026-01-08', notJson)).rejects.toThrow();

    const zeroRate = vi.fn(async () => Response.json({ value: [{ tipoBoletim: 'Fechamento', dataHoraCotacao: '2026-01-05 17:00:00', cotacaoVenda: 0 }] }));
    await expect(historicalPTAX('2026-01-05', '2026-01-08', zeroRate)).rejects.toThrow();

    const failure = vi.fn(async () => Response.json({}, { status: 503 }));
    await expect(historicalPTAX('2026-01-05', '2026-01-08', failure)).rejects.toThrow('PTAX unavailable');
  });
});
