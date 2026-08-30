/// <reference types="node" />
import { eq } from 'drizzle-orm';
import { db } from '../src/db/index.js';
import { user } from '../src/db/auth.schema.js';
import { createPrompt, findUserByEmail } from './cli-utils.js';

const { rl, question } = createPrompt();

const email = await question('Email: ');

const existingUser = await findUserByEmail(email);
if (!existingUser) {
    console.error(`No user found with email: ${email}`);
    rl.close();
    process.exit(1);
}

console.warn(
    `WARNING: This will permanently delete the user "${existingUser.email}" (id: ${existingUser.id}) ` +
    'and ALL of their data (notes, tasks, files, sessions). This cannot be undone.',
);

const confirmation = await question(`Type the email address (${existingUser.email}) to confirm: `);
rl.close();

if (confirmation !== existingUser.email) {
    console.error('Confirmation did not match. Aborting.');
    process.exit(1);
}

await db.delete(user).where(eq(user.id, existingUser.id));
console.log(`User deleted: ${existingUser.email} (id: ${existingUser.id})`);
process.exit(0);
