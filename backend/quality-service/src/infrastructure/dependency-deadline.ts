export async function withDependencyDeadline<T>(
  request: (signal: AbortSignal) => Promise<T>,
  callerSignal?: AbortSignal,
): Promise<T> {
  const controller = new AbortController();
  const abortFromCaller = () => controller.abort(callerSignal?.reason);
  if (callerSignal?.aborted) abortFromCaller();
  else callerSignal?.addEventListener('abort', abortFromCaller, { once: true });

  // El temporizador mantiene vivo el controlador hasta terminar de leer el cuerpo.
  const timer = setTimeout(() => controller.abort(), 1500);
  try {
    return await request(controller.signal);
  } finally {
    clearTimeout(timer);
    callerSignal?.removeEventListener('abort', abortFromCaller);
  }
}

export async function readDependencyBody(response: Response, signal: AbortSignal): Promise<string> {
  signal.throwIfAborted();
  if (!response.body) return '';

  const decoder = new TextDecoder();
  let text = '';
  // Al vencer el plazo, cancelar el stream incluso si fetch pierde su señal interna.
  await response.body.pipeTo(
    new WritableStream({
      write(chunk) {
        text += decoder.decode(chunk, { stream: true });
      },
    }),
    { signal },
  );
  return text + decoder.decode();
}
