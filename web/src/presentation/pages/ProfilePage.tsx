import { useSession } from '../../application/auth/session';
import { Button } from '../components/Button';

export function ProfilePage() {
  const { session, logout } = useSession();
  if (!session) return null;
  return (
    <section className="mx-auto max-w-2xl space-y-4 p-6">
      <h1 className="text-3xl font-semibold">Perfil</h1>
      <dl className="space-y-2">
        <dt className="font-semibold">Nombre</dt>
        <dd>{session.user.name}</dd>
        <dt className="font-semibold">Correo institucional</dt>
        <dd>{session.user.email}</dd>
      </dl>
      <p>
        La sesión se mantiene mientras esta aplicación esté abierta. Al recargar
        tendrás que ingresar nuevamente.
      </p>
      <Button onClick={logout}>Cerrar sesión en este navegador</Button>
    </section>
  );
}
