export interface PublicUser {
  id: string;
  name: string;
  email: string;
  role: 'STUDENT' | 'MODERATOR' | 'ADMIN';
  active: boolean;
}
export interface Credentials {
  email: string;
  password: string;
}
export interface Registration extends Credentials {
  name: string;
}
export interface LoginResponse {
  accessToken: string;
  tokenType: 'Bearer';
  expiresIn: number;
  user: PublicUser;
}
export const normalizeEmail = (email: string) => email.trim().toLowerCase();
export const isInstitutionalEmail = (email: string) =>
  email.length <= 254 && /^[^\s@]+@(uct\.cl|alu\.uct\.cl)$/.test(email);
