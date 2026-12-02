import { canModerate } from '../../domain/moderation/moderation';
import { useSession } from '../../application/auth/session';
import { Alert } from '../components/Alert';
import { Link, Outlet } from 'react-router-dom';

export function MainLayout() {
  const { session, logout, notice } = useSession();
  return (
    <div className="flex min-h-screen flex-col bg-catalog-bg">
      <a
        className="skip-link"
        href="#main-content"
        onClick={() => document.getElementById('main-content')?.focus()}
      >
        Saltar al contenido
      </a>
      <header className="flex flex-wrap items-center justify-between border-b-4 border-uct-yellow bg-catalog-paper px-4 py-3 sm:px-6">
        <Link
          to="/"
          className="font-display text-xl font-bold text-catalog-ink shrink-0"
        >
          ApuntesUCT
        </Link>
        <nav
          aria-label="Navegación principal"
          className="main-navigation mt-3 grid w-full grid-cols-2 items-center gap-1 text-center sm:mt-0 sm:flex sm:w-auto sm:flex-wrap sm:justify-end sm:gap-6"
        >
          <Link
            to="/materials/upload"
            className="col-span-2 mb-2 inline-flex min-h-11 items-center justify-center rounded-xl bg-uct-blue px-4 py-2 text-sm font-semibold text-white hover:bg-uct-blueDark focus:outline-hidden focus:ring-2 focus:ring-uct-sky focus:ring-offset-2 sm:mb-0"
          >
            Subir material
          </Link>
          <Link
            to="/catalog"
            className="p-1.5 sm:p-2 text-xs sm:text-sm font-medium text-catalog-ink/80 hover:text-catalog-ink focus:outline-hidden focus:ring-2 focus:ring-catalog-primary rounded-xs"
          >
            Catálogo
          </Link>
          <Link
            to="/search"
            className="p-1.5 sm:p-2 text-xs sm:text-sm font-medium text-catalog-ink/80 hover:text-catalog-ink focus:outline-hidden focus:ring-2 focus:ring-catalog-primary rounded-xs"
          >
            Búsqueda
          </Link>
          <Link
            to="/library"
            className="p-1.5 sm:p-2 text-xs sm:text-sm font-medium text-catalog-ink/80 hover:text-catalog-ink focus:outline-hidden focus:ring-2 focus:ring-catalog-primary rounded-xs"
          >
            Biblioteca
          </Link>
          <Link
            to={session ? '/profile' : '/login'}
            className="p-1.5 sm:p-2 text-xs sm:text-sm font-medium text-catalog-ink/80 hover:text-catalog-ink focus:outline-hidden focus:ring-2 focus:ring-catalog-primary rounded-xs"
          >
            {session ? 'Perfil' : 'Ingresar'}
          </Link>
          {session?.user.active && canModerate(session.user.role) && (
            <Link to="/moderation">Moderación</Link>
          )}
          {session ? (
            <button type="button" onClick={logout}>
              Cerrar sesión
            </button>
          ) : (
            <Link to="/register">Crear cuenta</Link>
          )}
        </nav>
      </header>

      <main id="main-content" tabIndex={-1} className="min-w-0 flex-1 w-full">
        {notice && <Alert variant="info" message={notice} />}
        <Outlet />
      </main>

      <footer className="mt-auto border-t border-catalog-line bg-catalog-paper px-4 py-6">
        <div className="mx-auto flex max-w-5xl flex-col items-center justify-between gap-4 text-center sm:flex-row sm:text-left">
          <div className="flex flex-col gap-1">
            <span className="font-display text-base font-bold text-catalog-ink">
              ApuntesUCT
            </span>
            <small className="text-xs text-catalog-ink/70">
              © 2026 ApuntesUCT · Comunidad académica y repositorio
              colaborativo.
            </small>
          </div>
          <div className="flex flex-wrap items-center justify-center gap-4 text-xs font-medium text-catalog-ink/70">
            <Link
              to="/catalog"
              className="hover:text-catalog-ink hover:underline"
            >
              Catálogo
            </Link>
            <Link
              to="/library"
              className="hover:text-catalog-ink hover:underline"
            >
              Biblioteca
            </Link>
            <Link
              to="/search"
              className="hover:text-catalog-ink hover:underline"
            >
              Búsqueda
            </Link>
            <Link
              to={session ? '/profile' : '/login'}
              className="hover:text-catalog-ink hover:underline"
            >
              {session ? 'Perfil' : 'Ingresar'}
            </Link>
          </div>
        </div>
      </footer>
    </div>
  );
}
