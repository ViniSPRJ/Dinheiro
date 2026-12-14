ALTER TABLE "RefreshToken" ADD COLUMN "sessionId" TEXT;
CREATE INDEX "RefreshToken_sessionId_idx" ON "RefreshToken"("sessionId");
