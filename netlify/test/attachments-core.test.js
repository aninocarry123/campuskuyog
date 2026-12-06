// Errand attachments: who may upload / download, real-content checks,
// limits, chunked upload integrity and cleanup of abandoned uploads.
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const zlib = require('zlib');
const { handleAttachments, sweepUploads, LIMITS } = require('../lib/attachments-core');

const NOW = 1_800_000_000_000;

/** Firestore stand-in: docs by path, sub-collections, ==/< queries. */
function db(seed) {
  const docs = new Map(Object.entries(seed));
  let auto = 0;
  const ref = (path) => ({
    path,
    id: path.split('/').pop(),
    async get() {
      const d = docs.get(path);
      return { exists: !!d, ref: ref(path), data: () => d && { ...d } };
    },
    async set(v) { docs.set(path, { ...v }); },
    async update(v) {
      if (!docs.has(path)) throw new Error('NOT_FOUND');
      docs.set(path, { ...docs.get(path), ...v });
    },
    async delete() { docs.delete(path); },
  });
  const coll = (name, filters = []) => ({
    doc: () => ref(`${name}/u${++auto}`),
    where: (f, op, v) => coll(name, [...filters, [f, op, v]]),
    async get() {
      const keys = [...docs.keys()].filter(
        (k) => k.startsWith(`${name}/`) && !k.slice(name.length + 1).includes('/'),
      );
      const ok = (d) => filters.every(([f, op, v]) => (op === '==' ? d[f] === v : d[f] < v));
      return {
        docs: keys
          .filter((k) => ok(docs.get(k)))
          .map((k) => ({ id: k.split('/').pop(), ref: ref(k), data: () => ({ ...docs.get(k) }) })),
      };
    },
  });
  return { docs, doc: ref, collection: (n) => coll(n) };
}

function blobs() {
  const m = new Map();
  return {
    m,
    async set(k, v) { m.set(k, Buffer.from(v)); },
    async get(k) {
      const v = m.get(k);
      return v ? v.buffer.slice(v.byteOffset, v.byteOffset + v.length) : null;
    },
    async delete(k) { m.delete(k); },
  };
}

const auth = {
  async verifyIdToken(t) {
    if (!t.startsWith('tok-')) throw new Error('bad token');
    return { uid: t.slice(4) };
  },
};

function setup(errand = {}) {
  const d = db({
    'errands/e1': {
      requesterId: 'req', runnerId: null, status: 'posted', category: 'Printing / Photocopy', ...errand,
    },
    'students/req': { suspended: false },
    'students/run': { suspended: false },
    'students/other': { suspended: false },
    'admins/adm': { office: 'OSA' },
  });
  const deps = { db: d, store: blobs(), auth, now: NOW, log: () => {} };
  const call = (who, body) => handleAttachments({ idToken: who ? `tok-${who}` : '', body }, deps);
  return { d, deps, call };
}

/** A minimal but structurally real .docx (stored ZIP entries). */
function zip(files) {
  const locals = [], centrals = [];
  let off = 0;
  for (const [name, text] of Object.entries(files)) {
    const data = Buffer.from(text);
    const n = Buffer.from(name);
    const crc = zlib.crc32 ? zlib.crc32(data) : 0;
    const lh = Buffer.alloc(30);
    lh.writeUInt32LE(0x04034b50, 0); lh.writeUInt16LE(20, 4); lh.writeUInt32LE(crc, 14);
    lh.writeUInt32LE(data.length, 18); lh.writeUInt32LE(data.length, 22); lh.writeUInt16LE(n.length, 26);
    const ch = Buffer.alloc(46);
    ch.writeUInt32LE(0x02014b50, 0); ch.writeUInt16LE(20, 4); ch.writeUInt16LE(20, 6); ch.writeUInt32LE(crc, 16);
    ch.writeUInt32LE(data.length, 20); ch.writeUInt32LE(data.length, 24); ch.writeUInt16LE(n.length, 28);
    ch.writeUInt32LE(off, 42);
    locals.push(lh, n, data);
    centrals.push(ch, n);
    off += 30 + n.length + data.length;
  }
  const cd = Buffer.concat(centrals);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(centrals.length / 2, 8); end.writeUInt16LE(centrals.length / 2, 10);
  end.writeUInt32LE(cd.length, 12); end.writeUInt32LE(off, 16);
  return Buffer.concat([...locals, cd, end]);
}
const TYPES_XML = '<Types><Override ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>';
const docx = (extra = {}, types = TYPES_XML) =>
  zip({ '[Content_Types].xml': types, 'word/document.xml': '<w:document>Hello CampusKuyog</w:document>', ...extra });

