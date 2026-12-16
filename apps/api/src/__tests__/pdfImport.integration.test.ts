import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { createRequire } from 'node:module';
import express from 'express';
import jwt from 'jsonwebtoken';
import { expect, it, vi } from 'vitest';

vi.mock('../utils/redis.js', () => ({ redis: {} }));

it.skipIf(process.env.DINHEIRO_IMPORT_DISPOSABLE_DB !== 'true')(
  'binds PDF confirmation to the reviewed ledger and reverses only new rows once', async () => {
    const { prisma } = await import('../utils/prisma.js');
    const { config } = await import('../config/index.js');
    const { default: analytics } = await import('../routes/analytics.routes.js');
    const { default: accounts } = await import('../routes/account.routes.js');
    const { default: transactions } = await import('../routes/transaction.routes.js');
    const { errorHandler } = await import('../middleware/errorHandler.js');
    const app = express().use(express.json()).use('/analytics', analytics)
      .use('/accounts', accounts).use(transactions).use(errorHandler);
    const owner = () => prisma.user.create({ data: { email: randomUUID() + '@example.invalid' } });
    const [user, other] = await prisma.$transaction([owner(), owner()]);
    const server = app.listen(0, '127.0.0.1');
    try {
      await once(server, 'listening');
      const request = createRequire(__filename)('supertest')(server);
      const auth = (sub: string) => 'Bearer ' + jwt.sign({ sub }, config.jwt.secret, { expiresIn: '1h' });
      const token = auth(user.id);
      const post = (path: string, body: unknown, bearer = token) =>
        request.post('/import' + path).set('Authorization', bearer).send(body);
      const preview = (draft: unknown) => post('/preview', draft);
      const version = async (): Promise<string> => {
        const response = await request.get('/analytics/pdf-test-history').set('Authorization', token).expect(200);
        expect(response.body.data.version).toMatch(/^[a-f0-9]{64}$/);
        return response.body.data.version;
      };
      const account = (userId: string, type: 'CHECKING' | 'CREDIT_CARD') =>
        prisma.account.create({ data: { userId, type, name: 'Teste', currency: 'BRL',
          initialBalance: '100.00', currentBalance: '100.00' } });
      const checking = await account(user.id, 'CHECKING');
      const card = await account(user.id, 'CREDIT_CARD');
      const foreign = await account(other.id, 'CHECKING');
      const balance = async () => (await prisma.account.findUniqueOrThrow({
        where: { id: checking.id },
      })).currentBalance.toFixed(2);
      const credit = { sourceId: 'manual-1', amount: '20.15', date: '2025-01-02', description: 'Crédito' };
      const debit = { sourceId: 'manual-2', amount: '-9.90', date: '2025-01-03', description: 'Livro' };
      vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', user.id);
      const first = { source: 'santander-pdf-test', accountId: checking.id, currency: 'BRL',
        pdfVersion: await version(), rows: [credit] };

      await request.post('/import/preview').send(first).expect(401);
      await post('/preview', first, auth(other.id)).expect(403);
      vi.stubEnv('NODE_ENV', 'production');
      await preview(first).expect(403);
      vi.stubEnv('NODE_ENV', 'test');
      await prisma.user.update({ where: { id: user.id }, data: { email: randomUUID() + '@example.org' } });
      await preview(first).expect(403);
      await prisma.user.update({ where: { id: user.id }, data: { email: user.email } });
      for (const accountId of [card.id, foreign.id]) await preview({ ...first, accountId }).expect(404);
      await preview({ ...first, currency: 'USD' }).expect(400);
      await preview({ ...first, pdfVersion: undefined }).expect(400);
      await preview({ ...first, pdfVersion: 'A'.repeat(64) }).expect(400);
      await preview({ ...first, rows: [{ ...credit, sourceId: '' }] }).expect(400);
      await preview({ ...first, rows: [credit, { ...credit, sourceId: 'manual-3', description: 'Outro' }] }).expect(400);

      // A change outside the target account invalidates the entire reviewed ledger.
      const stale = (await preview(first).expect(200)).body.data;
      await prisma.account.update({ where: { id: card.id }, data: { name: 'Cartão renomeado' } });
      await preview(first).expect(409);
      await post('', { draft: first, batchId: stale.batchId }).expect(409);
      expect(await balance()).toBe('100.00');
      expect(await prisma.bankImport.count({ where: { userId: user.id } })).toBe(0);
      expect(await prisma.transaction.count({ where: { userId: user.id } })).toBe(0);

      const original = { ...first, pdfVersion: await version() };
      const cancelled = { draft: original, batchId: (await preview(original).expect(200)).body.data.batchId };
      expect((await post('/resolve', cancelled).expect(200)).body.data)
        .toEqual({ batchId: cancelled.batchId, confirmed: false, rows: [] });
      await post('', cancelled).expect(409);
      await post('/reverse', cancelled).expect(409);
      expect(await balance()).toBe('100.00');
      expect(await prisma.transaction.count({ where: { userId: user.id } })).toBe(0);

      const initial = (await preview(original).expect(200)).body.data;
      const saved = (await post('', { draft: original, batchId: initial.batchId }).expect(200)).body.data;
      expect(saved.rows).toEqual([{ status: 'imported', transactionId: expect.any(String) }]);
      expect(await balance()).toBe('120.15');

      const draft = { ...original, pdfVersion: await version(), rows: [credit, debit] };
      expect(draft.pdfVersion).not.toBe(original.pdfVersion);
      const { batchId, rows } = (await preview(draft).expect(200)).body.data;
      const duplicate = { status: 'duplicate', transactionId: saved.rows[0].transactionId };
      expect(rows).toEqual([duplicate, { status: 'new' }]);
      const body = { draft, batchId };
      const read = (bearer = token) => request.get('/import/' + batchId).set('Authorization', bearer);
      vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', undefined);
      await post('', body).expect(403);
      vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', user.id);
      const receipt = (await post('', body).expect(200)).body.data;
      expect(receipt).toMatchObject({ batchId, confirmed: true });
      expect(receipt.rows).toEqual([duplicate, { status: 'imported', transactionId: expect.any(String) }]);
      for (const path of ['', '/resolve']) expect((await post(path, body).expect(200)).body.data).toEqual(receipt);
      expect(await balance()).toBe('110.25');
      const id = receipt.rows[1].transactionId;
      await request.patch('/' + id).set('Authorization', token).send({ amount: 12 }).expect(404);
      await request.delete('/' + id).set('Authorization', token).expect(404);
      await request.post('/bulk-delete').set('Authorization', token).send({ ids: [id] }).expect(404);
      expect(await balance()).toBe('110.25');
      const unchanged = await prisma.transaction.findUniqueOrThrow({ where: { id } });
      expect(unchanged.deletedAt).toBeNull();
      expect(unchanged.amount.toFixed(2)).toBe('9.90');

      await read(auth(other.id)).expect(404);
      await post('/reverse', body, auth(other.id)).expect(403);
      vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', undefined);
      await read().expect(403);
      await post('/resolve', body).expect(403);
      await post('/reverse', body).expect(403);
      vi.stubEnv('DINHEIRO_PDF_TEST_USER_ID', user.id);
      await post('/reverse', { batchId, draft: { ...draft, rows: [debit] } }).expect(409);
      expect(await balance()).toBe('110.25');

      const [left, right] = await Promise.all([
        post('/reverse', body).expect(200), post('/reverse', body).expect(200),
      ]);
      const reversed = left.body.data;
      expect(right.body.data).toEqual(reversed);
      const audit = await prisma.bankImport.findUniqueOrThrow({ where: { batchId } });
      expect(audit.reversedAt).toBeInstanceOf(Date);
      expect((await prisma.transaction.findUniqueOrThrow({ where: { id } })).deletedAt).toEqual(audit.reversedAt);
      expect(reversed).toMatchObject({ batchId, confirmed: true, reversed: true, rows: receipt.rows });
      for (const path of ['/reverse', '/resolve', '']) {
        expect((await post(path, body).expect(200)).body.data).toEqual(reversed);
      }
      expect((await read().expect(200)).body.data).toEqual(reversed);
      expect(await balance()).toBe('120.15');
      expect((await post('/resolve', { draft: original, batchId: initial.batchId }).expect(200)).body.data)
        .toEqual(saved);
      expect(await prisma.transaction.findMany({ where: { userId: user.id, deletedAt: null },
        select: { id: true } })).toEqual([{ id: duplicate.transactionId }]);
      // A fresh preview must still reserve the reversed bank ID, even alongside a new row.
      const extra = { ...credit, sourceId: 'manual-3', amount: '7.50' };
      const retry = { ...draft, pdfVersion: await version(), rows: [debit, extra] };
      const blocked = (await preview(retry).expect(200)).body.data;
      expect(blocked.rows).toEqual([{ status: 'conflict' }, { status: 'new' }]);
      await post('', { draft: retry, batchId: blocked.batchId }).expect(409);
      expect(await balance()).toBe('120.15');
      expect(await prisma.bankImport.count({ where: { userId: user.id } })).toBe(3);
      expect(await prisma.transaction.count({ where: { userId: user.id } })).toBe(2);

      // One out-of-band edit must prevent reversal of the entire batch.
      const pair = { ...retry, rows: [extra, { ...debit, sourceId: 'manual-4', amount: '-2.00' }] };
      const finalBatch = { draft: pair, batchId: (await preview(pair).expect(200)).body.data.batchId };
      const confirmed = (await post('', finalBatch).expect(200)).body.data;
      expect(await balance()).toBe('125.65');
      await prisma.transaction.update({
        where: { id: confirmed.rows[1].transactionId }, data: { notes: 'Alterado após a confirmação' },
      });
      await post('/reverse', finalBatch).expect(409);
      expect((await post('/resolve', finalBatch).expect(200)).body.data).toEqual(confirmed);
      expect(await balance()).toBe('125.65');
      expect(await prisma.transaction.count({ where: { userId: user.id, deletedAt: null } })).toBe(3);
      expect(await prisma.transaction.count({ where: { userId: other.id } })).toBe(0);

      // The reviewed version is shared even when the two account locks are disjoint.
      const targets = await Promise.all([account(user.id, 'CHECKING'), account(user.id, 'CHECKING')]);
      const sharedVersion = await version();
      const prepare = async (accountId: string, pdfVersion: string) => {
        const draft = { ...first, accountId, pdfVersion };
        const result = (await preview(draft).expect(200)).body.data;
        expect(result.rows).toEqual([{ status: 'new' }]);
        return { draft, batchId: result.batchId as string };
      };
      const contenders = await Promise.all(targets.map(target => prepare(target.id, sharedVersion)));
      const responses = await Promise.all(contenders.map(candidate => post('', candidate)));
      expect(responses.map(response => response.status).sort()).toEqual([200, 409]);
      const winner = responses[0].status === 200 ? 0 : 1;
      const rejected = contenders[1 - winner];
      expect(await prisma.bankImport.findMany({
        where: { batchId: { in: contenders.map(candidate => candidate.batchId) } },
        select: { batchId: true, confirmed: true },
      })).toEqual([{ batchId: contenders[winner].batchId, confirmed: true }]);
      const accountState = (id: string) => prisma.account.findUniqueOrThrow({ where: { id } });
      for (const [index, target] of targets.entries()) {
        expect((await accountState(target.id)).currentBalance.toFixed(2)).toBe(index === winner ? '120.15' : '100.00');
        expect(await prisma.transaction.count({ where: { accountId: target.id } })).toBe(index === winner ? 1 : 0);
      }
      const fresh = await prepare(rejected.draft.accountId, await version());
      expect(fresh.draft.pdfVersion).not.toBe(sharedVersion);
      await post('', fresh).expect(200);

      // A manual edit must check the resulting movement, including the receiving side of a transfer.
      const manual = (await request.post('/').set('Authorization', token).send({
        type: 'INCOME', accountId: checking.id, date: credit.date, amount: 1, description: 'Manual',
      }).expect(201)).body.data.transaction;
      const beforePatch = await version();
      for (const change of [
        { amount: 20.15 },
        { type: 'TRANSFER', transferFromId: targets[0].id, transferToId: checking.id, amount: 20.15 },
      ]) {
        await request.patch('/' + manual.id).set('Authorization', token).send(change).expect(409);
        expect(await version()).toBe(beforePatch);
        expect(await balance()).toBe('126.65');
        const stored = await prisma.transaction.findUniqueOrThrow({ where: { id: manual.id } });
        expect(stored).toMatchObject({ accountId: checking.id, type: 'INCOME', transferFromId: null, transferToId: null });
        expect(stored.amount.toFixed(2)).toBe('1.00');
      }

      // Undo each batch without making its archived or soft-deleted account visible again.
      for (const [index, batch] of [contenders[winner], fresh].entries()) {
        const accountId = batch.draft.accountId;
        const path = '/accounts/' + accountId;
        const hide = index === 0 ? request.post(path + '/archive') : request.delete(path);
        await hide.set('Authorization', token).expect(200);
        const hidden = await accountState(accountId);
        expect(hidden.isArchived).toBe(index === 0);
        expect(hidden.deletedAt !== null).toBe(index === 1);
        expect(hidden.currentBalance.toFixed(2)).toBe('120.15');
        const undo = (await post('/reverse', batch).expect(200)).body.data;
        expect(undo).toMatchObject({ batchId: batch.batchId, confirmed: true, reversed: true });
        expect((await post('/reverse', batch).expect(200)).body.data).toEqual(undo);
        const restored = await accountState(accountId);
        expect(restored.currentBalance.toFixed(2)).toBe('100.00');
        expect(restored).toMatchObject({
          isActive: hidden.isActive, isArchived: hidden.isArchived, deletedAt: hidden.deletedAt,
        });
        const record = await prisma.bankImport.findUniqueOrThrow({ where: { batchId: batch.batchId } });
        expect(record.reversedAt).toBeInstanceOf(Date);
        expect(await prisma.transaction.findMany({ where: { accountId }, select: { deletedAt: true } }))
          .toEqual([{ deletedAt: record.reversedAt }]);
      }
    } finally {
      vi.unstubAllEnvs();
      try {
        if (server.listening) {
          await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
        }
      } finally {
        await prisma.user.deleteMany({ where: { id: { in: [user.id, other.id] } } });
      }
    }
  }, 20000);
