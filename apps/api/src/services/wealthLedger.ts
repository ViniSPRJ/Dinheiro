import { createHash } from 'node:crypto';
import { Prisma, type Account, type Transaction, type Investment } from '@prisma/client';
import { ConflictError } from '../middleware/errorHandler.js';
import { z } from 'zod';

const D = Prisma.Decimal.clone({ precision: 60 });
const id = z.string().min(1).max(128);
export const pairing = z.object({
  version: z.string().regex(/^[0-9a-f]{64}$/),
  purchases: z.array(z.object({ debitId: id, positionId: id }).strict()).max(200).optional(),
  pairs: z.array(z.object({ debitId: id, creditId: id,
    interest: z.string().regex(/^\d{1,13}\.\d{2}$/) }).strict()).max(200),
}).strict();
type AccountRow = Pick<Account, 'id'|'name'|'type'|'currency'|'currentBalance'|'initialBalance'>;
type Movement = Pick<Transaction, 'id'|'date'|'amount'|'description'|'type'|'status'|'isPending'|'accountId'|'transferFromId'|'transferToId'>;
type Position = Pick<Investment, 'name'|'id'|'accountId'|'acquisitionCurrency'|'totalInvested'|'acquisitionDate'>;
type Entry = { id: string; date: string; description: string; currency: string; kind: string;
  from: string | null; to: string | null; amount: string; interest: string; creditId?: string; positionId?: string };
const stale = () => new ConflictError('O histórico mudou ou o par é incompatível. Recarregue as contas.');

