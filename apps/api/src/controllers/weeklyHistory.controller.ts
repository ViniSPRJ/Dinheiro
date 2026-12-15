import type { RequestHandler } from 'express';
import { weeklyHistory } from '../services/wealthReview.js';

export const weeklyTestHistory: RequestHandler = (req, res) => {
  res.set('Cache-Control', 'no-store');
  const owner = req.userId;
  if (process.env.NODE_ENV !== 'test' || !owner || owner !== process.env.DINHEIRO_WEEKLY_TEST_USER_ID ||
      !req.user?.email.endsWith('@example.invalid')) {
    res.sendStatus(403);
    return;
  }
  try {
    const data = weeklyHistory(owner, JSON.parse(process.env.DINHEIRO_WEEKLY_TEST_HISTORY ?? 'null'),
      JSON.parse(process.env.DINHEIRO_WEEKLY_TEST_PROOFS ?? 'null'));
    res.json({ status: 'success', data });
  } catch {
    res.status(409).json({ status: 'error', message: 'Confira as fontes, datas e referências dos dois fechamentos.' });
  }
};
