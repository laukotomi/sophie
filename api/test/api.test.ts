import { describe, expect, it } from 'vitest';
import { loginTestUser, request, requestJson, TEST_USER1 } from './harness.js';

describe('API integration (in-process)', () => {
    it('returns health status', async () => {
        const res = await request('/healthz');
        const body = await res.json();

        expect(res.status).toBe(200);
        expect(body).toEqual({ status: 'ok' });
    });

    it('validates token input payload', async () => {
        const res = await requestJson('/api/token', {
            method: 'POST',
            body: { email: 'x@example.com' },
        });

        const body = await res.json();

        expect(res.status).toBe(400);
        expect(body).toEqual({ error: 'email and password are required' });
    });

    it('rejects authenticated mutations without a CSRF token', async () => {
        const session = await loginTestUser(TEST_USER1);
        const res = await request('/api/tasks', {
            method: 'DELETE',
            headers: {
                cookie: session.cookie,
                'content-type': 'application/json',
            },
            body: JSON.stringify({ taskId: 'any-task-id' }),
        });

        expect(res.status).toBe(403);
        expect(await res.json()).toEqual({ error: 'Invalid CSRF token' });
    });
});
