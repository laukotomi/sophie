import { describe, expect, it } from 'vitest';
import { randomUUID } from 'node:crypto';
import { type AuthenticatedSession, loginTestUser, requestJson, TEST_USER1, TEST_USER2 } from './harness';
import { count, eq } from 'drizzle-orm';
import { task as taskTable } from '../src/db/schema';
import { TaskData } from '../src/models';
import { db } from '../src/db';

describe('Task API integration', () => {
    it('rejects unauthenticated task writes', async () => {
        const res = await requestJson('/api/tasks', {
            method: 'POST',
        });

        const body = await res.json();

        expect(res.status).toBe(401);
        expect(body).toEqual({ error: 'Unauthorized' });
    });

    it('can delete a non-existent task without error', async () => {
        const session = await loginTestUser(TEST_USER1);
        await deleteTask(false, session, 'non-existent-task-id');
    });

    it('can delete a non-existent task group without error', async () => {
        const session = await loginTestUser(TEST_USER1);
        await deleteTask(true, session, 'non-existent-task-id');
    });

    it('can create a task', async () => {
        const session = await loginTestUser(TEST_USER1);
        await createTaskForUser(session);
    });

    it('cannot delete a task that belongs to another user', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const task = await createTaskForUser(session1);

        const res = await requestJson('/api/tasks', {
            session: session2,
            method: 'DELETE',
            body: { taskId: task.taskId },
        });

        expect(res.status).toBe(403);
    });

    it('cannot delete a task group that belongs to another user', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const task = await createTaskForUser(session1);

        const res = await requestJson('/api/tasks/group', {
            session: session2,
            method: 'DELETE',
            body: { taskId: task.taskId },
        });

        expect(res.status).toBe(403);
    });

    it('can delete its own task', async () => {
        const session = await loginTestUser(TEST_USER1);
        const task = await createTaskForUser(session);

        await deleteTask(false, session, task.taskId);
    });

    it('can delete its own task group', async () => {
        const session = await loginTestUser(TEST_USER1);
        const taskId = randomUUID();
        const task = await createTaskForUser(session, {
            taskId,
            recurringGroupId: taskId,
        });
        await createTaskForUser(session, {
            recurringGroupId: taskId,
        });

        await deleteTask(true, session, task.taskId);
    });

    it('can set task done and undone', async () => {
        const session = await loginTestUser(TEST_USER1);
        const task = await createTaskForUser(session);

        await setTaskDone(session, task.taskId, new Date());
        await setTaskDone(session, task.taskId, null);
    });

    it('can set task done and undone when collaborator', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const task = await createTaskForUser(session1, {
            collaboratorIds: [TEST_USER2.id],
        });

        await setTaskDone(session2, task.taskId, new Date());
        await setTaskDone(session2, task.taskId, null);
    });

    it('keeps the owner when a collaborator creates the next recurring task', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const taskId = randomUUID();
        const task = await createTaskForUser(session1, {
            taskId,
            recurringGroupId: taskId,
            collaboratorIds: [TEST_USER2.id],
        }, TEST_USER1.id);

        await createTaskForUser(session2, {
            recurringGroupId: task.taskId,
            collaboratorIds: [TEST_USER2.id],
        }, TEST_USER1.id);
    });

    it('rejects creating the next recurring task without collaborator access', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const taskId = randomUUID();
        const task = await createTaskForUser(session1, {
            taskId,
            recurringGroupId: taskId,
        });
        const nextTask = buildTaskData({
            recurringGroupId: task.taskId,
        });

        const res = await requestJson('/api/tasks', {
            method: 'POST',
            session: session2,
            body: nextTask,
        });

        expect(res.status).toBe(403);
    });

    it('rejects marking an already completed task done again', async () => {
        const session = await loginTestUser(TEST_USER1);
        const task = await createTaskForUser(session);

        await setTaskDone(session, task.taskId, new Date());
        const res = await requestJson('/api/tasks', {
            method: 'PATCH',
            session: session,
            body: { taskId: task.taskId, doneAt: new Date().toISOString() },
        });

        expect(res.status).toBe(409);
        await expect(res.json()).resolves.toEqual({ error: 'Task already done' });
    });

    it('returns not found when marking a missing task done', async () => {
        const session = await loginTestUser(TEST_USER1);
        const res = await requestJson('/api/tasks', {
            method: 'PATCH',
            session: session,
            body: { taskId: randomUUID(), doneAt: new Date().toISOString() },
        });

        expect(res.status).toBe(404);
        await expect(res.json()).resolves.toEqual({ error: 'Task not found' });
    });

    it('returns a task status to its owner and collaborators', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const task = await createTaskForUser(session1, {
            collaboratorIds: [TEST_USER2.id],
        });

        await expectTaskStatus(session1, task.taskId, false);
        await setTaskDone(session1, task.taskId, new Date());
        await expectTaskStatus(session2, task.taskId, true);
    });

    it('does not return task status to non-collaborators', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const task = await createTaskForUser(session1);

        const res = await requestJson(`/api/tasks/${task.taskId}/status`, {
            method: 'GET',
            session: session2,
        });

        expect(res.status).toBe(403);
    });

    it('returns not found for an unknown task status', async () => {
        const session = await loginTestUser(TEST_USER1);
        const res = await requestJson(`/api/tasks/${randomUUID()}/status`, {
            method: 'GET',
            session: session,
        });

        expect(res.status).toBe(404);
    });

    it('can create a task multiple times with the same taskId', async () => {
        const session = await loginTestUser(TEST_USER1);
        const taskId = randomUUID();

        const timestamp = new Date();
        await createTaskForUser(session, { taskId, timestamp });
        await createTaskForUser(session, { taskId, text: 'updated text', timestamp });
    });
});

