import { Readable } from 'node:stream';
import { fault } from './service-assertion';

const INITIAL_TIMEOUT_MS = 4000;
const IDLE_TIMEOUT_MS = 4000;

/** Sin plazo total: sólo espera inicial y lecturas remotas sin progreso. */
export async function privateDownload(
  open: (signal: AbortSignal) => Promise<Response>,
  clientSignal?: AbortSignal,
  timeouts = { initialMs: INITIAL_TIMEOUT_MS, idleMs: IDLE_TIMEOUT_MS },
) {
  const abort = new AbortController();
  let stream: Readable | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  const clear = () => {
    clearTimeout(timer);
    timer = undefined;
  };
  const stop = (error: Error) => {
    clear();
    abort.abort(error);
    stream?.destroy(error);
  };
  const disconnected = () => stop(new Error('Cliente desconectado.'));
  const arm = (ms: number, message: string) => {
    clear();
    timer = setTimeout(() => stop(fault(503, 'DEPENDENCY_UNAVAILABLE', message)), ms);
    timer.unref();
  };
  const cleanup = () => {
    clear();
    clientSignal?.removeEventListener('abort', disconnected);
  };
  clientSignal?.addEventListener('abort', disconnected, { once: true });
  if (clientSignal?.aborted) disconnected();
  try {
    abort.signal.throwIfAborted();
    arm(timeouts.initialMs, 'Material no inició la descarga a tiempo.');
    const response = await open(abort.signal);
    clear(); // El plazo inicial nunca queda asociado a la lectura del cuerpo.
    abort.signal.throwIfAborted();
    const mime = response.headers.get('content-type');
    const length = response.headers.get('content-length');
    const disposition = response.headers.get('content-disposition');
    if (
      !response.body ||
      !mime ||
      !length ||
      !/^\d+$/.test(length) ||
      !Number.isSafeInteger(Number(length)) ||
      !disposition?.startsWith('attachment;')
    ) {
      await response.body?.cancel();
      throw fault(502, 'DEPENDENCY_INVALID_RESPONSE', 'Archivo inválido.');
    }
    const reader = response.body.getReader();
    async function* chunks() {
      let received = 0;
      try {
        while (true) {
          abort.signal.throwIfAborted();
          // Sólo cuenta el tiempo esperando al origen, no el backpressure del cliente.
          arm(timeouts.idleMs, 'La descarga de Material dejó de enviar datos.');
          const next = await reader.read();
          clear();
          abort.signal.throwIfAborted();
          if (next.done) {
            if (received !== Number(length))
              throw fault(502, 'DEPENDENCY_INVALID_RESPONSE', 'Archivo incompleto.');
            return;
          }
          if (next.value.byteLength === 0) continue;
          received += next.value.byteLength;
          if (received > Number(length))
            throw fault(502, 'DEPENDENCY_INVALID_RESPONSE', 'Longitud de archivo inválida.');
          yield next.value;
        }
      } finally {
        cleanup();
        await reader.cancel().catch(() => undefined);
        reader.releaseLock();
      }
    }
    stream = Readable.from(chunks(), { objectMode: false });
    // Destruir el stream cancela fetch incluso si hay una lectura pendiente.
    stream.once('close', () => {
      cleanup();
      abort.abort();
      void reader.cancel().catch(() => undefined);
    });
    return { stream, mime, length: Number(length), disposition };
  } catch (error) {
    cleanup();
    abort.abort();
    throw error;
  }
}