export function wealthLedger(input: {
  owner: string; day: string; excludedBalances?: number; accounts: AccountRow[]; movements: Movement[]; investments: Position[];
}, review?: z.infer<typeof pairing>) {
  const version = createHash('sha256').update(JSON.stringify(input)).digest('hex');
  if (review && review.version !== version) throw stale();
  const issues = new Set<string>();
  if (input.excludedBalances) issues.add('Há saldo em conta arquivada ou inativa. Confira antes de fechar.');
  const byId = new Map<string, AccountRow>();
  const expected = new Map<string, Prisma.Decimal>();
  for (const account of input.accounts) {
    if (!['BRL','USD'].includes(account.currency)) {
      issues.add('Há conta em moeda não suportada fora dos saldos.');
      continue;
    }
    byId.set(account.id, account);
    expected.set(account.id, new D(account.initialBalance));
  }
  const rows = new Map<string, Entry>();
  for (const m of input.movements) {
    const date = m.date.toISOString().slice(0, 10);
    if (m.isPending || m.status === 'PENDING' || date > input.day) {
      issues.add('Movimentos pendentes ou futuros ficaram fora do saldo esperado.');
      continue;
    }
    const transfer = m.type === 'TRANSFER';
    const from = transfer ? m.transferFromId : m.type === 'EXPENSE' ? m.accountId : null;
    const to = transfer ? m.transferToId : m.type === 'INCOME' ? m.accountId : null;
    if (!m.amount.gt(0) || (transfer ? (!from || !to || from === to || m.accountId)
      : (!m.accountId || m.transferFromId || m.transferToId)) ||
        (from && !byId.has(from)) || (to && !byId.has(to))) {
      issues.add('Há movimentos sem vínculo válido com contas ativas. Confira a cobertura.');
      continue;
    }
    const currency = byId.get((from ?? to)!)!.currency;
    if (to && byId.get(to)!.currency !== currency) {
      issues.add('Transferência entre moedas sem contravalor documentado. Confira os dois saldos.');
      continue;
    }
    if (from) expected.set(from, expected.get(from)!.minus(m.amount));
    if (to) expected.set(to, expected.get(to)!.plus(m.amount));
    rows.set(m.id, { id: m.id, date, description: m.description, currency, from, to,
      kind: '', amount: m.amount.toFixed(2), interest: '0.00' });
  }

  // Pair only by explicit evidence. This reclassifies flow without changing either account.
  for (const pair of review?.pairs ?? []) {
    const debit = rows.get(pair.debitId), credit = rows.get(pair.creditId);
    const interest = new D(pair.interest);
    if (!debit?.from || debit.to || !credit?.to || credit.from || debit.from === credit.to ||
        debit.currency !== credit.currency || debit.date !== credit.date ||
        !interest.plus(credit.amount).eq(debit.amount) ||
        (interest.gt(0) && byId.get(credit.to)!.type !== 'LOAN')) throw stale();
    debit.to = credit.to;
    debit.creditId = credit.id;
    debit.interest = interest.toFixed(2);
    debit.description += ' ↔ ' + credit.description;
    rows.delete(credit.id);
  }

  const available = new Map(input.investments.flatMap(p => {
    const date = p.acquisitionDate.toISOString().slice(0, 10);
    if (!p.accountId || !p.acquisitionCurrency || byId.get(p.accountId)?.currency !== p.acquisitionCurrency ||
        date > input.day || !p.totalInvested.gt(0)) return [];
    return [[p.id, { id: p.id, name: p.name, date, currency: p.acquisitionCurrency,
      accountId: p.accountId, cost: p.totalInvested.toFixed(2) }] as const];
  }));
  for (const link of review?.purchases ?? []) {
    const debit = rows.get(link.debitId);
    const position = available.get(link.positionId);
    if (!position || !debit || debit.positionId || debit.to || debit.from !== position.accountId ||
        debit.currency !== position.currency || debit.amount !== position.cost || debit.date !== position.date) throw stale();
    debit.positionId = position.id;
    debit.description += ' ↔ ' + position.name;
    available.delete(position.id);
  }

  const entries = [...rows.values()];
  const accounts = [...byId.values()].map(a => {
    const value = expected.get(a.id)!;
    const difference = new D(a.currentBalance).minus(value);
    if (!difference.isZero()) issues.add('Diferença em ' + a.name + '. Confira o saldo inicial e os movimentos.');
    return { id: a.id, name: a.name, kind: a.type, currency: a.currency,
      opening: a.initialBalance.toFixed(2), closing: a.currentBalance.toFixed(2),
      expected: value.toFixed(2), difference: difference.toFixed(2) };
  });
  const totals = [...new Set(accounts.map(a => a.currency))].map(currency => {
    const own = accounts.filter(a => a.currency === currency);
    const sum = (key: 'opening'|'closing'|'difference') => own.reduce((n,a) => n.plus(a[key]), new D(0)).toFixed(2);
    let income = new D(0), expense = new D(0), internal = new D(0), card = new D(0);
    let principal = new D(0), interest = new D(0), purchases = new D(0);
    let pendingCredits = new D(0), pendingDebits = new D(0), unsplitDebt = new D(0);
    const purchaseKeys = new Set([...available.values()].filter(p => p.currency === currency)
      .map(p => JSON.stringify([p.accountId, p.date, p.cost])));
    // Keep the two smallest credits to distinct loans per day. A debit cannot
    // be paired to its own account, so only one candidate can be excluded.
    const loans = new Map<string, Entry[]>();
    const debits = new Map<string, Set<string>>();
    const credits = new Map<string, Set<string>>();
    for (const e of entries) {
      if (e.currency !== currency || e.positionId || (e.from && e.to)) continue;
      if (e.to && byId.get(e.to)!.type === 'LOAN') {
        const candidates = [...(loans.get(e.date) ?? []), e]
          .sort((a, b) => new D(a.amount).cmp(b.amount));
        loans.set(e.date, candidates.filter((c, i) => i === candidates.findIndex(a => a.to === c.to)).slice(0, 2));
      }
      const key = e.date + ':' + e.amount;
      const side = e.from ? debits : credits;
      const ids = side.get(key) ?? new Set<string>();
      ids.add((e.from ?? e.to)!);
      side.set(key, ids);
    }
    for (const e of entries) {
      if (e.currency !== currency) continue;
      const source = e.from && byId.get(e.from)!.type;
      const target = e.to && byId.get(e.to)!.type;
      if (e.from && e.to) {
        if (target === 'CREDIT_CARD') {
          card = card.plus(e.amount);
          e.kind = 'Pagamento de fatura';
        } else if (target === 'LOAN' && !e.creditId) {
          unsplitDebt = unsplitDebt.plus(e.amount);
          e.kind = 'Dívida sem composição';
          issues.add('Transferência para empréstimo sem comprovante de principal e juros. Composição pendente.');
        } else if (target === 'LOAN') {
          principal = principal.plus(e.amount).minus(e.interest);
          interest = interest.plus(e.interest);
          expense = expense.plus(e.interest);
          e.kind = 'Pagamento de dívida';
        } else {
          internal = internal.plus(e.amount);
          e.kind = target === 'INVESTMENT' ? 'Transferência para investimento' : 'Transferência interna';
        }
      } else if (e.positionId) {
        purchases = purchases.plus(e.amount);
        e.kind = 'Compra de investimento';
      } else if (e.from) {
        const ids = credits.get(e.date + ':' + e.amount);
        const loan = loans.get(e.date)?.some(c => c.to !== e.from && new D(c.amount).lt(e.amount));
        const purchase = purchaseKeys.has(JSON.stringify([e.from, e.date, e.amount]));
        if (loan || purchase || (ids && (ids.size > 1 || !ids.has(e.from)))) {
          pendingDebits = pendingDebits.plus(e.amount);
          e.kind = 'Saída a conferir';
          if (loan) issues.add('Possível pagamento de empréstimo. Confirme o principal e os juros.');
          if (purchase) issues.add('Possível compra de investimento. Confira a posição antes de classificar a saída.');
          if (ids && (ids.size > 1 || !ids.has(e.from))) {
            issues.add('Há débitos e créditos de mesmo valor e data em contas distintas. Confira os pares antes de usar o fluxo.');
          }
        } else {
          expense = expense.plus(e.amount);
          e.kind = source === 'CREDIT_CARD' ? 'Compra no cartão' : 'Saída';
        }
      } else {
        const ids = debits.get(e.date + ':' + e.amount);
        const liability = target === 'LOAN' || target === 'CREDIT_CARD';
        if (liability || (ids && (ids.size > 1 || !ids.has(e.to!)))) {
          pendingCredits = pendingCredits.plus(e.amount);
          e.kind = 'Entrada a conferir';
          if (liability) issues.add('Crédito em dívida ou cartão sem par. Verifique se é pagamento ou estorno.');
        } else {
          income = income.plus(e.amount);
          e.kind = 'Entrada';
        }
      }
    }
    return { currency, opening: sum('opening'), closing: sum('closing'), difference: sum('difference'),
      pendingCredits: pendingCredits.toFixed(2), pendingDebits: pendingDebits.toFixed(2), unsplitDebt: unsplitDebt.toFixed(2),
      purchases: purchases.toFixed(2), income: income.toFixed(2), expense: expense.toFixed(2), internalTransfers: internal.toFixed(2),
      cardPayments: card.toFixed(2), principal: principal.toFixed(2), interest: interest.toFixed(2) };
  });
  const positions = input.investments.map(p => {
    const account = p.accountId && byId.get(p.accountId);
    const cost = ['BRL','USD'].includes(p.acquisitionCurrency ?? '')
      ? p.acquisitionCurrency + ' ' + p.totalInvested.toFixed(2) : 'moeda desconhecida';
    return p.name + ' · custo ' + cost + ' · ' + (account ? account.name : 'sem conta ativa');
  });
  const futureAcquisition = input.investments.some(p => p.acquisitionDate.toISOString().slice(0, 10) > input.day);
  const invalidLinkedAccount = input.investments.some(p => p.accountId !== null && p.accountId !== undefined &&
    (!byId.has(p.accountId) || (p.acquisitionCurrency !== null && p.acquisitionCurrency !== undefined &&
      byId.get(p.accountId)!.currency !== p.acquisitionCurrency)));
  if (futureAcquisition) issues.add('Há posições com data de aquisição futura.');
  if (invalidLinkedAccount) issues.add('Confira a conta vinculada e a moeda de aquisição das posições.');
  // Missing evidence below can be supplied explicitly in the review sheet.
  const coverageReady = accounts.length > 0 && issues.size === 0;
  if (positions.length) issues.add('Custos de aquisição não são preços de mercado. Posições fora da soma para evitar dupla contagem.');
  if (!accounts.some(a => a.kind === 'LOAN' || a.kind === 'CREDIT_CARD')) issues.add('Ausência de passivos não confirmada.');
  return { version, asOf: input.day, accounts, entries, totals, positions,
    holdings: input.investments.map(({ id, name, accountId }) => ({
      id, name, brokerageId: accountId && byId.get(accountId)?.type === 'INVESTMENT' ? accountId : undefined,
    })), coverageReady,
    availablePurchases: [...available.values()], issues: [...issues] };
}
