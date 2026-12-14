import { Request, Response, NextFunction } from 'express';
import type { Prisma } from '@prisma/client';
import { z } from 'zod';
import { prisma } from '../utils/prisma.js';
import { ConflictError, NotFoundError } from '../middleware/errorHandler.js';

const createAccountSchema = z.object({
  name: z.string().min(1).max(100),
  type: z.enum(['CHECKING', 'SAVINGS', 'CREDIT_CARD', 'INVESTMENT', 'CRYPTO', 'CASH', 'LOAN', 'PROPERTY', 'OTHER']),
  institution: z.string().max(100).optional(),
  currency: z.enum(['BRL', 'USD']).default('BRL'),
  initialBalance: z.number(),
  color: z.string().optional(),
  icon: z.string().optional(),
});

const updateAccountSchema = createAccountSchema.partial();

// Serialize operations that can introduce an active account in a currency.
async function lockDirectory(tx: Prisma.TransactionClient, userId: string) {
  await tx.$queryRaw`SELECT id FROM "User" WHERE id = ${userId} FOR NO KEY UPDATE`;
}

export class AccountController {
  static async getAll(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { includeArchived } = req.query;

      const accounts = await prisma.account.findMany({
        where: {
          userId,
          deletedAt: null,
          ...(includeArchived !== 'true' && { isArchived: false }),
        },
        orderBy: { createdAt: 'desc' },
      });

      // Calculate total balance
      const totalBalance = accounts
        .filter(a => a.isActive && !a.isArchived)
        .reduce((sum, a) => sum + Number(a.currentBalance), 0);

      res.json({
        status: 'success',
        data: {
          accounts,
          totalBalance,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  static async create(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { onlyIfNoActive, ...data } = createAccountSchema.extend({
        onlyIfNoActive: z.boolean().optional(),
      }).parse(req.body);

      const account = await prisma.$transaction(async tx => {
        await lockDirectory(tx, userId);
        if (onlyIfNoActive && await tx.account.findFirst({
          where: { userId, currency: data.currency, deletedAt: null, isActive: true, isArchived: false },
        })) throw new ConflictError('Já existe uma conta ativa nessa moeda.');
        return tx.account.create({ data: { ...data, userId, currentBalance: data.initialBalance } });
      });

      res.status(201).json({
        status: 'success',
        data: { account },
      });
    } catch (error) {
      next(error);
    }
  }

  static async getById(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { id } = req.params;

      const account = await prisma.account.findFirst({
        where: { id, userId, deletedAt: null },
        include: {
          transactions: {
            where: { deletedAt: null },
            orderBy: { date: 'desc' },
            take: 10,
          },
        },
      });

      if (!account) {
        throw new NotFoundError('Account not found');
      }

      res.json({
        status: 'success',
        data: { account },
      });
    } catch (error) {
      next(error);
    }
  }

  static async update(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { id } = req.params;
      const data = updateAccountSchema.parse(req.body);

      const account = await prisma.$transaction(async tx => {
        if (data.currency) await lockDirectory(tx, userId);
        // Serialize redenomination with movements referencing this account.
        // The app's display preference never writes to this endpoint.
        const [existing] = await tx.$queryRaw<Array<{ currency: string }>>`
          SELECT currency FROM "Account"
          WHERE id = ${id} AND "userId" = ${userId} AND "deletedAt" IS NULL FOR UPDATE
        `;
        if (!existing) throw new NotFoundError('Account not found');
        if (data.currency && data.currency !== existing.currency) {
          const used = await tx.account.findFirst({
            where: { id, OR: [
              { currentBalance: { not: 0 } }, { initialBalance: { not: 0 } },
              { transactions: { some: {} } }, { transfersFrom: { some: {} } },
              { transfersTo: { some: {} } }, { investments: { some: {} } },
              { recurringRules: { some: {} } },
            ] },
            select: { id: true },
          });
          if (used) throw new ConflictError('Conta com saldo ou histórico. Altere a moeda de exibição ou crie outra conta.');
        }
        return tx.account.update({ where: { id }, data });
      });

      res.json({
        status: 'success',
        data: { account },
      });
    } catch (error) {
      next(error);
    }
  }

  static async delete(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { id } = req.params;

      // Check ownership
      const existing = await prisma.account.findFirst({
        where: { id, userId, deletedAt: null },
      });

      if (!existing) {
        throw new NotFoundError('Account not found');
      }

      // Soft delete
      await prisma.account.update({
        where: { id },
        data: { deletedAt: new Date() },
      });

      res.json({
        status: 'success',
        message: 'Account deleted successfully',
      });
    } catch (error) {
      next(error);
    }
  }

  static async archive(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { id } = req.params;

      // Check ownership
      const existing = await prisma.account.findFirst({
        where: { id, userId, deletedAt: null },
      });

      if (!existing) {
        throw new NotFoundError('Account not found');
      }

      const account = await prisma.account.update({
        where: { id },
        data: { isArchived: true },
      });

      res.json({
        status: 'success',
        data: { account },
      });
    } catch (error) {
      next(error);
    }
  }

  static async unarchive(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.userId!;
      const { id } = req.params;

      // Check ownership
      const existing = await prisma.account.findFirst({
        where: { id, userId, deletedAt: null },
      });

      if (!existing) {
        throw new NotFoundError('Account not found');
      }

      const account = await prisma.$transaction(async tx => {
        await lockDirectory(tx, userId);
        return tx.account.update({ where: { id, userId, deletedAt: null }, data: { isArchived: false } });
      });

      res.json({
        status: 'success',
        data: { account },
      });
    } catch (error) {
      next(error);
    }
  }
}
