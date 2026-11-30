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
export function RequireModerator() {
  const { session } = useSession();
  return session && ['MODERATOR', 'ADMIN'].includes(session.user.role) ? (
    <Outlet />
  ) : (
    <section className="mx-auto max-w-2xl p-8 text-center">
      <h1 className="text-2xl font-semibold">Acceso restringido</h1>
      <p className="mt-3 text-sm text-catalog-ink/70">
        Esta sección está disponible solo para moderadores y administradores.
      </p>
    </section>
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
