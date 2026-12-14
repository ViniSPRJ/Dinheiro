import { historicalPTAX, validInterval } from '../services/historicalPTAX.js';
import type { RequestHandler } from 'express';
import { prisma } from '../utils/prisma.js';
import { brazilDay, CurrencyPair, currentPTAX } from '../services/displayCurrency.js';

export const quote: RequestHandler = async (_req, res) => {
  try {
    res.json({ status: 'success', data: await currentPTAX() });
  } catch {
    res.status(503).json({ status: 'error', message: 'PTAX indisponível' });
  }
};

// Shared cache contains only public rates, never account or session data.
const history = new Map<string, { until: number; result: ReturnType<typeof historicalPTAX> }>();
export const quoteHistory: RequestHandler = async (req, res) => {
  const { start, end = start } = req.params;
  if (!validInterval(start, end) || end > brazilDay() || Object.keys(req.query).length) {
    res.status(400).json({ status: 'error', message: 'Período PTAX inválido' });
    return;
  }
  const key = start + '/' + end;
  let entry = history.get(key);
  if (!entry || entry.until <= Date.now()) {
    history.delete(key);
    if (history.size >= 128) history.delete(history.keys().next().value!);
    entry = { until: Date.now() + 15 * 60_000, result: historicalPTAX(start, end) };
    history.set(key, entry);
  }
  try {
    const series = await entry.result;
    res.json({ status: 'success', data: {
      start, end, previous: series.find(point => point.date < start) ?? null,
      observations: series.filter(point => point.date >= start),
    } });
  } catch {
    if (history.get(key) === entry) history.delete(key);
    res.status(503).json({ status: 'error', message: 'PTAX indisponível' });
  }
};

// SQL DATE is a civil day. Keep the inclusion of pending entries from analytics;
// transfers never count as income or expenses. Each component fails independently.
export function currencyReport(count: 1 | 6): RequestHandler {
  return async (req, res, next) => {
    try {
      const userId = req.userId!;
      const today = brazilDay();
      const start = new Date(today.slice(0, 7) + '-01');
      const months = Array.from({ length: count }, (_, i) => ({
        month: new Date(Date.UTC(start.getUTCFullYear(), start.getUTCMonth() - count + i + 1, 1))
          .toISOString().slice(0, 7),
        income: new CurrencyPair(), expenses: new CurrencyPair(),
      }));
      const [accounts, rows] = await prisma.$transaction(async tx => Promise.all([
        tx.account.findMany({
          where: { userId },
          select: { id: true, currency: true, type: true, currentBalance: true,
            deletedAt: true, isArchived: true, isActive: true },
        }),
        tx.transaction.groupBy({
          by: ['date', 'type', 'accountId'],
          where: { userId, deletedAt: null, type: { in: ['INCOME', 'EXPENSE'] },
            date: { gte: new Date(months[0].month + '-01'), lte: new Date(today) } },
          _sum: { amount: true },
        }),
      ]), { isolationLevel: 'RepeatableRead' });
      const currencies = new Map(accounts.map(a => [a.id, a.currency]));
      for (const row of rows) {
        const m = months.find(x => x.month === row.date.toISOString().slice(0, 7))!;
        const target = row.type === 'INCOME' ? m.income : m.expenses;
        target.add(row.accountId ? currencies.get(row.accountId) : undefined, row._sum.amount!);
      }
      if (count === 6) {
        res.json({ status: 'success', data: { months } });
        return;
      }
      const netWorth = new CurrencyPair();
      for (const a of accounts) {
        if (a.isArchived || !a.isActive || a.deletedAt) continue;
        const debt = a.type === 'CREDIT_CARD' || a.type === 'LOAN';
        netWorth.add(a.currency, debt ? a.currentBalance.abs().negated() : a.currentBalance);
      }
      res.json({ status: 'success', data: { ...months[0], netWorth, today } });
    } catch (e) { next(e); }
  };
}
