-- CreateTable
CREATE TABLE "PortfolioReviewRun" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "date" DATE NOT NULL,
    "input" JSONB NOT NULL,
    "report" JSONB,
    "state" TEXT NOT NULL DEFAULT 'pending',
    "attempts" INTEGER NOT NULL DEFAULT 0,
    "lease" TEXT,
    "leaseUntil" TIMESTAMP(3),
    "cloudReserved" BOOLEAN NOT NULL DEFAULT false,
    "completedAt" TIMESTAMP(3),

    CONSTRAINT "PortfolioReviewRun_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "PortfolioReviewBudget" (
    "day" DATE NOT NULL,
    "reserved" INTEGER NOT NULL,

    CONSTRAINT "PortfolioReviewBudget_pkey" PRIMARY KEY ("day")
);

-- CreateIndex
CREATE INDEX "PortfolioReviewRun_state_leaseUntil_idx" ON "PortfolioReviewRun"("state", "leaseUntil");

-- CreateIndex
CREATE UNIQUE INDEX "PortfolioReviewRun_userId_date_key" ON "PortfolioReviewRun"("userId", "date");

-- AddForeignKey
ALTER TABLE "PortfolioReviewRun" ADD CONSTRAINT "PortfolioReviewRun_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
