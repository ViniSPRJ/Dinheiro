import { describe, expect, it } from 'vitest';
import { Prisma, type AccountType, type TransactionType } from '@prisma/client';
import { wealthLedger, pairing } from '../services/wealthLedger.js';

const D = (value: string) => new Prisma.Decimal(value);
const date = new Date('2026-07-31T12:00:00.000Z');

function account(id: string, type: AccountType, initial: string, current = initial) {
  return { id, name: id, type, currency: 'BRL', initialBalance: D(initial), currentBalance: D(current) };
}

function movement(id: string, type: TransactionType, amount: string, extra: Record<string, unknown> = {}) {
  return { id, date, amount: D(amount), description: id, type, status: 'CONFIRMED' as const, isPending: false,
    accountId: null, transferFromId: null, transferToId: null, ...extra };
}

function input(accounts: ReturnType<typeof account>[], movements: ReturnType<typeof movement>[]) {
  return { owner: 'synthetic-owner', day: '2026-07-31', accounts, movements, investments: [] };
}

function reviewFor(data: ReturnType<typeof input>, pairs: Array<{ debitId: string; creditId: string; interest: string }>) {
  return pairing.parse({ version: wealthLedger(data).version, pairs });
}

describe('wealthLedger', () => {
  it('blocks a closing when excess cash and debt cancel in the net total', () => {
    const out = wealthLedger(input([
      account('cash', 'CHECKING', '990', '1000'),
      account('loan', 'LOAN', '-190', '-200'),
    ], []));
    expect(out.totals[0]).toMatchObject({ closing: '800.00', difference: '0.00' });
    expect(out.accounts).toEqual(expect.arrayContaining([
      expect.objectContaining({ id: 'cash', difference: '10.00' }),
      expect.objectContaining({ id: 'loan', difference: '-10.00' }),
    ]));
    expect(out.coverageReady).toBe(false);
  });

  it('reconciles the PRD 100 income / 40 expense and an internal transfer', () => {
    const data = input([account('cash', 'CHECKING', '0', '50'), account('savings', 'SAVINGS', '0', '10')], [
      movement('income', 'INCOME', '100', { accountId: 'cash' }),
      movement('expense', 'EXPENSE', '40', { accountId: 'cash' }),
      movement('transfer', 'TRANSFER', '10', { transferFromId: 'cash', transferToId: 'savings' }),
    ]);
    const out = wealthLedger(data);
    expect(out.totals[0]).toMatchObject({ income: '100.00', expense: '40.00', internalTransfers: '10.00' });
    expect(out.accounts.map(a => a.expected)).toEqual(['50.00', '10.00']);
  });

  it('classifies an explicit card bill pair and a card purchase', () => {
    const data = input([account('bank', 'CHECKING', '100', '70'), account('card', 'CREDIT_CARD', '0', '0')], [
      movement('bill', 'TRANSFER', '30', { transferFromId: 'bank', transferToId: 'card' }),
      movement('purchase', 'EXPENSE', '30', { accountId: 'card' }),
    ]);
    const out = wealthLedger(data);
    expect(out.totals[0]).toMatchObject({ cardPayments: '30.00', expense: '30.00' });
    expect(out.entries.find(e => e.id === 'bill')?.kind).toBe('Pagamento de fatura');
    expect(out.entries.find(e => e.id === 'purchase')?.kind).toBe('Compra no cartão');
  });

  it('splits debt principal and explicit interest from a paired debit and credit', () => {
    const data = input([account('bank', 'CHECKING', '100', '0'), account('loan', 'LOAN', '-90', '0')], [
      movement('debit', 'EXPENSE', '100', { accountId: 'bank' }),
      movement('credit', 'INCOME', '90', { accountId: 'loan' }),
    ]);
    expect(wealthLedger(data).totals[0]).toMatchObject({ pendingDebits: '100.00', pendingCredits: '90.00', expense: '0.00' });
    const out = wealthLedger(data, reviewFor(data, [{ debitId: 'debit', creditId: 'credit', interest: '10.00' }]));
    expect(out.totals[0]).toMatchObject({ principal: '90.00', interest: '10.00', expense: '10.00' });
    expect(out.entries).toHaveLength(1);
    expect(out.entries[0]).toMatchObject({ kind: 'Pagamento de dívida', interest: '10.00' });
  });

  it('rejects obsolete versions and incompatible or reused explicit pairs', () => {
    const data = input([account('bank', 'CHECKING', '100'), account('loan', 'LOAN', '0')], [
      movement('debit', 'EXPENSE', '100', { accountId: 'bank' }),
      movement('credit', 'INCOME', '90', { accountId: 'loan' }),
      movement('credit-2', 'INCOME', '90', { accountId: 'loan' }),
    ]);
    const pair = { debitId: 'debit', creditId: 'credit', interest: '10.00' };
    expect(() => wealthLedger(data, { version: '0'.repeat(64), pairs: [] })).toThrow();
    expect(() => wealthLedger(data, reviewFor(data, [pair, pair]))).toThrow();
    expect(() => wealthLedger(data, reviewFor(data, [pair, { ...pair, creditId: 'credit-2' }]))).toThrow();
  });

  it('flags same-date same-amount ambiguous flows without inferring a pair', () => {
    const data = input([account('bank', 'CHECKING', '100'), account('other', 'CHECKING', '0')], [
      movement('out', 'EXPENSE', '20', { accountId: 'bank' }),
      movement('in', 'INCOME', '20', { accountId: 'other' }),
    ]);
    const out = wealthLedger(data);
    expect(out.entries).toHaveLength(2);
    expect(out.issues).toContain('Há débitos e créditos de mesmo valor e data em contas distintas. Confira os pares antes de usar o fluxo.');
  });

  it('reports a one-cent reconciliation difference on the affected account', () => {
    const out = wealthLedger(input([account('bank', 'CHECKING', '0', '0.01')], []));
    expect(out.accounts[0].difference).toBe('0.01');
    expect(out.issues).toContain('Diferença em bank. Confira o saldo inicial e os movimentos.');
  });
});

