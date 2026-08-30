/// <reference types="node" />
import { auth } from '../src/auth.js';
import { createPrompt } from './cli-utils.js';

const { rl, question, passwordInput } = createPrompt();

const email = await question('Email: ');

const password = await passwordInput('Password: ');
const confirmPassword = await passwordInput('Confirm Password: ');
if (password !== confirmPassword) {
    console.error('Passwords do not match');
    rl.close();
    process.exit(1);
}

const name = await question('Name: ');
rl.close();

const response = await auth.api.signUpEmail({ body: { email, password, name } });
console.log(`User created: ${response.user.email} (id: ${response.user.id})`);
process.exit(0);
