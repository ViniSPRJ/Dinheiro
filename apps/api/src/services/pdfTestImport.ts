import type { Request } from 'express';
import { ForbiddenError } from '../middleware/errorHandler.js';

// Keep the bank namespace for manual collision checks, but require batch
// reversal for PDF records instead of allowing individual edits/deletions.
export const pdfPrefix = 'bank:pdf-test:';
export const mutableTransaction = {
  deletedAt: null,
  OR: [{ externalId: null }, { externalId: { not: { startsWith: pdfPrefix } } }],
};

export function requirePdfTest(req: Request) {
  if (process.env.NODE_ENV !== 'test' || !req.userId ||
      req.userId !== process.env.DINHEIRO_PDF_TEST_USER_ID || !req.user?.email.endsWith('@example.invalid')) {
    throw new ForbiddenError();
  }
}
