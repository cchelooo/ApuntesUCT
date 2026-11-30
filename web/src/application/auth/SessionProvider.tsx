import { useEffect, useState, type ReactNode } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import type { LoginResponse } from '../../domain/auth/auth';
import { SessionContext } from './session';

export function SessionProvider({ children }: { children: ReactNode }) {
  const [current, setCurrent] = useState<{
    data: LoginResponse;
    expiresAt: number;
  } | null>(null);
  const [notice, setNotice] = useState('');
  const queryClient = useQueryClient();
  useEffect(() => {
    if (!current) return;
    const expire = () => {
      if (Date.now() < current.expiresAt) return;
      setCurrent(null);
      queryClient.clear();
      setNotice('Tu sesión expiró. Inicia sesión nuevamente.');
    };
    const timer = window.setInterval(expire, 1000);
    window.addEventListener('focus', expire);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener('focus', expire);
    };
  }, [current, queryClient]);
  return (
    <SessionContext.Provider
      value={{
        session: current?.data ?? null,
        notice,
        startSession: (data) => {
          queryClient.clear();
          setCurrent({ data, expiresAt: Date.now() + data.expiresIn * 1000 });
          setNotice('Inicio de sesión exitoso.');
        },
        logout: () => {
          setCurrent(null);
          queryClient.clear();
          setNotice('Sesión cerrada en este navegador.');
        },
      }}
    >
      {children}
    </SessionContext.Provider>
  );
}
