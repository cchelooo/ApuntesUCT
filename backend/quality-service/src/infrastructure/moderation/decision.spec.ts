import { decision, outcomeFor, pageQuery, transitionFor } from './decision';
describe('Contrato de decisiones S3-04', () => {
  it('normaliza el motivo antes de calcular idempotencia', () =>
    expect(decision({ action: 'REJECT', expectedRevision: 1, reason: '  Incompleto  ' })).toEqual({
      action: 'REJECT',
      expectedRevision: 1,
      reason: 'Incompleto',
    }));
  it.each([
    { action: 'APPROVE', expectedRevision: 1 },
    { action: 'VERIFY', expectedRevision: 2 },
    { action: 'REJECT', expectedRevision: 1, reason: 'Incompleto' },
    { action: 'RETIRE', expectedRevision: 3, reason: 'Fuera de programa' },
    { action: 'REOPEN', expectedRevision: 4, reason: 'Revisión solicitada' },
    { action: 'REVOKE_VERIFICATION', expectedRevision: 5, reason: 'Dato obsoleto' },
  ])('acepta la acción válida %j', (body) => expect(decision(body)).toEqual(body));
  it.each([
    { action: ['APPROVE'], expectedRevision: 1 },
    { action: 'PUBLISH', expectedRevision: 1 },
    { action: 'REJECT', expectedRevision: 1 },
    { action: 'RETIRE', expectedRevision: 1 },
    { action: 'REOPEN', expectedRevision: 1 },
    { action: 'REVOKE_VERIFICATION', expectedRevision: 1 },
    { action: 'VERIFY', expectedRevision: 1, reason: ' ' },
    { action: 'APPROVE', expectedRevision: 0 },
    { action: 'APPROVE', expectedRevision: '1' },
    { action: 'APPROVE', expectedRevision: 1.5 },
    { action: 'APPROVE', expectedRevision: 1, status: 'PUBLISHED' },
    { action: 'APPROVE', expectedRevision: 1, reason: null },
    { action: 'REJECT', expectedRevision: 1, reason: 'x'.repeat(2001) },
  ])('rechaza solicitud inválida %j', (body) => expect(() => decision(body)).toThrow());
  it.each([
    ['APPROVE', 'PENDING_REVIEW', false, { status: 'PUBLISHED', verified: false }],
    ['REJECT', 'PENDING_REVIEW', false, { status: 'REJECTED', verified: false }],
    ['RETIRE', 'PUBLISHED', false, { status: 'RETIRED', verified: false }],
    ['REOPEN', 'REJECTED', false, { status: 'PENDING_REVIEW', verified: false }],
    ['REOPEN', 'RETIRED', false, { status: 'PENDING_REVIEW', verified: false }],
    ['VERIFY', 'PUBLISHED', false, { status: 'PUBLISHED', verified: true }],
    ['REVOKE_VERIFICATION', 'PUBLISHED', true, { status: 'PUBLISHED', verified: false }],
  ] as const)('%s desde %s (verified=%s) produce %j', (action, status, verified, effect) =>
    expect(transitionFor(action, { status, verified })).toEqual(effect),
  );
  it.each([
    ['APPROVE', 'PUBLISHED', false],
    ['APPROVE', 'REJECTED', false],
    ['APPROVE', 'RETIRED', false],
    ['REJECT', 'RETIRED', false],
    ['RETIRE', 'PENDING_REVIEW', false],
    ['RETIRE', 'REJECTED', false],
    ['REOPEN', 'PUBLISHED', false],
    ['REOPEN', 'PENDING_REVIEW', false],
    ['VERIFY', 'PENDING_REVIEW', false],
    ['VERIFY', 'PUBLISHED', true],
    ['VERIFY', 'RETIRED', false],
    ['REVOKE_VERIFICATION', 'PUBLISHED', false],
    ['REVOKE_VERIFICATION', 'PENDING_REVIEW', true],
  ] as const)('rechaza %s desde %s (verified=%s)', (action, status, verified) =>
    expect(transitionFor(action, { status, verified })).toBeNull(),
  );
  it('el recibo esperado depende de la acción, no del estado posterior', () => {
    expect(outcomeFor('RETIRE')).toEqual({ status: 'RETIRED', verified: false });
    expect(outcomeFor('REOPEN')).toEqual({ status: 'PENDING_REVIEW', verified: false });
    expect(outcomeFor('VERIFY')).toEqual({ status: 'PUBLISHED', verified: true });
  });
  it.each([
    { page: ['1', '2'] },
    { page: '' },
    { pageSize: '101' },
    { page: '2147483647', pageSize: '100' },
    { unknown: 'x' },
    { status: 'WITHDRAWN' },
  ])('rechaza paginación inválida %j', (q) => expect(() => pageQuery(q)).toThrow());
});
