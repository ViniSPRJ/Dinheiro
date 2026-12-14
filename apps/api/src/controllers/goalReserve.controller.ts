import { createHash } from 'node:crypto';
import type { RequestHandler } from 'express';
import { Prisma } from '@prisma/client';
import { z } from 'zod';
import { ConflictError, ForbiddenError } from '../middleware/errorHandler.js';
import { brazilDay } from '../services/displayCurrency.js';
import { prisma } from '../utils/prisma.js';

const linksSchema = z.array(z.object({
  goalID: z.string().min(1).max(128),
  accountID: z.string().min(1).max(128),
  currency: z.enum(['BRL', 'USD']),
  day: z.number().int().min(1).max(31),
}).strict()).min(1).max(100).superRefine((links, ctx) => {
  const goals = new Set<string>();
  const accounts = new Set<string>();
  links.forEach((link, index) => {
    if (goals.has(link.goalID)) ctx.addIssue({ code: z.ZodIssueCode.custom, path: [index, 'goalID'], message: 'Meta repetida.' });
    if (accounts.has(link.accountID)) ctx.addIssue({ code: z.ZodIssueCode.custom, path: [index, 'accountID'], message: 'Conta repetida.' });
    goals.add(link.goalID);
    accounts.add(link.accountID);
  });
});

const conflict = () => new ConflictError('Configuração ou dados de reserva incompatíveis.');

export const goalReserve: RequestHandler = async (req, res, next) => {
  try {
    const userId = req.userId;
    if (process.env.NODE_ENV !== 'test' || !userId ||
        process.env.DINHEIRO_GOAL_TEST_USER_ID !== userId ||
        !req.user?.email.endsWith('@example.invalid')) {
      throw new ForbiddenError();
    }

    let links: z.infer<typeof linksSchema>;
    try {
      links = linksSchema.parse(JSON.parse(process.env.DINHEIRO_GOAL_TEST_LINKS ?? 'null'));
    } catch {
      throw conflict();
    }

    const asOf = brazilDay();
    const asOfDate = new Date(`${asOf}T00:00:00.000Z`);
    const snapshot = await prisma.$transaction(async tx => {
      const ids = links.map(link => link.accountID);
      const [goals, accounts, contributions, unsettled] = await Promise.all([
        tx.goal.findMany({
          where: { id: { in: links.map(link => link.goalID) }, userId, deletedAt: null, isCompleted: false },
          select: { id: true, name: true, targetAmount: true, currentAmount: true, targetDate: true },
        }),
        tx.account.findMany({
          where: { id: { in: links.map(link => link.accountID) }, userId, deletedAt: null,
            isActive: true, isArchived: false, type: { in: ['CHECKING', 'SAVINGS'] } },
          select: { id: true, name: true, currency: true, currentBalance: true },
        }),
        tx.goalContribution.groupBy({
          by: ['goalId'],
          where: { goalId: { in: links.map(link => link.goalID) }, goal: { userId } },
          _max: { date: true }, _min: { amount: true }, _sum: { amount: true },
        }),
        // The stored balance can already include pending or future movements.
        tx.transaction.findFirst({
          where: { userId, deletedAt: null, AND: [
            { OR: [{ accountId: { in: ids } }, { transferFromId: { in: ids } }, { transferToId: { in: ids } }] },
            { OR: [{ isPending: true }, { status: 'PENDING' }, { date: { gt: asOfDate } }] },
          ] },
          select: { id: true },
        }),
      ]);
      if (goals.length !== links.length || accounts.length !== links.length || unsettled) throw conflict();

      const goalsById = new Map(goals.map(goal => [goal.id, goal]));
      const accountsById = new Map(accounts.map(account => [account.id, account]));
      const byGoal = new Map(contributions.map(c => [c.goalId, c]));
      const rows = links.map(link => {
        const goal = goalsById.get(link.goalID);
        const account = accountsById.get(link.accountID);
        const paid = byGoal.get(link.goalID);
        // currentAmount can include an opening reserve as well as contributions.
        if (goal && paid && (!paid._max.date || paid._max.date > asOfDate ||
            !paid._min.amount?.gt(0) || !paid._sum.amount?.lte(goal.currentAmount))) throw conflict();
        if (!goal || !account || account.currency !== link.currency ||
            !(account.currentBalance instanceof Prisma.Decimal) ||
            !(goal.targetAmount instanceof Prisma.Decimal) || !(goal.currentAmount instanceof Prisma.Decimal) ||
            !goal.targetAmount.gt(0) || goal.currentAmount.lt(0) ||
            goal.currentAmount.gt(account.currentBalance)) throw conflict();
        return {
          id: goal.id,
          name: goal.name,
          accountID: account.id,
          accountName: account.name,
          currency: link.currency,
          deadline: goal.targetDate.toISOString().slice(0, 10),
          day: link.day,
          target: goal.targetAmount.toFixed(2),
          reserved: goal.currentAmount.toFixed(2),
          balance: account.currentBalance.toFixed(2),
        };
      });
      return { owner: userId, asOf, goals: rows };
    }, { isolationLevel: Prisma.TransactionIsolationLevel.RepeatableRead });

    const version = createHash('sha256').update(JSON.stringify(snapshot)).digest('hex');
    res.set('Cache-Control', 'no-store').json({ status: 'success', data: { version, asOf, goals: snapshot.goals } });
  } catch (error) {
    next(error);
  }
};
