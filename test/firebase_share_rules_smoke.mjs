import assert from 'node:assert/strict';

const project = 'demo-scholar-mind';
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST;
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST;
const storageHost = process.env.FIREBASE_STORAGE_EMULATOR_HOST;
for (const host of [authHost, firestoreHost, storageHost]) {
  assert.match(host ?? '', /^(localhost|127\.0\.0\.1):\d+$/);
}

function request(url, options = {}) {
  return fetch(url, { ...options, signal: AbortSignal.timeout(15000) });
}

async function expectStatus(response, expected) {
  const body = await response.text();
  assert.ok(expected.includes(response.status), `${response.status}: ${body}`);
  return body;
}

async function account(email) {
  const response = await request(
    `http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password: 'emulator-only', returnSecureToken: true }),
    },
  );
  const { localId, idToken } = JSON.parse(await expectStatus(response, [200]));
  return { id: localId, token: idToken };
}

const owner = await account('owner@example.test');
const recipient = await account('recipient@example.test');
const docUrl = `http://${firestoreHost}/v1/projects/${project}/databases/(default)/documents`;
const storageUrl = `http://${storageHost}/v0/b/${project}.appspot.com/o`;
const storagePath = (id) => `users/${owner.id}/shared_exports/${id}/archive.json`;
const string = (stringValue) => ({ stringValue });
const write = (account, path, fields, mask = '') => request(`${docUrl}/${path}${mask}`, {
  method: 'PATCH',
  headers: { Authorization: `Bearer ${account.token}`, 'Content-Type': 'application/json' },
  body: JSON.stringify({ fields }),
});
const read = (account, path) => request(`${docUrl}/${path}`, {
  headers: { Authorization: `Bearer ${account.token}` },
});
const upload = (path, account = owner) => request(
  `${storageUrl}?name=${encodeURIComponent(path)}`,
  {
    method: 'POST',
    headers: { Authorization: `Firebase ${account.token}`, 'Content-Type': 'application/octet-stream' },
    body: '{}',
  },
);
const download = (account, path) => request(
  `${storageUrl}/${encodeURIComponent(path)}?alt=media`,
  { headers: account ? { Authorization: `Firebase ${account.token}` } : {} },
);
const link = (path, expiry = null) => ({
  ownerId: string(owner.id),
  storagePath: string(path),
  createdAt: { timestampValue: new Date().toISOString() },
  expiresAt: expiry ? { timestampValue: expiry } : { nullValue: null },
  isRevoked: { booleanValue: false },
  downloadCount: { integerValue: '0' },
  resourceCounts: { mapValue: { fields: {} } },
});

const directId = 'v2_direct';
const directPath = storagePath(directId);
await expectStatus(await upload(directPath, recipient), [403]);
await expectStatus(await upload(directPath), [200, 201]);
await expectStatus(await download(recipient, directPath), [403]);
await expectStatus(await write(owner, `export_links/${directId}`, link(directPath)), [200]);
await expectStatus(await read(recipient, `export_links/${directId}`), [200]);
assert.equal(await expectStatus(await download(recipient, directPath), [200]), '{}');
await expectStatus(await download(null, directPath), [401, 403]);
await expectStatus(await write(owner, `export_links/${directId}`,
  { isRevoked: { booleanValue: true } }, '?updateMask.fieldPaths=isRevoked'), [200]);
await expectStatus(await download(recipient, directPath), [403]);

const expiredId = 'v2_expired';
const expiredPath = storagePath(expiredId);
await expectStatus(await upload(expiredPath), [200, 201]);
await expectStatus(await write(owner, `export_links/${expiredId}`,
  link(expiredPath, '2000-01-01T00:00:00Z')), [200]);
await expectStatus(await download(recipient, expiredPath), [403]);

const legacyPath = storagePath('legacy-folder');
await expectStatus(await upload(legacyPath), [200, 201]);
await expectStatus(await write(owner, 'export_links/legacy-link', link(legacyPath)), [200]);
await expectStatus(await write(owner, 'export_storage_access/legacy-folder', {
  ownerId: string(owner.id),
  shareLinkId: string('legacy-link'),
  storagePath: string(legacyPath),
}), [200]);
assert.equal(await expectStatus(await download(recipient, legacyPath), [200]), '{}');

const timestamp = { timestampValue: new Date().toISOString() };
const deckPath = `users/${owner.id}/flashcard_decks/example-deck`;
const cardPath = `${deckPath}/cards/example-card`;
const deck = {
  name: string('Original Name'),
  tags: { arrayValue: { values: [] } },
  generationMethod: string('manual'),
  sourceReference: { nullValue: null },
  description: { nullValue: null },
  cardCount: { integerValue: '1' },
  sessionsCompleted: { integerValue: '2' },
  cardsReviewed: { integerValue: '3' },
  knownCards: { integerValue: '1' },
  needsReviewCards: { integerValue: '0' },
  folderId: string('custom-folder'),
  isArchived: { booleanValue: false },
  isDeleted: { booleanValue: false },
  deletedAt: { nullValue: null },
  deletedAsCascade: { booleanValue: false },
  createdAt: timestamp,
  updatedAt: timestamp,
};
await expectStatus(await write(owner, deckPath, deck), [200]);
await expectStatus(await write(owner, cardPath, {
  front: string('Question'),
  back: string('Answer'),
  tags: deck.tags,
  frontImageUrl: { nullValue: null },
  backImageUrl: { nullValue: null },
  createdAt: timestamp,
  updatedAt: timestamp,
}), [200]);
const rename = { name: string('Renamed Deck'), updatedAt: timestamp };
const renameMask = '?updateMask.fieldPaths=name&updateMask.fieldPaths=updatedAt';
await expectStatus(await write(recipient, deckPath, rename, renameMask), [403]);
await expectStatus(await write(owner, deckPath, rename, renameMask), [200]);
const renamed = JSON.parse(await expectStatus(await read(owner, deckPath), [200]));
assert.deepEqual(renamed.fields.name, rename.name);
for (const field of ['folderId', 'cardCount', 'sessionsCompleted', 'isDeleted']) {
  assert.deepEqual(renamed.fields[field], deck[field]);
}
await expectStatus(await read(owner, cardPath), [200]);
console.log('Direct and legacy sharing and flashcard metadata rules passed.');
