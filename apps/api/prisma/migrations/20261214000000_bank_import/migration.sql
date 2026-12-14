CREATE TABLE "BankImport" (
    "confirmed" BOOLEAN NOT NULL DEFAULT true,
    "batchId" TEXT PRIMARY KEY,
    "userId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "requestHash" TEXT NOT NULL,
    "rows" JSONB NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX "BankImport_userId_idx" ON "BankImport"("userId");
