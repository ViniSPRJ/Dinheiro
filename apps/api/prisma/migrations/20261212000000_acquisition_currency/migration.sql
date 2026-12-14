ALTER TABLE "Investment" ADD COLUMN "acquisitionCurrency" TEXT
  CHECK ("acquisitionCurrency" IN ('BRL', 'USD'));
