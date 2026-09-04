import { describe, it, expect } from "vitest";
import { type AuthenticatedSession, loginTestUser, request, requestJson, TEST_USER1, TEST_USER2 } from "./harness";
import { NoteFormData, NoteRight } from "../src/models";
import { randomUUID } from "crypto";
import { count, eq } from "drizzle-orm";
import { db } from "../src/db";
import { note as noteTable } from "../src/db/schema";


describe('Note API integration', () => {
    it('can delete a non-existent note without error', async () => {
        const session = await loginTestUser(TEST_USER1);
        const res = await requestJson('/api/notes', {
            method: 'DELETE',
            session: session,
            body: { noteId: 'non-existent-note-id' },
        });

        expect(res.status).toBe(204);
    });

    it('can create a note', async () => {
        const session = await loginTestUser(TEST_USER1);
        await createNoteForUser(session);
    });

    it('cannot delete a note that belongs to another user', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const note = await createNoteForUser(session1);

        const res = await requestJson('/api/notes', {
            session: session2,
            method: 'DELETE',
            body: { noteId: note.noteId },
        });

        expect(res.status).toBe(403);
    });

    it('can delete its own note', async () => {
        const session = await loginTestUser(TEST_USER1);
        const note = await createNoteForUser(session);

        const res = await requestJson('/api/notes', {
            session: session,
            method: 'DELETE',
            body: { noteId: note.noteId },
        });

        expect(res.status).toBe(204);

        const [{ count: noteCount }] = await db
            .select({ count: count() })
            .from(noteTable)
            .where(eq(noteTable.id, note.noteId));

        expect(noteCount).toBe(0);
    });

    it('can create a task multiple times with the same taskId', async () => {
        const session = await loginTestUser(TEST_USER1);
        const noteId = randomUUID();

        const timestamp = new Date();
        await createNoteForUser(session, { noteId, timestamp });
        await createNoteForUser(session, { noteId, text: 'updated text', timestamp });
    });

    it('cannot acquire lock if another user has it', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const note = await createNoteForUser(session1, {
            collaborators: [{
                right: NoteRight.Edit,
                userId: TEST_USER2.id,
            }]
        });

        // Acquire lock for user 1
        await testAcquireLock(session1, note.noteId, 200);

        // Attempt to acquire lock for user 2
        await testAcquireLock(session2, note.noteId, 423);
    });

    it('cannot acquire lock if cannot edit the note', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const note = await createNoteForUser(session1, {
            collaborators: [{
                right: NoteRight.View,
                userId: TEST_USER2.id,
            }]
        });

        await testAcquireLock(session2, note.noteId, 403);
    });

    it('can acquire lock multiple times', async () => {
        const session = await loginTestUser(TEST_USER1);
        const note = await createNoteForUser(session);

        // Acquire lock
        await testAcquireLock(session, note.noteId, 200);

        // Acquire lock again
        await testAcquireLock(session, note.noteId, 200);
    });

    it('can release lock', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const note = await createNoteForUser(session1, {
            collaborators: [{
                right: NoteRight.Edit,
                userId: TEST_USER2.id,
            }]
        });

        // Acquire lock for user 1
        await testAcquireLock(session1, note.noteId, 200);

        // Release lock for user 1
        const res = await requestJson('/api/notes/edit', {
            session: session1,
            method: 'DELETE',
            body: { noteId: note.noteId },
        });

        expect(res.status).toBe(204);

        // Attempt to acquire lock for user 2
        await testAcquireLock(session2, note.noteId, 200);
    });

    it('can refresh lock', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const note = await createNoteForUser(session1);

        await testAcquireLock(session1, note.noteId, 200);

        const res = await requestJson('/api/notes/edit', {
            session: session1,
            method: 'POST',
            body: { noteId: note.noteId },
        });

        expect(res.status).toBe(200);
    });

    it('cannot refresh lock if another user has it', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);
        const note = await createNoteForUser(session1, {
            collaborators: [{
                right: NoteRight.Edit,
                userId: TEST_USER2.id,
            }]
        });

        // Acquire lock for user 1
        await testAcquireLock(session1, note.noteId, 200);

        // Attempt to refresh lock for user 2
        const res = await requestJson('/api/notes/edit', {
            session: session2,
            method: 'POST',
            body: { noteId: note.noteId },
        });

        expect(res.status).toBe(423);
    });

    it('can edit with lock', async () => {
        const session = await loginTestUser(TEST_USER1);
        const noteId = randomUUID();
        const note = await createNoteForUser(session, {
            noteId,
        });

        // Acquire lock
        await testAcquireLock(session, note.noteId, 200);

        // Edit note
        await createNoteForUser(session, {
            noteId: note.noteId,
            text: 'Updated text',
            timestamp: note.timestamp
        });
    });

    it('cannot edit when another user has the lock', async () => {
        const session1 = await loginTestUser(TEST_USER1);
        const session2 = await loginTestUser(TEST_USER2);

        const noteId = randomUUID();
        const note = await createNoteForUser(session1, {
            noteId,
            collaborators: [{
                right: NoteRight.Edit,
                userId: TEST_USER2.id,
            }]
        });

        await testAcquireLock(session1, note.noteId, 200);
        await createNoteForUser(session2, {
            noteId: note.noteId,
            text: 'Updated text',
            timestamp: note.timestamp
        }, 409);
    });
});

async function createNoteForUser(session: AuthenticatedSession, noteData?: Partial<NoteFormData>, expectStatus: number = 201) {
    const note: NoteFormData = {
        collaborators: [],
        color: null,
        dontFold: false,
        fixedPosition: undefined,
        files: [],
        noteId: randomUUID(),
        text: 'Test note content',
        timestamp: new Date(),
        todoList: false,
        ...noteData
    };

    const form = new FormData();
    form.set('noteId', note.noteId);
    form.set('text', note.text);
    form.set('collaborators', JSON.stringify(note.collaborators));
    form.set('dontFold', String(note.dontFold));
    form.set('todoList', String(note.todoList));
    form.set('timestamp', note.timestamp.toISOString());
    if (note.color !== null) form.set('color', note.color);
    if (note.fixedPosition !== undefined) form.set('fixedPosition', String(note.fixedPosition));

    const res = await request('/api/notes', {
        method: 'POST',
        headers: {
            cookie: session.cookie,
            'x-csrf-token': session.csrfToken,
        },
        body: form,
    });

    expect(res.status).toBe(expectStatus);

    if (expectStatus > 299)
        return note;

    const [insertedNote] = await db
        .select()
        .from(noteTable)
        .where(eq(noteTable.id, note.noteId))
        .limit(1);

    expect(insertedNote).toBeDefined();

    expect(insertedNote!.id).toBe(note.noteId);
    expect(insertedNote!.text).toBe(note.text);
    expect(insertedNote!.color).toBe(note.color);
    expect(insertedNote!.dontFold).toBe(note.dontFold);
    expect(insertedNote!.todoList).toBe(note.todoList);
    expect(new Date(insertedNote!.createdAt).toISOString()).toBe(note.timestamp.toISOString());

    return note;
}

async function testAcquireLock(session: AuthenticatedSession, noteId: string, expectStatus: number) {
    const res2 = await requestJson('/api/notes/edit', {
        session,
        method: 'POST',
        body: { noteId: noteId },
    });

    expect(res2.status).toBe(expectStatus);
}