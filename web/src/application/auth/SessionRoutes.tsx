import { Navigate, Outlet, useLocation } from 'react-router-dom';
import { useSession } from './session';
export function RequireSession() {
  const { session } = useSession();
  const location = useLocation();
  return session ? (
    <Outlet />
  ) : (
    <Navigate
      to="/login"
      state={{ from: location.pathname + location.search }}
      replace
    />
  );
}
export function GuestOnly() {
  const { session } = useSession();
  const location = useLocation();
  const from: unknown = location.state?.from;
  const destination =
    typeof from === 'string' &&
    from.startsWith('/') &&
    !from.startsWith('//') &&
    !/^\/(login|register)([/?#]|$)/.test(from)
      ? from
      : '/profile';
  return session ? <Navigate to={destination} replace /> : <Outlet />;
}