const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');

async function upload(call, who, name, bytes, { errandId = 'e1', size = bytes.length, hash = sha(bytes) } = {}) {
  const s = await call(who, { action: 'start', errandId, name, size, sha256: hash });
  if (s.status !== 200) return s;
  const { attachmentId, chunkBytes, chunks } = s.json;
  for (let i = 0; i < chunks; i++) {
    const part = bytes.subarray(i * chunkBytes, (i + 1) * chunkBytes);
    const r = await call(who, { action: 'chunk', errandId, attachmentId, index: i, data: part.toString('base64') });
    if (r.status !== 200) return r;
  }
  const f = await call(who, { action: 'finish', errandId, attachmentId });
  return { ...f, attachmentId };
}

async function fetchAll(call, who, attachmentId, errandId = 'e1') {
  const first = await call(who, { action: 'download', errandId, attachmentId, index: 0 });
  if (first.status !== 200) return first;
  const parts = [Buffer.from(first.json.data, 'base64')];
  for (let i = 1; i < first.json.chunks; i++) {
    const r = await call(who, { action: 'download', errandId, attachmentId, index: i });
    parts.push(Buffer.from(r.json.data, 'base64'));
  }
  return { status: 200, json: first.json, bytes: Buffer.concat(parts) };
}

test('requester uploads a Word file; the assigned runner downloads the exact bytes', async () => {
  const { d, call } = setup();
  const file = docx();
  const up = await upload(call, 'req', 'Thesis chapter 1.docx', file);
  assert.strictEqual(up.status, 200, JSON.stringify(up.json));
  const a = d.docs.get(`errands/e1/attachments/${up.attachmentId}`);
  assert.strictEqual(a.name, 'Thesis chapter 1.docx');
  assert.strictEqual(a.ext, 'docx');
  assert.strictEqual(a.mime, 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
  assert.strictEqual(a.size, file.length);
  assert.strictEqual(a.status, 'ready');
  assert.strictEqual(a.uploadedBy, 'req');
  assert.strictEqual(d.docs.get('errands/e1').attachmentCount, 1);
  assert.strictEqual(d.docs.get(`attachmentUploads/${up.attachmentId}`), undefined, 'upload record closed');

  // Not yet the runner: refused.
  assert.strictEqual((await fetchAll(call, 'run', up.attachmentId)).status, 403);
  d.docs.set('errands/e1', { ...d.docs.get('errands/e1'), runnerId: 'run', status: 'accepted' });
  const got = await fetchAll(call, 'run', up.attachmentId);
  assert.strictEqual(got.status, 200);
  assert.ok(got.bytes.equals(file), 'identical bytes');
  assert.strictEqual(got.json.name, 'Thesis chapter 1.docx');
  assert.strictEqual(got.json.sha256, sha(file));
  // Requester and admin can read; anyone else cannot.
  assert.strictEqual((await fetchAll(call, 'req', up.attachmentId)).status, 200);
  assert.strictEqual((await fetchAll(call, 'adm', up.attachmentId)).status, 200);
  assert.strictEqual((await fetchAll(call, 'other', up.attachmentId)).status, 403);
  // After delivery the runner no longer has access.
  d.docs.set('errands/e1', { ...d.docs.get('errands/e1'), status: 'handed_off' });
  assert.strictEqual((await fetchAll(call, 'run', up.attachmentId)).status, 403);
});

test('large files go up in parts and come back identical', async () => {
  const { call, d } = setup({ runnerId: 'run', status: 'accepted' });
  const big = Buffer.concat([Buffer.from('%PDF-1.7\n'), crypto.randomBytes(5 * 1024 * 1024), Buffer.from('\n%%EOF\n')]);
  const up = await upload(call, 'req', 'scan.pdf', big);
  assert.strictEqual(up.status, 200, JSON.stringify(up.json));
  assert.strictEqual(d.docs.get(`errands/e1/attachments/${up.attachmentId}`).chunks, 3);
  const got = await fetchAll(call, 'run', up.attachmentId);
  assert.ok(got.bytes.equals(big));
});

test('only the signed-in requester can upload', async () => {
  const { call } = setup();
  const file = docx();
  assert.strictEqual((await upload(call, '', 'a.docx', file)).status, 401);
  assert.strictEqual((await upload(call, 'run', 'a.docx', file)).status, 403);
  assert.strictEqual((await upload(call, 'other', 'a.docx', file)).status, 403);
  const { call: c2 } = setup({ category: 'Canteen / Food order' });
  assert.strictEqual((await upload(c2, 'req', 'a.docx', file)).status, 400);
  const { call: c3 } = setup({ status: 'handed_off' });
  assert.strictEqual((await upload(c3, 'req', 'a.docx', file)).status, 409);
});

test('someone else cannot send parts into or finish another upload', async () => {
  const { call } = setup();
  const file = docx();
  const s = await call('req', { action: 'start', errandId: 'e1', name: 'a.docx', size: file.length, sha256: sha(file) });
  const id = s.json.attachmentId;
  assert.strictEqual((await call('other', { action: 'chunk', errandId: 'e1', attachmentId: id, index: 0, data: file.toString('base64') })).status, 403);
  assert.strictEqual((await call('other', { action: 'finish', errandId: 'e1', attachmentId: id })).status, 403);
});

test('dangerous, fake and damaged files are refused and leave nothing behind', async () => {
  const cases = [
    ['macro.docm', docx(), 415],
    ['run.exe', Buffer.from('MZ....'), 415],
    ['noext', Buffer.from('hello'), 415],
    ['fake.docx', Buffer.from('this is plain text renamed to docx'), 422],
    ['fake.pdf', Buffer.from('not a pdf at all'), 422],
    ['broken.pdf', Buffer.from('%PDF-1.4 truncated without end'), 422],
    ['photo.png', Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2]), 422],
    ['zip.docx', zip({ 'readme.txt': 'not word' }), 422],
    ['macros.docx', docx({ 'word/vbaProject.bin': 'VBA' }), 422],
    ['macro-type.docx', docx({}, '<Types>application/vnd.ms-word.document.macroEnabled.main+xml</Types>'), 422],
    ['old.doc', Buffer.concat([Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]), Buffer.from('WordDocument', 'utf16le'), Buffer.from('_VBA_PROJECT', 'utf16le')]), 422],
  ];
  for (const [name, bytes, status] of cases) {
    const { call, d, deps } = setup();
    const r = await upload(call, 'req', name, bytes);
    assert.strictEqual(r.status, status, `${name}: ${JSON.stringify(r.json)}`);
    assert.ok(r.json.error, name);
    assert.strictEqual([...d.docs.keys()].filter((k) => k.includes('attach')).length, 0, `${name}: no records`);
    assert.strictEqual(deps.store.m.size, 0, `${name}: no stored parts`);
  }
});

