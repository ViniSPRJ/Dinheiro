import { randomUUID } from 'node:crypto';
import { Prisma, type PrismaClient } from '@prisma/client';
import type { Claim, Review, ReviewStore } from './runner.js';
import type { Snapshot } from './valuation.js';

const maxAttempts = 3;
const pending = (now: Date): Prisma.PortfolioReviewRunWhereInput => ({
  attempts: { lt: maxAttempts },
  OR: [{ state: 'pending' }, { state: 'running', leaseUntil: { lte: now } }],
});

export const utcDay = (at: Date) => new Date(at.toISOString().slice(0, 10) + 'T00:00:00.000Z');

export function reviewStore(db: PrismaClient, now = () => new Date()) {
  const store: ReviewStore = {
    async claim(id) {
      const start = now();
      const lease = randomUUID();
      const { count } = await db.portfolioReviewRun.updateMany({
        where: { id, ...pending(start), user: { deletedAt: null } },
        data: { state: 'running', lease, leaseUntil: new Date(+start + 120_000), attempts: { increment: 1 } },
      });
      if (!count) return;
      const job = await db.portfolioReviewRun.findUniqueOrThrow({ where: { id } });
      const prior = await db.portfolioReviewRun.findFirst({
        where: { userId: job.userId, date: { lt: job.date }, state: 'complete' },
        orderBy: { date: 'desc' }, select: { input: true },
      });
      return { id, lease, input: job.input as unknown as Snapshot, prior: prior?.input as unknown as Snapshot | undefined };
    },
    async finish(claim: Claim, result: Review) {
      const at = now();
      const { count } = await db.portfolioReviewRun.updateMany({
        where: { id: claim.id, state: 'running', lease: claim.lease, leaseUntil: { gt: at } },
        data: {
          state: 'complete', report: result as unknown as Prisma.InputJsonValue,
          lease: null, leaseUntil: null, completedAt: at,
        },
      });
      return count === 1;
    },
    async reserve(claim, cost, limit) {
      if (!Number.isSafeInteger(cost) || !Number.isSafeInteger(limit) || cost < 1 || limit > 999_999_999 || cost > limit) return false;
      const at = now();
      try {
        return await db.$transaction(async tx => {
          const { count } = await tx.portfolioReviewRun.updateMany({
            where: { id: claim.id, state: 'running', lease: claim.lease, leaseUntil: { gt: at }, cloudReserved: false, user: { deletedAt: null } },
            data: { cloudReserved: true },
          });
          if (!count) return false;
          const day = utcDay(at);
          const changed = await tx.$executeRaw`
            INSERT INTO "PortfolioReviewBudget" ("day", "reserved") VALUES (${day}::date, ${cost}::int)
            ON CONFLICT ("day") DO UPDATE SET "reserved" = "PortfolioReviewBudget"."reserved" + EXCLUDED."reserved"
            WHERE "PortfolioReviewBudget"."reserved" <= ${limit - cost}::int`;
          if (changed !== 1) throw new BudgetExhausted();
          return true;
        });
      } catch (error) {
        if (error instanceof BudgetExhausted) return false;
        throw error;
      }
    },
  };

  return {
    ...store,
    async enqueue(userId: string, date: Date, input: Snapshot) {
      const key = { userId, date: utcDay(date) };
      // Duplicate triggers cannot replace the immutable snapshot or create a second job.
      await db.portfolioReviewRun.createMany({
        data: [{ ...key, input: JSON.parse(JSON.stringify(input)) as Prisma.InputJsonValue }],
        skipDuplicates: true,
      });
      return db.portfolioReviewRun.findUniqueOrThrow({ where: { userId_date: key }, select: { id: true } });
    },
    async due() {
      const at = now();
      await db.portfolioReviewRun.updateMany({
        where: { state: 'running', attempts: { gte: maxAttempts }, leaseUntil: { lte: at } },
        data: { state: 'failed', lease: null, leaseUntil: null },
      });
      return db.portfolioReviewRun.findMany({
        where: { ...pending(at), user: { deletedAt: null } },
        orderBy: [{ date: 'asc' }, { id: 'asc' }], select: { id: true }, take: 5,
      });
    },
    async latest(userId: string) {
      return db.portfolioReviewRun.findFirst({
        where: { userId, user: { deletedAt: null } }, orderBy: { date: 'desc' },
        select: { date: true, state: true, completedAt: true, report: true },
      });
    },
  };
}

class BudgetExhausted extends Error {}
