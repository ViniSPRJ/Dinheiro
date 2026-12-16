import type { Prisma } from '@prisma/client';
import { BadRequestError } from '../middleware/errorHandler.js';
import { brazilDay } from './displayCurrency.js';

export async function ledgerSnapshot(tx: Prisma.TransactionClient, userId: string) {
  const accounts = await tx.account.findMany({
    where: { userId, deletedAt: null, isArchived: false, isActive: true },
    orderBy: { id: 'asc' }, take: 1001,
    select: { id: true, name: true, type: true, currency: true, currentBalance: true, initialBalance: true },
  });
  const excludedBalances = await tx.account.count({
    where: { userId, deletedAt: null, currentBalance: { not: 0 },
      OR: [{ isArchived: true }, { isActive: false }] },
  });
  const movements = await tx.transaction.findMany({
    where: { userId, deletedAt: null }, take: 10001,
    orderBy: [{ date: 'desc' }, { id: 'asc' }],
    select: { id: true, description: true, type: true, amount: true, date: true, status: true,
      accountId: true, transferFromId: true, transferToId: true, isPending: true },
  });
  const investments = await tx.investment.findMany({
    where: { userId, deletedAt: null }, orderBy: { id: 'asc' }, take: 10001,
    select: { id: true, name: true, accountId: true, acquisitionCurrency: true, totalInvested: true, acquisitionDate: true },
  });
  if (accounts.length > 1000 || movements.length > 10000 || investments.length > 10000) {
    throw new BadRequestError('Histórico excede o limite de conferência.');
  }
  return { owner: userId, day: brazilDay(), accounts, excludedBalances, movements, investments };
}
