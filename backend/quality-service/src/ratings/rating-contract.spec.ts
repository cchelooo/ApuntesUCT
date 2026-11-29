import { input, materialId, noPayload, noQuery } from './rating-contract';
describe('Contrato de calificaciones', () => {
  test.each([1, 5])('acepta extremo %s', (score) =>
    expect(input({ score })).toEqual({ score, comment: null }),
  );
  test.each([0, 6, 1.5, '5', null, undefined, true, NaN, Infinity])('rechaza score %s', (score) =>
    expect(() => input({ score })).toThrow(),
  );
  test.each([
    null,
    [],
    {},
    'text',
    { score: 3, userId: 'forged' },
    { score: 3, comment: 4 },
    { score: 3, comment: 'a'.repeat(2001) },
  ])('rechaza %j', (body) => expect(() => input(body)).toThrow());
  test('comentario: límite y reemplazo', () => {
    expect(input({ score: 2, comment: 'a'.repeat(2000) }).comment).toHaveLength(2000);
    expect(input({ score: 2, comment: null }).comment).toBeNull();
    expect(input({ score: 2, comment: '  texto  ' }).comment).toBe('  texto  ');
  });
  test('valida UUID', () => {
    expect(() => materialId('bad')).toThrow();
    expect(materialId('AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA')).toBe(
      'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
    );
  });
  test('rechaza parámetros y cuerpos inesperados', () => {
    expect(() => noQuery({ userId: 'x' })).toThrow();
    expect(() => noPayload({}, {}, '2')).toThrow();
    expect(() => noPayload(undefined, {})).not.toThrow();
  });
});
