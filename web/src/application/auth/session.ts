import { createContext, useContext } from 'react';
import type { LoginResponse } from '../../domain/auth/auth';
export interface SessionContextValue {
  session: LoginResponse | null;
  startSession: (response: LoginResponse) => void;
  logout: () => void;
  notice: string;
}
export const SessionContext = createContext<SessionContextValue | null>(null);
export function useSession() {
  const context = useContext(SessionContext);
  if (!context) throw new Error('SessionProvider is required');
  return context;
}
