import { Hono } from 'hono';
import { auth, createCsrfToken } from '../auth.js';
import { requireAuth, type AuthVariables } from '../middleware.js';

const token = new Hono<{ Variables: AuthVariables }>();

token.post('/', async (c) => {
    const body = await c.req.json().catch(() => null);

    if (!body || typeof body.email !== 'string' || typeof body.password !== 'string') {
        return c.json({ error: 'email and password are required' }, 400);
    }

    const result = await auth.api.signInEmail({
        body: { email: body.email, password: body.password },
        returnHeaders: true,
    }).catch(() => null);

    if (!result) {
        return c.json({ error: 'Invalid credentials' }, 401);
    }

    const setCookie = result.headers.get('set-cookie');
    if (setCookie) {
        c.header('Set-Cookie', setCookie);
    }

    return c.json({ success: true });
});

token.get('/csrf', requireAuth, (c) => {
    return c.json({ csrfToken: createCsrfToken(c.get('session').token) });
});

token.delete('/', requireAuth, async (c) => {
    await auth.api.revokeSession({
        body: { token: c.get('session').token },
        headers: c.req.raw.headers,
    }).catch(() => null);

    return c.json({ success: true });
});

export default token;
