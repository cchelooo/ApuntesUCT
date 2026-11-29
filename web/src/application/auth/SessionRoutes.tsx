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
  if (session?.user.role === 'MODERATOR' || session?.user.role === 'ADMIN') {
    return <Outlet />;
  }
  return (
    <section className="mx-auto max-w-2xl space-y-3 px-4 py-12">
      <h1 className="text-2xl font-semibold text-uct-navy">
        Acceso restringido
      </h1>
      <p role="alert" className="text-catalog-ink">
        Solo usuarios moderadores o administradores pueden acceder a esta
        sección.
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
