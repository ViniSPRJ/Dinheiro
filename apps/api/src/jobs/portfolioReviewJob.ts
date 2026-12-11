import cron from 'node-cron';
import { prisma } from '../utils/prisma.js';
import { logger } from '../utils/logger.js';
import { readLocalAdvisor } from '../services/portfolioHarness/advisor.js';
import { chooseFocus, loadProvider } from '../services/portfolioHarness/providers.js';
import { runReview } from '../services/portfolioHarness/runner.js';
import { reviewStore } from '../services/portfolioHarness/store.js';
import type { Snapshot } from '../services/portfolioHarness/valuation.js';

export const portfolioReviews = reviewStore(prisma);
// Hard off for production in M1 even if an environment flag is set.
export const isM1Enabled = () =>
  process.env.NODE_ENV !== 'production' && process.env.DINHEIRO_M1_ENABLED === 'true';

export async function enqueuePortfolioReview(userId: string, snapshotDate: Date) {
  if (!isM1Enabled()) return;
  const user = await prisma.user.findFirst({
    where: { id: userId, deletedAt: null },
    select: { currency: true, investments: {
      where: { deletedAt: null },
      select: { id: true, quantity: true, currentPrice: true, priceUpdatedAt: true, type: true,
        ticker: true, account: { select: { currency: true } } },
    } },
  });
  if (!user || !user.investments.length) return;
  const cutoff = new Date();
  const input: Snapshot = {
    asOf: cutoff.toISOString(), currency: user.currency,
    lines: user.investments.map(row => {
      // The current quote cache stores BRL quotes only. Cost and manual estimates never masquerade as market marks.
      const supported = user.currency === 'BRL' && (!row.account || row.account.currency === 'BRL') &&
        row.ticker && ['STOCK', 'FII', 'CRYPTO'].includes(row.type);
      const at = row.priceUpdatedAt?.toISOString();
      const fresh = row.priceUpdatedAt && +cutoff - +row.priceUpdatedAt <= 48 * 60 * 60 * 1000;
      return {
        id: row.id, kind: row.type, currency: row.account?.currency ?? user.currency,
        quantity: row.quantity?.toFixed() ?? '0',
        ...(supported && fresh && at && row.currentPrice ? { price: {
          value: row.currentPrice.toFixed(), availableAt: at, observedAt: at,
          source: row.type === 'CRYPTO' ? 'coingecko/cache/fetch-time' : 'brapi/cache/fetch-time',
        } } : {}),
      };
    }),
  };
  await portfolioReviews.enqueue(userId, snapshotDate, input);
}

export function registerPortfolioReviewJob() {
  if (!isM1Enabled()) return;
  let active = false;
  cron.schedule('* * * * *', async () => {
    if (active || !isM1Enabled()) return;
    active = true;
    try {
      const provider = loadProvider(process.env);
      for (const { id } of await portfolioReviews.due()) {
        try {
          await runReview(portfolioReviews, id,
            (valuation, reserve) => chooseFocus(valuation, provider, reserve),
            valuation => readLocalAdvisor(process.env.M1_LOCAL_ADVISOR_URL, valuation));
        } catch {
          logger.warn('Dinheiro M1: a revisão não foi concluída; aguarda expiração da concessão.');
        }
      }
    } catch {
      logger.warn('Dinheiro M1: fila temporariamente indisponível.');
    } finally { active = false; }
  });
}
