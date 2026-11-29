import { getApiBaseUrl } from '../apiBaseUrl';
import type {
  Credentials,
  Registration,
  LoginResponse,
  PublicUser,
} from '../../domain/auth/auth';

export class AuthUserError extends Error {}

async function post(
  operation: 'login' | 'register',
  body: Credentials | Registration
): Promise<unknown> {
  const url = `${getApiBaseUrl()}/auth/${operation}`;
  let response: Response;
  try {
    response = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });
  } catch {
    throw new AuthUserError(
      'No se pudo conectar con el servidor. Revisa tu conexión e inténtalo nuevamente.'
    );
  }
  if (response.status === 400)
    throw new AuthUserError(
      'Los datos ingresados no son válidos. Revisa tu correo y contraseña.'
    );
  if (response.status === 401)
    throw new AuthUserError('El correo o la contraseña no son correctos.');
  if (response.status === 409)
    throw new AuthUserError(
      'Ya existe una cuenta con este correo. Puedes iniciar sesión.'
    );
  if (response.status === 502 || response.status === 503)
    throw new AuthUserError(
      'El servicio de autenticación no está disponible. Inténtalo nuevamente más tarde.'
    );
  if (!response.ok)
    throw new AuthUserError(
      operation === 'login'
        ? 'No fue posible iniciar sesión. Inténtalo nuevamente más tarde.'
        : 'No fue posible crear la cuenta. Inténtalo nuevamente más tarde.'
    );
  return response.json();
}
function isUser(value: unknown): value is PublicUser {
  if (!value || typeof value !== 'object') return false;
  const user = value as PublicUser;
  return (
    typeof user.id === 'string' &&
    !!user.id &&
    typeof user.name === 'string' &&
    typeof user.email === 'string' &&
    ['STUDENT', 'MODERATOR', 'ADMIN'].includes(user.role) &&
    typeof user.active === 'boolean'
  );
}
export const authApi = {
  async login(credentials: Credentials): Promise<LoginResponse> {
    const data = (await post('login', credentials)) as LoginResponse | null;
    if (
      !data ||
      typeof data.accessToken !== 'string' ||
      !data.accessToken ||
      data.tokenType !== 'Bearer' ||
      !Number.isSafeInteger(data.expiresIn) ||
      data.expiresIn <= 0 ||
      !isUser(data.user) ||
      !data.user.active
    ) {
      throw new Error('Invalid login response');
    }
    return data;
  },
  async register(input: Registration): Promise<{ user: PublicUser }> {
    const data = (await post('register', input)) as { user: PublicUser } | null;
    if (!data || !isUser(data.user))
      throw new Error('Invalid registration response');
    return data;
  },
};
