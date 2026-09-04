import type { Context, Next } from 'hono';
import type { Session, User } from 'better-auth';
import { auth, isValidCsrfToken } from './auth.js';

export type AuthVariables = { user: User; session: Session };

export async function requireAuth(c: Context<{ Variables: AuthVariables }>, next: Next) {
    const session = await auth.api.getSession({ headers: c.req.raw.headers });
    if (!session) return c.json({ error: 'Unauthorized' }, 401);
    if (!['GET', 'HEAD', 'OPTIONS'].includes(c.req.method)) {
        const trustedOrigin = process.env.CORS_ORIGIN ?? process.env.ORIGIN;
        const origin = c.req.header('Origin');
        if (origin != null && origin !== trustedOrigin) {
            return c.json({ error: 'Invalid origin' }, 403);
        }
        if (!isValidCsrfToken(session.session.token, c.req.header('X-CSRF-Token'))) {
            return c.json({ error: 'Invalid CSRF token' }, 403);
        }
    }
    c.set('user', session.user);
    c.set('session', session.session);
    await next();
}
