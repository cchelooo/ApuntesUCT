import { readDependencyBody } from './dependency-deadline';

describe('Lectura del cuerpo de una dependencia', () => {
  it('cancela el stream pendiente aunque el transporte no responda a la señal', async () => {
    const controller = new AbortController();
    const cancel = jest.fn();
    const response = new Response(
      new ReadableStream({
        start(stream) {
          stream.enqueue(new TextEncoder().encode('{'));
        },
        cancel,
      }),
    );
    const reason = new Error('Plazo agotado');

    const pending = readDependencyBody(response, controller.signal);
    controller.abort(reason);

    await expect(pending).rejects.toBe(reason);
    expect(cancel).toHaveBeenCalledWith(reason);
  });
});