test('a real old-style .doc and images are accepted', async () => {
  const { call } = setup();
  const doc = Buffer.concat([Buffer.from([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]), Buffer.alloc(100), Buffer.from('WordDocument', 'utf16le')]);
  assert.strictEqual((await upload(call, 'req', 'Form.DOC', doc)).status, 200);
  assert.strictEqual((await upload(call, 'req', 'a.jpg', Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0, 1]))).status, 200);
  assert.strictEqual((await upload(call, 'req', 'b.png', Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0]))).status, 200);
});

test('size and count limits are enforced by the server', async () => {
  const { call } = setup();
  const r = await call('req', { action: 'start', errandId: 'e1', name: 'big.pdf', size: LIMITS.maxFileBytes + 1, sha256: 'a'.repeat(64) });
  assert.strictEqual(r.status, 413);
  assert.strictEqual((await call('req', { action: 'start', errandId: 'e1', name: 'e.pdf', size: 0, sha256: 'a'.repeat(64) })).status, 400);
  for (let i = 0; i < LIMITS.maxFiles; i++) {
    assert.strictEqual((await upload(call, 'req', `p${i}.docx`, docx())).status, 200);
  }
  const sixth = await upload(call, 'req', 'p6.docx', docx());
  assert.strictEqual(sixth.status, 409);
  assert.match(sixth.json.error, /up to 5 files/);
});

test('total size limit counts uploads still in progress', async () => {
  const { call } = setup();
  for (let i = 0; i < 2; i++) {
    const r = await call('req', { action: 'start', errandId: 'e1', name: `p${i}.pdf`, size: 10 * 1024 * 1024, sha256: 'a'.repeat(64) });
    assert.strictEqual(r.status, 200);
  }
  const r = await call('req', { action: 'start', errandId: 'e1', name: 'p3.pdf', size: 6 * 1024 * 1024, sha256: 'a'.repeat(64) });
  assert.strictEqual(r.status, 413);
});