it('does not presume a principal split or treat an unpaired loan credit as income', () => {
  const data = input([account('bank', 'CHECKING', '200', '100'), account('loan', 'LOAN', '-150', '-40')], [
    movement('transfer', 'TRANSFER', '100', { transferFromId: 'bank', transferToId: 'loan' }),
    movement('unknown', 'INCOME', '10', { accountId: 'loan' }),
  ]);
  expect(wealthLedger(data).totals[0]).toMatchObject({
    principal: '0.00', interest: '0.00', unsplitDebt: '100.00', pendingCredits: '10.00', income: '0.00',
  });
});

it('matches an acquisition at cost only once without treating it as consumption or market value', () => {
  const data = {
    ...input([account('bank', 'CHECKING', '100', '80')], [movement('buy', 'EXPENSE', '20', { accountId: 'bank' })]),
    investments: [{ id: 'p', name: 'Cota', accountId: 'bank', acquisitionCurrency: 'BRL', acquisitionDate: date, totalInvested: D('20') }],
  };
  const version = wealthLedger(data).version;
  expect(wealthLedger(data).totals[0]).toMatchObject({ pendingDebits: '20.00', expense: '0.00' });
  const link = { debitId: 'buy', positionId: 'p' };
  const preview = wealthLedger(data, { version, pairs: [], purchases: [link] });
  expect(preview.totals[0]).toMatchObject({ purchases: '20.00', expense: '0.00', closing: '80.00' });
  expect(preview.availablePurchases).toHaveLength(0);
  expect(() => wealthLedger(data, { version, pairs: [], purchases: [link, link] })).toThrow();
  data.investments[0].acquisitionCurrency = 'USD';
  expect(wealthLedger(data).availablePurchases).toHaveLength(0);
});

it('returns the as-of day and every holding, including a position paired to a purchase', () => {
  const data = {
    ...input([account('bank', 'CHECKING', '100', '80')], [movement('buy', 'EXPENSE', '20', { accountId: 'bank' })]),
    investments: [
      { id: 'paired', name: 'Cota pareada', accountId: 'bank', acquisitionCurrency: 'BRL', acquisitionDate: date, totalInvested: D('20') },
      { id: 'unpaired', name: 'Cota sem compra identificada', accountId: null, acquisitionCurrency: 'BRL', acquisitionDate: date, totalInvested: D('5') },
    ],
  };
  const base = wealthLedger(data);
  const out = wealthLedger(data, { version: base.version, pairs: [], purchases: [{ debitId: 'buy', positionId: 'paired' }] });
  expect(out).toMatchObject({
    asOf: data.day,
    holdings: [{ id: 'paired', name: 'Cota pareada' }, { id: 'unpaired', name: 'Cota sem compra identificada' }],
    coverageReady: true,
  });
});

it('requires accounts, an issue-free ledger, non-future acquisitions, and valid linked accounts for coverage', () => {
  const noAccounts = wealthLedger(input([], []));
  expect(noAccounts.coverageReady).toBe(false);

  const issue = wealthLedger(input([account('bank', 'CHECKING', '0', '0.01')], []));
  expect(issue.coverageReady).toBe(false);

  const base = input([account('bank', 'CHECKING', '0')], []);
  const future = { ...base, investments: [{ id: 'future', name: 'Futura', accountId: null,
    acquisitionCurrency: 'BRL', acquisitionDate: new Date('2026-08-01T12:00:00.000Z'), totalInvested: D('1') }] };
  expect(wealthLedger(future).coverageReady).toBe(false);

  const missingAccount = { ...base, investments: [{ id: 'missing', name: 'Sem conta', accountId: 'deleted',
    acquisitionCurrency: 'BRL', acquisitionDate: date, totalInvested: D('1') }] };
  expect(wealthLedger(missingAccount).coverageReady).toBe(false);

  const mismatchedAccount = { ...base, investments: [{ id: 'mismatch', name: 'Moeda divergente', accountId: 'bank',
    acquisitionCurrency: 'USD', acquisitionDate: date, totalInvested: D('1') }] };
  expect(wealthLedger(mismatchedAccount).coverageReady).toBe(false);
});
