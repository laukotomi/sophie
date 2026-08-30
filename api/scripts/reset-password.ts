/// <reference types="node" />
import { and, eq } from 'drizzle-orm';
import { hashPassword } from 'better-auth/crypto';
import { db } from '../src/db/index.js';
import { account } from '../src/db/auth.schema.js';
import { createPrompt, findUserByEmail } from './cli-utils.js';

const { rl, question, passwordInput } = createPrompt();

const email = await question('Email: ');

const existingUser = await findUserByEmail(email);
if (!existingUser) {
    console.error(`No user found with email: ${email}`);
    rl.close();
    process.exit(1);
}

const password = await passwordInput('New Password: ');
const confirmPassword = await passwordInput('Confirm New Password: ');
if (password !== confirmPassword) {
    console.error('Passwords do not match');
    rl.close();
    process.exit(1);
}
rl.close();

const passwordHash = await hashPassword(password);
const result = await db
    .update(account)
    .set({ password: passwordHash })
    .where(and(eq(account.userId, existingUser.id), eq(account.providerId, 'credential')))
    .returning({ id: account.id });

if (result.length === 0) {
    console.error(`User ${email} has no credential account to update.`);
    process.exit(1);
}

console.log(`Password updated for: ${existingUser.email} (id: ${existingUser.id})`);
process.exit(0);
