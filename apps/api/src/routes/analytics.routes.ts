import { weeklyTestHistory } from '../controllers/weeklyHistory.controller.js';
import { liquidityTestPreview } from '../controllers/liquidityPreview.controller.js';
import { ledgerReport } from '../controllers/wealthLedger.controller.js';
import { currencyReport, quote, quoteHistory } from "../controllers/displayCurrency.controller.js";
import { Router, type RequestHandler } from 'express';
import { AnalyticsController } from '../controllers/analytics.controller.js';
import { authMiddleware } from '../middleware/auth.js';

const router = Router();

// Prevent caching even on 401 responses for the synthetic liquidity preview route.
router.use('/liquidity-test-preview', (_req, res, next) => {
  res.set('Cache-Control', 'no-store');
  next();
});

// All routes require authentication
router.use(authMiddleware);
router.get('/weekly-test-history', weeklyTestHistory);
router.get('/liquidity-test-preview', liquidityTestPreview);
router.get('/wealth-ledger', ledgerReport);
// Each review requires its own explicit test user, even if another review is enabled.
function testHistoryAccess(key: 'DINHEIRO_RECEIPT_TEST_USER_ID' | 'DINHEIRO_PDF_TEST_USER_ID' | 'DINHEIRO_IRPF_TEST_USER_ID'): RequestHandler {
  return (req, res, next) => {
    if (process.env.NODE_ENV !== 'test' || !req.userId ||
        req.userId !== process.env[key] || !req.user?.email.endsWith('@example.invalid')) {
      res.sendStatus(403);
      return;
    }
    next();
  };
}
router.get('/receipt-test-history', testHistoryAccess('DINHEIRO_RECEIPT_TEST_USER_ID'), ledgerReport);
router.get('/pdf-test-history', testHistoryAccess('DINHEIRO_PDF_TEST_USER_ID'), ledgerReport);
router.get('/irpf-test-history', testHistoryAccess('DINHEIRO_IRPF_TEST_USER_ID'), ledgerReport);
router.post('/wealth-ledger/preview', ledgerReport);
router.get("/ptax", quote);
router.get(["/ptax/:start", "/ptax/:start/:end"], quoteHistory);
router.get("/currency-dashboard", currencyReport(1));
router.get("/currency-flow", currencyReport(6));

router.get('/dashboard', AnalyticsController.getDashboard);
router.get('/cash-flow', AnalyticsController.getCashFlow);
router.get('/expenses-by-category', AnalyticsController.getExpensesByCategory);
router.get('/net-worth-evolution', AnalyticsController.getNetWorthEvolution);
router.get('/income-vs-expenses', AnalyticsController.getIncomeVsExpenses);

export default router;
