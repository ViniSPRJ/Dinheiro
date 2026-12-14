import { randomUUID } from 'node:crypto';
import { createRequire } from 'node:module';
import express from 'express';
import cookieParser from 'cookie-parser';
import bcrypt from 'bcrypt';
import { expect, it, vi } from 'vitest';

vi.mock('../utils/redis.js', () => ({ redis: {} }));

it.skipIf(process.env.DINHEIRO_AUTH_DISPOSABLE_DB !== 'true').each([false, true])(
  'rotates once and logs out only the original session (legacy cookie: %s)', async (legacy) => {
    const { prisma } = await import('../utils/prisma.js');
    const { default: routes } = await import('../routes/auth.routes.js');
    const { errorHandler } = await import('../middleware/errorHandler.js');
    const app = express().use(express.json()).use(cookieParser()).use(routes).use(errorHandler);
    const request = createRequire(__filename)('supertest')(app);
    const email = randomUUID() + '@example.invalid';
    const password = randomUUID();
    const user = await prisma.user.create({ data: { email, passwordHash: await bcrypt.hash(password, 4) } });
    try {
      vi.useFakeTimers({ toFake: ['Date'] });
      const login = await request.post('/login').send({ email, password }).expect(200);
      if (legacy) {
        await prisma.refreshToken.updateMany({ where: { userId: user.id }, data: { sessionId: null } });
      }
      const other = await request.post('/login').send({ email, password }).expect(200);
      const otherCookie = other.headers['set-cookie'][0].split(';')[0];
      const cookie = login.headers['set-cookie'][0].split(';')[0];
      const refresh = () => request.post('/refresh-token').set('Cookie', cookie).send({});
      const results = await Promise.all([refresh(), refresh()]);
      expect(results.map(r => r.status).sort()).toEqual([200, 401]);
      expect(await prisma.refreshToken.count({ where: { userId: user.id, revokedAt: null } })).toBe(2);
      // The browser may already have submitted logout with the previous cookie.
      const rotated = results.find(r => r.status === 200)!.headers['set-cookie'][0].split(';')[0];
      await request.post('/logout').set('Authorization', 'Bearer ' + login.body.data.accessToken)
        .set('Cookie', cookie).send({}).expect(200);
      await request.post('/refresh-token').set('Cookie', rotated).send({}).expect(401);
      await request.post('/refresh-token').set('Cookie', otherCookie).send({}).expect(200);
    } finally {
      vi.useRealTimers();
      await prisma.refreshToken.deleteMany({ where: { userId: user.id } });
      await prisma.user.delete({ where: { id: user.id } });
    }
  });
