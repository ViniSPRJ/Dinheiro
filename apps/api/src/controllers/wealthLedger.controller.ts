import type { RequestHandler } from 'express';
import { prisma } from '../utils/prisma.js';
import { ledgerSnapshot } from '../services/ledgerSnapshot.js';
import { wealthLedger, pairing } from '../services/wealthLedger.js';

export const ledgerReport: RequestHandler = async (req, res, next) => {
  try {
    const userId = req.userId!;
    const review = req.method === 'POST' ? pairing.parse(req.body) : undefined;
    const snapshot = await prisma.$transaction(tx => ledgerSnapshot(tx, userId), { isolationLevel: 'RepeatableRead' });
    res.set('Cache-Control', 'no-store').json({ status: 'success', data: wealthLedger(snapshot, review) });
  } catch (error) { next(error); }
};
