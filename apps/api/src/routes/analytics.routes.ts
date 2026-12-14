import { ledgerReport } from '../controllers/wealthLedger.controller.js';
import { currencyReport, quote, quoteHistory } from "../controllers/displayCurrency.controller.js";
import { Router } from 'express';
import { AnalyticsController } from '../controllers/analytics.controller.js';
import { authMiddleware } from '../middleware/auth.js';

const router = Router();

// All routes require authentication
router.use(authMiddleware);
router.get('/wealth-ledger', ledgerReport);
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