function buildTaskData(taskData?: Partial<TaskData>): TaskData {
    return {
        taskId: randomUUID(),
        text: 'hello',
        rrule: null,
        dueAt: null,
        color: null,
        collaboratorIds: [],
        alerts: [],
        recurringGroupId: null,
        timestamp: new Date(),
        manualRepeat: false,
        ...taskData,
    };
}

async function createTaskForUser(session: AuthenticatedSession, taskData?: Partial<TaskData>, expectedOwner?: string) {
    const task = buildTaskData(taskData);

    const res = await requestJson('/api/tasks', {
        method: 'POST',
        session,
        body: task,
    });

    expect(res.status).toBe(201);

    const [insertedTask] = await db
        .select()
        .from(taskTable)
        .where(eq(taskTable.id, task.taskId))
        .limit(1);

    expect(insertedTask).toBeDefined();

    expect(insertedTask!.id).toBe(task.taskId);
    expect(insertedTask!.text).toBe(task.text);
    expect(insertedTask!.rrule).toBe(task.rrule);
    expect(insertedTask!.color).toBe(task.color);
    expect(insertedTask!.dueAt).toBe(task.dueAt);
    expect(insertedTask!.recurringGroupId).toBe(task.recurringGroupId);
    if (expectedOwner !== undefined) {
        expect(insertedTask!.owner).toBe(expectedOwner);
    }
    expect(new Date(insertedTask!.createdAt).toISOString()).toBe(task.timestamp.toISOString());

    return task;
}

async function setTaskDone(session: AuthenticatedSession, taskId: string, doneAt: Date | null) {
    const res = await requestJson('/api/tasks', {
        method: 'PATCH',
        session,
        body: {
            taskId: taskId,
            doneAt: doneAt ? doneAt.toISOString() : null,
        },
    });

    expect(res.status).toBe(204);

    const [updatedTask] = await db
        .select()
        .from(taskTable)
        .where(eq(taskTable.id, taskId))
        .limit(1);

    expect(updatedTask).toBeDefined();

    if (doneAt === null) {
        expect(updatedTask!.doneAt).toBeNull();
    } else {
        expect(updatedTask!.doneAt?.toISOString()).toBe(doneAt.toISOString());
    }
}

async function expectTaskStatus(session: AuthenticatedSession, taskId: string, done: boolean) {
    const res = await requestJson(`/api/tasks/${taskId}/status`, { method: 'GET', session });

    expect(res.status).toBe(200);
    await expect(res.json()).resolves.toEqual({ done });
}

async function deleteTask(group: boolean, session: AuthenticatedSession, taskId: string) {
    const uri = group ? '/api/tasks/group' : '/api/tasks';
    const res = await requestJson(uri, {
        method: 'DELETE',
        session,
        body: { taskId: taskId },
    });

    expect(res.status).toBe(204);

    const [{ count: taskCount }] = await db
        .select({ count: count() })
        .from(taskTable)
        .where(eq(taskTable.id, taskId));

    expect(taskCount).toBe(0);
}