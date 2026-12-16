ALTER TABLE "BankImport"
    ADD COLUMN "pdfTest" BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN "importedHash" TEXT,
    ADD COLUMN "reversedAt" TIMESTAMP(3);