test('a file altered or cut short in transit is rejected', async () => {
  const { call, d, deps } = setup();
  const file = docx();
  const wrong = await upload(call, 'req', 'a.docx', file, { hash: sha(Buffer.from('other')) });
  assert.strictEqual(wrong.status, 422);
  // A part of the wrong length is refused outright.
  const s = await call('req', { action: 'start', errandId: 'e1', name: 'a.docx', size: file.length, sha256: sha(file) });
  const bad = await call('req', { action: 'chunk', errandId: 'e1', attachmentId: s.json.attachmentId, index: 0, data: file.subarray(1).toString('base64') });
  assert.strictEqual(bad.status, 400);
  // Finishing with a part missing keeps the upload so it can be resent.
  const fin = await call('req', { action: 'finish', errandId: 'e1', attachmentId: s.json.attachmentId });
  assert.strictEqual(fin.status, 409);
  assert.ok(d.docs.get(`attachmentUploads/${s.json.attachmentId}`));
  assert.strictEqual([...d.docs.keys()].filter((k) => k.startsWith('errands/e1/attachments')).length, 0);
  // Removing it clears everything.
  assert.strictEqual((await call('req', { action: 'remove', errandId: 'e1', attachmentId: s.json.attachmentId })).status, 200);
  assert.strictEqual(d.docs.get(`attachmentUploads/${s.json.attachmentId}`), undefined);
  assert.strictEqual(deps.store.m.size, 0);
});

test('remove: requester only, before the runner starts; count kept in step', async () => {
  const { call, d, deps } = setup();
  const a = await upload(call, 'req', 'a.docx', docx());
  const b = await upload(call, 'req', 'b.pdf', Buffer.from('%PDF-1.4\n1 0 obj\n%%EOF'));
  assert.strictEqual(d.docs.get('errands/e1').attachmentCount, 2);
  assert.strictEqual((await call('run', { action: 'remove', errandId: 'e1', attachmentId: a.attachmentId })).status, 403);
  assert.strictEqual((await call('req', { action: 'remove', errandId: 'e1', attachmentId: a.attachmentId })).status, 200);
  assert.strictEqual(d.docs.get('errands/e1').attachmentCount, 1);
  assert.strictEqual(d.docs.get(`errands/e1/attachments/${a.attachmentId}`), undefined);
  assert.ok(![...deps.store.m.keys()].some((k) => k.includes(a.attachmentId)));
  d.docs.set('errands/e1', { ...d.docs.get('errands/e1'), runnerId: 'run', status: 'in_progress' });
  assert.strictEqual((await call('req', { action: 'remove', errandId: 'e1', attachmentId: b.attachmentId })).status, 409);
});

test('abandoned uploads are swept; fresh ones are kept', async () => {
  const { call, d, deps } = setup();
  const file = docx();
  const s = await call('req', { action: 'start', errandId: 'e1', name: 'a.docx', size: file.length, sha256: sha(file) });
  await call('req', { action: 'chunk', errandId: 'e1', attachmentId: s.json.attachmentId, index: 0, data: file.toString('base64') });
  assert.deepStrictEqual(await sweepUploads(deps), { abandonedUploads: 0 });
  const later = { ...deps, now: NOW + LIMITS.staleUploadMs + 1 };
  assert.deepStrictEqual(await sweepUploads(later), { abandonedUploads: 1 });
  assert.strictEqual(d.docs.get(`attachmentUploads/${s.json.attachmentId}`), undefined);
  assert.strictEqual(deps.store.m.size, 0);
});

test('names: paths stripped, original name and extension kept', async () => {
  const { call, d } = setup();
  const up = await upload(call, 'req', 'C:\\Users\\me\\Docs\\Report (final).DOCX', docx());
  assert.strictEqual(up.status, 200);
  const a = d.docs.get(`errands/e1/attachments/${up.attachmentId}`);
  assert.strictEqual(a.name, 'Report (final).DOCX');
  assert.strictEqual(a.ext, 'docx');
});

test('unknown action and bad ids are refused before any work', async () => {
  const { call } = setup();
  assert.strictEqual((await call('req', { action: 'list-everything' })).status, 400);
  assert.strictEqual((await call('req', { action: 'download', errandId: '../x', attachmentId: 'a', index: 0 })).status, 400);
  assert.strictEqual((await call('req', { action: 'download', errandId: 'nope', attachmentId: 'a', index: 0 })).status, 404);
});
