import { describe, expect, it, vi } from 'vitest';
import { Prisma } from '@prisma/client';
import { brazilDay, CurrencyPair, fetchPTAX } from '../services/displayCurrency.js';

describe('currency display', () => {
  it('uses São Paulo civil time for the cutoff', () => {
    expect(brazilDay(new Date('2026-02-01T02:59:59Z'))).toBe('2026-01-31');
  });
  it('keeps native totals separate without floating point', () => {
    const pair = new CurrencyPair();
    pair.add('BRL', new Prisma.Decimal('100.11'));
    pair.add('BRL', new Prisma.Decimal('-0.11'));
    pair.add('USD', new Prisma.Decimal(20));
    expect(pair.toJSON()).toEqual({ BRL: '100.00', USD: '20.00' });
    pair.add(undefined, new Prisma.Decimal(1));
    expect(pair.toJSON()).toBeNull();
  });
  it('selects the latest closing sale, ignoring future observations', async () => {
    const request = vi.fn(async () => Response.json({ value: [
      { dataHoraCotacao: '2026-01-10 13:00:00', cotacaoVenda: 9 },
      { dataHoraCotacao: '2026-01-08 13:00:00', cotacaoCompra: 4.8, cotacaoVenda: 5.0123 },
      { dataHoraCotacao: '2026-01-07 13:00:00', cotacaoVenda: 4 },
    ] }));
    expect(await fetchPTAX('2026-01-09', request)).toEqual({ rate: '5.0123', date: '2026-01-08' });
    expect(request).toHaveBeenCalledWith(expect.stringContaining('@dataInicial=%2701-02-2026%27'),
      expect.objectContaining({ redirect: 'error' }));
  });
  it.each([['2026-01-01',5], ['2026-01-08',0], ['2026-01-08',-1]])('rejects unavailable quotes %s %s', async (date, rate) => {
    await expect(fetchPTAX('2026-01-09', async () => Response.json({ value: [
      { dataHoraCotacao: date + ' 13:00:00', cotacaoVenda: rate },
    ] }))).rejects.toThrow();
  });
});
