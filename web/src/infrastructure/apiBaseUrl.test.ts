import { afterEach, describe, expect, it, vi } from 'vitest';
import { getApiBaseUrl } from './apiBaseUrl';

type TestWindow = Window & { __API_URL__?: string };

afterEach(() => {
  delete (window as TestWindow).__API_URL__;
  vi.unstubAllEnvs();
});

describe('getApiBaseUrl', () => {
  it('prioriza la URL de runtime y quita barras finales', () => {
    vi.stubEnv('VITE_API_URL', '/api/v1');
    (window as TestWindow).__API_URL__ =
      'https://apuntesuct-api.inf.uct.cl/api/v1///';

    expect(getApiBaseUrl()).toBe('https://apuntesuct-api.inf.uct.cl/api/v1');
  });

  it('usa VITE_API_URL de compilación cuando no hay configuración de runtime', () => {
    vi.stubEnv('VITE_API_URL', 'https://gateway.test/api/v1///');

    expect(getApiBaseUrl()).toBe('https://gateway.test/api/v1');
  });

  it('ignora una configuración de runtime vacía o con solo espacios', () => {
    vi.stubEnv('VITE_API_URL', '/api/v1');
    (window as TestWindow).__API_URL__ = '   ';

    expect(getApiBaseUrl()).toBe('/api/v1');
  });

  it('falla explícitamente si no hay URL configurada', () => {
    for (const value of ['', '   ']) {
      vi.stubEnv('VITE_API_URL', value);
      delete (window as TestWindow).__API_URL__;

      expect(() => getApiBaseUrl()).toThrow('VITE_API_URL');
    }
  });
});
