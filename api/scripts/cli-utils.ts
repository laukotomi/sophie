/// <reference types="node" />
import * as readline from 'node:readline';
import { Writable } from 'node:stream';
import { eq } from 'drizzle-orm';
import { db } from '../src/db/index.js';
import { user } from '../src/db/auth.schema.js';

export function createPrompt() {
    const { stdin, stdout } = process;
    let muted = false;

    const mutableStdout = new Writable({
        write(chunk, encoding, callback) {
            if (!muted) stdout.write(chunk, encoding);
            callback();
        },
    });

    const rl = readline.createInterface({ input: stdin, output: mutableStdout, terminal: true });

    function question(query: string): Promise<string> {
        return new Promise((resolve) => rl.question(query, resolve));
    }

    // Prompts for input without echoing typed characters to the terminal.
    async function passwordInput(query: string): Promise<string> {
        mutableStdout.write(query);
        muted = true;
        const result = await question('');
        muted = false;
        stdout.write('\n');

        return result;
    }

    return { rl, question, passwordInput };
}

export async function findUserByEmail(email: string) {
    const [existingUser] = await db.select().from(user).where(eq(user.email, email));
    return existingUser ?? null;
}
