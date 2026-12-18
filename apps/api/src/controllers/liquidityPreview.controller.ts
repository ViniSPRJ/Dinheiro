import type { RequestHandler } from 'express';
import { buildLiquidityPreview } from '../services/liquidityPreview.js';

export const liquidityTestPreview: RequestHandler = (req, res) => {
  res.set('Cache-Control', 'no-store');
  const owner = req.userId;
  if (process.env.NODE_ENV !== 'test' || !owner || owner !== process.env.DINHEIRO_LIQUIDITY_TEST_USER_ID ||
      !req.user?.email.endsWith('@example.invalid')) {
    res.sendStatus(403);
    return;
  }
  try {
    const data = buildLiquidityPreview(owner, JSON.parse(process.env.DINHEIRO_LIQUIDITY_TEST_SNAPSHOT ?? 'null'));
    res.json({ status: 'success', data });
  } catch {
    res.status(409).json({ status: 'error', message: 'Confira as contas líquidas, compromissos e despesas do ensaio.' });
  }
};
