// Vérifie firestore.rules dans l'émulateur Firebase en rejouant les écritures de l'application.
import { readFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, getDoc, getDocs, collection, query, where, writeBatch } from 'firebase/firestore';

const original = readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8');
const variants = {
  'firestore.rules tel quel': original,
  'variante $(database)': original.replaceAll('/databases/(default)/documents/', '/databases/$(database)/documents/'),
};

let failures = 0;
for (const [label, rules] of Object.entries(variants)) {
  console.log(`\n=== ${label} ===`);
  const env = await initializeTestEnvironment({
    projectId: 'demo-couture',
    firestore: { rules, host: '127.0.0.1', port: 8080 },
  });
  const now = new Date().toISOString();
  const check = async (name, p) => {
    try { await p; console.log(`  OK   ${name}`); }
    catch (e) { failures++; console.log(`  ÉCHEC ${name} : ${e.message?.split('\n')[0]}`); }
  };

  const anon = env.unauthenticatedContext().firestore();
  await check('anonyme lit meta/setup', assertSucceeds(getDoc(doc(anon, 'meta/setup'))));
  await check('anonyme ne lit pas orders', assertFails(getDocs(collection(anon, 'orders'))));

  const admin = env.authenticatedContext('ADMIN').firestore();
  let b = writeBatch(admin);
  b.set(doc(admin, 'users/ADMIN'), { login: 'admin', name: 'Admin', role: 'admin', active: true, created: now });
  b.set(doc(admin, 'meta/setup'), { created: now, by: 'ADMIN' });
  await check('installation du premier administrateur', assertSucceeds(b.commit()));

  b = writeBatch(admin);
  b.set(doc(collection(admin, 'garments')), { name: 'Chemise', active: true });
  b.set(doc(collection(admin, 'audit')), { user: 'ADMIN', userName: 'Admin', action: 'SETUP', entity: 'app', entityId: 'ADMIN', details: '', created: now });
  await check('vêtements + journal', assertSucceeds(b.commit()));

  await check('admin cherche un identifiant', assertSucceeds(getDocs(query(collection(admin, 'users'), where('login', '==', 'jean')))));

  b = writeBatch(admin);
  b.set(doc(admin, 'users/TAILOR'), { login: 'jean', name: 'Jean', role: 'tailor', active: true, created: now });
  b.set(doc(collection(admin, 'audit')), { user: 'ADMIN', userName: 'Admin', action: 'CREATE', entity: 'user', entityId: 'TAILOR', details: '', created: now });
  await check('admin crée un compte équipe', assertSucceeds(b.commit()));

  const tailor = env.authenticatedContext('TAILOR').firestore();
  await check('couturier ne crée pas de compte', assertFails(writeBatch(tailor).set(doc(tailor, 'users/X'), { role: 'admin', active: true }).commit()));

  await env.cleanup();
}
console.log(failures ? `\n${failures} échec(s)` : '\nToutes les vérifications passent');
process.exit(failures ? 1 : 0);
