import { decision, outcomeFor, transitionFor } from './decision';

describe('Contrato interno de decisiones en Material (S3-04)', () => {
  it.each([
    { action: 'APPROVE', expectedRevision: 1 },
    { action: 'VERIFY', expectedRevision: 2 },
    { action: 'REJECT', expectedRevision: 1, reason: 'Incompleto' },
    { action: 'RETIRE', expectedRevision: 3, reason: 'Fuera de programa' },
    { action: 'REOPEN', expectedRevision: 4, reason: 'Revisión solicitada' },
    { action: 'REVOKE_VERIFICATION', expectedRevision: 5, reason: 'Dato obsoleto' },
  ])('acepta %j', (body) => expect(decision(body)).toEqual(body));

  it.each([
    { action: 'RETIRE', expectedRevision: 1 },
    { action: 'REOPEN', expectedRevision: 1, reason: '' },
    { action: 'REVOKE_VERIFICATION', expectedRevision: 1 },
    { action: 'REJECT', expectedRevision: 1 },
    { action: 'PUBLISH', expectedRevision: 1 },
    { action: 'APPROVE', expectedRevision: 1, verified: true },
  ])('rechaza %j', (body) => expect(() => decision(body)).toThrow());

  it.each([
    ['APPROVE', 'PENDING_REVIEW', false, 'PUBLISHED', false],
    ['REJECT', 'PENDING_REVIEW', true, 'REJECTED', false],
    ['RETIRE', 'PUBLISHED', false, 'RETIRED', false],
    ['REOPEN', 'REJECTED', false, 'PENDING_REVIEW', false],
    ['REOPEN', 'RETIRED', false, 'PENDING_REVIEW', false],
    ['VERIFY', 'PUBLISHED', false, 'PUBLISHED', true],
    ['REVOKE_VERIFICATION', 'PUBLISHED', true, 'PUBLISHED', false],
  ] as const)(
    '%s aplica sobre %s/verified=%s',
    (action, status, verified, expectedStatus, expectedVerified) => {
      expect(transitionFor(action, { status, verified })).toEqual({
        status: expectedStatus,
        verified: expectedVerified,
      });
      expect(outcomeFor(action)).toEqual({ status: expectedStatus, verified: expectedVerified });
    },
  );

  it.each([
    ['APPROVE', 'PUBLISHED', false],
    ['REJECT', 'RETIRED', false],
    ['RETIRE', 'PENDING_REVIEW', false],
    ['REOPEN', 'PUBLISHED', true],
    ['VERIFY', 'PUBLISHED', true],
    ['REVOKE_VERIFICATION', 'PUBLISHED', false],
  ] as const)('no aplica %s sobre %s/verified=%s', (action, status, verified) =>
    expect(transitionFor(action, { status, verified })).toBeNull(),
  );
});
