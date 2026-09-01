import { Hono } from 'hono';
import { requireAuth, type AuthVariables } from '../middleware.js';
import { deleteTask, deleteTaskGroup, getTaskStatus, upsertTask, setTaskDone } from '../task_queries.js';
import { parseDateISOString } from '../utils.js';
import { TaskData, AlertInput, AlertType } from '../models.js';

async function parseAlertsForm(body: any): Promise<TaskData | null> {
    if (!body) return null;

    const taskId = body.taskId;
    if (typeof taskId !== 'string' || !taskId.trim()) return null;

    const text = body.text;
    if (typeof text !== 'string' || !text.trim()) return null;

    let dueAt: Date | null = null;
    if (typeof body.dueAt === 'string' && body.dueAt) {
        dueAt = parseDateISOString(body.dueAt);
        if (isNaN(dueAt.getTime())) {
            throw new Error('Invalid dueAt date format. Expected ISO 8601 string.');
        }
    }

    const rrule: string | null = dueAt !== null && typeof body.rrule === 'string' && body.rrule ? body.rrule : null;

    const color = typeof body.color === 'string' && body.color ? body.color : null;

    const collaboratorIds: string[] = Array.isArray(body.collaboratorIds)
        ? body.collaboratorIds.filter((id: unknown) => typeof id === 'string')
        : [];

    const manualRepeat = typeof body.manualRepeat === 'boolean' ? body.manualRepeat : false;

    const alerts: AlertInput[] = [];
    if (Array.isArray(body.alerts)) {
        for (const a of body.alerts) {
            if (typeof a.alertType !== 'string' || !Object.values(AlertType).includes(a.alertType)) {
                throw new Error('Invalid alertType. Expected "alarm", "gentle", or "silent".');
            }

            if (a?.type === 'absolute' && typeof a.alertAt === 'string') {
                const d = new Date(a.alertAt);
                if (!isNaN(d.getTime())) alerts.push({ type: 'absolute', alertAt: d, alertType: a.alertType });
            } else if (a?.type === 'relative' && typeof a.timeBefore === 'string') {
                alerts.push({ type: 'relative', timeBefore: a.timeBefore, alertType: a.alertType });
            }
        }
    }

    const recurringGroupId = typeof body.recurringGroupId === 'string' && body.recurringGroupId ? body.recurringGroupId : null;
    const timestamp = new Date(body.timestamp);

    return {
        taskId: taskId.trim(),
        text: text.trim(),
        rrule,
        color,
        collaboratorIds,
        alerts,
        dueAt: body.dueAt,
        recurringGroupId,
        manualRepeat,
        timestamp: isNaN(timestamp.getTime()) ? new Date() : timestamp
    };
}

const tasks = new Hono<{ Variables: AuthVariables }>();

tasks.use(requireAuth);

tasks.get('/:taskId/status', async (c) => {
    const user = c.get('user');
    const taskId = c.req.param('taskId');

    try {
        const { doneAt } = await getTaskStatus(user.id, taskId);
        return c.json({ done: doneAt !== null });
    } catch (e) {
        const message = e instanceof Error ? e.message : 'Unknown error';
        if (message === 'Task not found') return c.json({ error: message }, 404);
        if (message === 'Forbidden') return c.json({ error: message }, 403);
        console.error('[GET /api/tasks/:taskId/status] getTaskStatus failed:', e);
        return c.json({ error: message }, 500);
    }
});

tasks.post('/', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);
    const parsed = await parseAlertsForm(body);

    if (!parsed) {
        return c.json({ error: 'text is required' }, 400);
    }

    try {
        await upsertTask(user.id, parsed);
    } catch (e) {
        console.error('[POST /api/tasks] createTask failed:', e);
        const message = e instanceof Error ? e.message : 'Unknown error';
        if (message === 'Task not found') return c.json({ error: message }, 404);
        if (message === 'Forbidden') return c.json({ error: message }, 403);
        return c.json({ error: message }, 500);
    }

    return new Response(null, { status: 201 });
});

// Edit task text, rrule, dueAt and collaborators
tasks.put('/', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);
    const parsed = await parseAlertsForm(body);

    if (!parsed) {
        return c.json({ error: 'text is required' }, 400);
    }

    if (typeof body.taskId !== 'string' || !body.taskId.trim()) {
        return c.json({ error: 'taskId is required' }, 400);
    }

    try {
        await upsertTask(user.id, parsed);
    } catch (e) {
        console.error('[PUT /api/tasks] updateTask failed:', e);
        const message = e instanceof Error ? e.message : 'Unknown error';
        if (message === 'Forbidden') return c.json({ error: message }, 403);
        return c.json({ error: message }, 500);
    }

    return new Response(null, { status: 204 });
});

// Mark task as done / undone
tasks.patch('/', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);

    if (!body || typeof body.taskId !== 'string' || !body.taskId.trim()) {
        return c.json({ error: 'taskId is required' }, 400);
    }

    let doneAt: Date | null = null;
    if (typeof body.doneAt === 'string' && body.doneAt) {
        doneAt = new Date(body.doneAt);
        if (isNaN(doneAt.getTime())) {
            doneAt = null;
        }
    }

    try {
        await setTaskDone(user.id, body.taskId, doneAt);
    } catch (e) {
        console.error('[PATCH /api/tasks] setTaskDone failed:', e);
        const message = e instanceof Error ? e.message : 'Unknown error';
        if (message === 'Task not found') return c.json({ error: message }, 404);
        if (message === 'Forbidden') return c.json({ error: message }, 403);
        if (message === 'Task already done') return c.json({ error: message }, 409);
        return c.json({ error: message }, 500);
    }

    return new Response(null, { status: 204 });
});

tasks.delete('/', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);

    if (!body || typeof body.taskId !== 'string' || !body.taskId.trim()) {
        return c.json({ error: 'taskId is required' }, 400);
    }

    try {
        await deleteTask(user.id, body.taskId);
    } catch (e) {
        console.error('[DELETE /api/tasks] deleteTask failed:', e);
        const message = e instanceof Error ? e.message : 'Unknown error';
        if (message === 'Task not found') return c.json({ error: message }, 404);
        if (message === 'Forbidden') return c.json({ error: message }, 403);
        return c.json({ error: message }, 500);
    }

    return new Response(null, { status: 204 });
});

tasks.delete('/group', async (c) => {
    const user = c.get('user');
    const body = await c.req.json().catch(() => null);

    if (!body || typeof body.taskId !== 'string' || !body.taskId.trim()) {
        return c.json({ error: 'taskId is required' }, 400);
    }

    try {
        await deleteTaskGroup(user.id, body.taskId);
    } catch (e) {
        console.error('[DELETE /api/tasks/group] deleteTaskGroup failed:', e);
        const message = e instanceof Error ? e.message : 'Unknown error';
        if (message === 'Task not found') return c.json({ error: message }, 404);
        if (message === 'Forbidden') return c.json({ error: message }, 403);
        return c.json({ error: message }, 500);
    }

    return new Response(null, { status: 204 });
});

export default tasks;
