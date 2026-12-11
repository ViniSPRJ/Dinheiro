import { Router } from 'express';
import { AdvisorController } from '../controllers/advisor.controller.js';
import { isM1Enabled } from '../config/portfolioReview.js';
import { portfolioReviews } from '../jobs/portfolioReviewJob.js';
import { authMiddleware } from '../middleware/auth.js';

const router = Router();

// All routes require authentication
router.use(authMiddleware);

// Autonomous portfolio review + optimized allocation proposal
router.get('/review', AdvisorController.getReview);

router.get('/daily-review', async (req, res, next) => {
  if (!isM1Enabled()) return res.json({ status: 'success', data: { enabled: false, result: null } });
  try {
    const result = await portfolioReviews.latest(req.userId!);
    return res.json({ status: 'success', data: { enabled: true, result } });
  } catch (error) { next(error); }
});

// Persist the user's investor risk profile (conservador | moderado | arrojado)
router.patch('/profile', AdvisorController.updateProfile);

export default router;
