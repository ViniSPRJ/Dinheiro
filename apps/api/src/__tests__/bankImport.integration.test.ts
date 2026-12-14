import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import express from 'express';
import jwt from 'jsonwebtoken';
import { expect, it, vi } from 'vitest';

vi.mock('../utils/redis.js', () => ({ redis: {} }));

it.skipIf(process.env.DINHEIRO_IMPORT_DISPOSABLE_DB !== 'true').each(['BRL', 'USD'])(
  'reconciles %s with authenticated history and atomically issues one receipt', async currency => {
    const { prisma } = await import('../utils/prisma.js');
    const { default: routes } = await import('../routes/transaction.routes.js');
    const { default: accounts } = await import('../routes/account.routes.js');
    const { errorHandler } = await import('../middleware/errorHandler.js');
    const app = express().use(express.json()).use('/accounts', accounts).use(routes).use(errorHandler);
    const request = createRequire(__filename)('supertest')(app);
    const owner = () => prisma.user.create({ data: { email: randomUUID() + '@example.invalid' } });
    const user = await owner(), other = await owner();
    const auth = (sub: string) => 'Bearer ' + jwt.sign({ sub }, process.env.JWT_SECRET!, { expiresIn: '1h' });
    const token = auth(user.id);
    try {
      const create = () => request.post('/accounts').set('Authorization', token).send({
        type: 'CHECKING', name: 'Teste', currency, initialBalance: 10, onlyIfNoActive: true,
      });
      const created = await Promise.all([create(), create()]);
      expect(created.map(r => r.status).sort()).toEqual([201, 409]);
      const account = created.find(r => r.status === 201)!.body.data.account;
      const row = { sourceId: 's1', amount: '1234.50', date: '2026-12-01', description: 'Salário' };
      const book = { sourceId: 'l2', amount: '-12.50', date: '2026-12-02', description: 'Livro' };
      const draft = { source: 'bank-a', accountId: account.id, currency, rows: [row, book] };
      const preview = (body: unknown, bearer = token) => request.post('/import/preview').set('Authorization', bearer).send(body);
      const confirm = (batchId: string, body = draft) => request.post('/import').set('Authorization', token).send({ batchId, draft: body });
      const balance = async () => (await prisma.account.findUniqueOrThrow({ where: { id: account.id } })).currentBalance.toFixed(2);
      await request.post('/import/preview').send(draft).expect(401);
      await preview(draft, auth(other.id)).expect(404);
      await preview({ ...draft, currency: currency === 'BRL' ? 'USD' : 'BRL' }).expect(404);
      await preview({ ...draft, rows: [row, row] }).expect(400);
      for (const invalid of [{ amount: '0.00' }, { date: '2026-02-29' }, { sourceId: '' }]) {
        await preview({ ...draft, rows: [{ ...row, ...invalid }] }).expect(400);
      }
      // Description injection attempts (ASCII control, DEL, formula after whitespace) are rejected with 400.
      for (const description of ['Salário\u0000', 'Café\u007f', ' =SUM(A1)', ' +auto']) {
        await preview({ ...draft, rows: [{ ...row, description }] }).expect(400);
      }
      const abandoned = (await preview(draft).expect(200)).body.data.batchId;
      const resolve = (batchId: string) => request.post('/import/resolve').set('Authorization', token).send({ draft, batchId });
      expect((await resolve(abandoned).expect(200)).body.data.confirmed).toBe(false);
      await confirm(abandoned).expect(409);
      expect(await balance()).toBe('10.00');
      const { batchId, rows } = (await preview(draft).expect(200)).body.data;
      expect(rows).toEqual([{ status: 'new' }, { status: 'new' }]);
      expect(await balance()).toBe('10.00');
      expect(await prisma.bankImport.count({ where: { userId: user.id, confirmed: true } })).toBe(0);
      await confirm(batchId, { ...draft, rows: [book] }).expect(409);
      const results = await Promise.all([confirm(batchId).expect(200), confirm(batchId).expect(200)]);
      const receipt = results[0].body.data;
      expect((await resolve(batchId).expect(200)).body.data).toEqual(receipt);
      expect(receipt).toEqual(results[1].body.data);
      expect(receipt.rows.map((r: any) => r.status)).toEqual(['imported', 'imported']);
      expect(await balance()).toBe('1232.00');
      await confirm(batchId, { ...draft, rows: [book] }).expect(409);
      const read = (bearer: string) => request.get('/import/' + batchId).set('Authorization', bearer);
      await read(auth(other.id)).expect(404);
      expect((await read(token).expect(200)).body.data).toEqual(receipt);
      // IDs are namespaced by the bank. Same content still needs review.
      const another = await preview({ ...draft, source: 'bank-b' }).expect(200);
      expect(another.body.data.rows[0].status).toBe('review');
      const coffee = { sourceId: 'c3', amount: '-10.00', date: '2026-12-03', description: 'Café' };
      const second = { ...draft, rows: [row, book, coffee] };
      const next = (await preview(second).expect(200)).body.data;
      expect(next.rows.map((r: any) => r.status)).toEqual(['duplicate', 'duplicate', 'new']);
      await confirm(next.batchId, second).expect(200);
      expect(await balance()).toBe('1222.00');
      const changed = { ...draft, rows: [{ ...row, amount: '1.00' }, { ...coffee, sourceId: 'x' }] };
      const blocked = (await preview(changed).expect(200)).body.data;
      expect(blocked.rows.map((r: any) => r.status)).toEqual(['conflict', 'review']);
      await confirm(blocked.batchId, changed).expect(409);
      const manual = { ...draft, rows: [{ ...row, sourceId: 'm4', amount: '9.99' }] };
      const stale = (await preview(manual).expect(200)).body.data;
      await prisma.transaction.create({ data: { accountId: account.id, userId: user.id, type: 'INCOME',
        date: new Date(row.date), amount: '9.99', description: 'Manual' } });
      await confirm(stale.batchId, manual).expect(409);
      expect((await preview(manual)).body.data.rows[0].status).toBe('review');
      expect(await balance()).toBe('1222.00');
      const concurrent = { ...draft, rows: [{ ...row, sourceId: 'race', amount: '6.00' }] };
      const race = (await preview(concurrent).expect(200)).body.data;
      const pair = await Promise.all([confirm(race.batchId, concurrent),
        request.post('/').set('Authorization', token).send({ accountId: account.id,
          type: 'INCOME', amount: 6, description: 'Outro nome', date: row.date })]);
      expect(pair.map(r => r.status).sort()).toEqual(expect.arrayContaining([409]));
      expect(await balance()).toBe('1228.00');
      expect(await prisma.transaction.count({ where: { userId: user.id } })).toBe(5);
    } finally {
      await prisma.user.deleteMany({ where: { id: { in: [user.id, other.id] } } });
    }
  }, 20000);
