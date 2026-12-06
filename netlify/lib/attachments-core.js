/**
 * Errand document attachments (Word, PDF, images) kept in Netlify Blobs.
 *
 * Why here: the Firebase project stays on the free Spark plan, which has no
 * Cloud Storage bucket, and file contents must not go into Firestore. Netlify
 * Blobs is private storage that only these functions can reach; nothing is
 * ever served from a public URL.
 *
 * Every request carries the caller's Firebase ID token. The uid comes from
 * the verified token, never from the request body, and the caller's role is
 * read from Firestore on every call:
 *   - only the errand's requester uploads or removes files;
 *   - the requester, the runner currently doing the errand and USG/OSA
 *     admins download them.
 *
 * Upload is chunked (functions accept bodies of a few MB):
 *   start  -> server checks owner, type, size and limits, opens an upload
 *             record in attachmentUploads/{attId} (backend-only)
 *   chunk  -> each part is stored as it arrives
 *   finish -> all parts are read back; size, SHA-256 and the real file
 *             contents (magic bytes, Word structure, no macros) must match
 *             before errands/{id}/attachments/{attId} is written.
 * So an attachment record exists only for a complete, verified file. A
 * failed or abandoned upload leaves no attachment; its parts are removed on
 * failure, when the requester starts again, and by the scheduled sweep.
 */
const crypto = require('crypto');
const zlib = require('zlib');

const MB = 1024 * 1024;
const LIMITS = {
  maxFileBytes: 10 * MB,
  maxFiles: 5,
  maxTotalBytes: 25 * MB,
  chunkBytes: 2 * MB,
  staleUploadMs: 60 * 60 * 1000,
};

const TYPES = {
  doc: { mime: 'application/msword', label: 'Word document (.doc)' },
  docx: {
    mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    label: 'Word document (.docx)',
  },
  pdf: { mime: 'application/pdf', label: 'PDF' },
  jpg: { mime: 'image/jpeg', label: 'JPEG image' },
  jpeg: { mime: 'image/jpeg', label: 'JPEG image' },
  png: { mime: 'image/png', label: 'PNG image' },
};

/** Categories that take attachments (canteen orders do not). */
const CATEGORIES = new Set(['Printing / Photocopy', 'Document drop-off']);
/** The requester may add or remove files until the runner starts. */
const EDITABLE = new Set(['pending', 'posted', 'accepted']);
/** The assigned runner may download while the errand is running. */
const RUNNER_CAN_READ = new Set(['accepted', 'in_progress', 'awaiting_delivery']);

class AttachError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}
const fail = (status, message) => {
  throw new AttachError(status, message);
};

const ID_RE = /^[A-Za-z0-9_-]{1,64}$/;
const HEX64 = /^[0-9a-f]{64}$/;

/** Display name kept as the student chose it, minus paths and control codes. */
function cleanName(raw) {
  if (typeof raw !== 'string') return '';
  const base = raw.split(/[\\/]/).pop().replace(/[\u0000-\u001f\u007f"<>|*?:]/g, '').trim();
  return base.length > 120 ? base.slice(0, 120 - 6 - 1) + base.slice(base.lastIndexOf('.')) : base;
}

function extOf(name) {
  const i = name.lastIndexOf('.');
  return i > 0 ? name.slice(i + 1).toLowerCase() : '';
}

// ------------------------------------------------------------ file checks

const startsWith = (buf, bytes) => bytes.every((b, i) => buf[i] === b);

/** Names of the entries of a ZIP file (from its central directory). */
function zipEntries(buf) {
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) return null;
  const count = buf.readUInt16LE(eocd + 10);
  let p = buf.readUInt32LE(eocd + 16);
  const entries = [];
  for (let n = 0; n < count; n++) {
    if (p + 46 > buf.length || buf.readUInt32LE(p) !== 0x02014b50) return null;
    const method = buf.readUInt16LE(p + 10);
    const csize = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28);
    const extraLen = buf.readUInt16LE(p + 30);
    const commentLen = buf.readUInt16LE(p + 32);
    const local = buf.readUInt32LE(p + 42);
    entries.push({ name: buf.toString('utf8', p + 46, p + 46 + nameLen), method, csize, local });
    p += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

function zipRead(buf, e) {
  if (e.local + 30 > buf.length || buf.readUInt32LE(e.local) !== 0x04034b50) return null;
  const start = e.local + 30 + buf.readUInt16LE(e.local + 26) + buf.readUInt16LE(e.local + 28);
  const raw = buf.subarray(start, start + e.csize);
  if (e.method === 0) return raw;
  if (e.method === 8) return zlib.inflateRawSync(raw, { maxOutputLength: 4 * MB });
  return null;
}

const utf16 = (s) => Buffer.from(s, 'utf16le');

/**
 * Checks the real contents against the extension. Returns null when the
 * file is fine, otherwise the reason it is refused.
 */
function checkContent(ext, buf) {
  switch (ext) {
    case 'pdf':
      return buf.subarray(0, 1024).includes('%PDF-') && buf.subarray(-2048).includes('%%EOF')
        ? null
        : 'This PDF is damaged or is not really a PDF.';
    case 'png':
      return startsWith(buf, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
        ? null
        : 'This is not a real PNG image.';
    case 'jpg':
    case 'jpeg':
      return startsWith(buf, [0xff, 0xd8, 0xff]) ? null : 'This is not a real JPEG image.';
    case 'docx': {
      if (!startsWith(buf, [0x50, 0x4b, 0x03, 0x04])) return 'This is not a real .docx file.';
      let entries;
      try {
        entries = zipEntries(buf);
      } catch (_) {
        entries = null;
      }
      if (!entries) return 'This .docx file is damaged.';
      const names = new Set(entries.map((e) => e.name));
      if (!names.has('[Content_Types].xml') || !names.has('word/document.xml')) {
        return 'This is not a Word document.';
      }
      if (entries.some((e) => /vbaProject\.bin$|vbaData\.xml$/i.test(e.name))) {
        return 'Word files with macros are not allowed. Save it as a normal .docx.';
      }
      try {
        const types = zipRead(buf, entries.find((e) => e.name === '[Content_Types].xml'));
        if (!types) return 'This .docx file is damaged.';
        if (/macroEnabled/i.test(types.toString('utf8'))) {
          return 'Word files with macros are not allowed. Save it as a normal .docx.';
        }
      } catch (_) {
        return 'This .docx file is damaged.';
      }
      return null;
    }
    case 'doc':
      if (!startsWith(buf, [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1])) {
        return 'This is not a real .doc file.';
      }
      if (!buf.includes(utf16('WordDocument'))) return 'This is not a Word document.';
      if (buf.includes(utf16('_VBA_PROJECT')) || buf.includes(utf16('Macros'))) {
        return 'Word files with macros are not allowed. Save it as a normal .docx.';
      }
      return null;
    default:
      return 'This file type is not allowed.';
  }
}

// ------------------------------------------------------------ handlers

const uploadKey = (errandId, attId, i) => `f/${errandId}/${attId}/${i}`;
const chunkCount = (size) => Math.max(1, Math.ceil(size / LIMITS.chunkBytes));
const expectedChunk = (size, i) =>
  i < chunkCount(size) - 1 ? LIMITS.chunkBytes : size - LIMITS.chunkBytes * (chunkCount(size) - 1);

async function caller(req, deps) {
  if (!req.idToken) fail(401, 'Please log in again.');
  try {
    return (await deps.auth.verifyIdToken(req.idToken, true)).uid;
  } catch (_) {
    fail(401, 'Please log in again.');
  }
}

async function errandFor(deps, errandId) {
  if (!ID_RE.test(errandId || '')) fail(400, 'Bad request');
  const snap = await deps.db.doc(`errands/${errandId}`).get();
  if (!snap.exists) fail(404, 'Errand not found');
  return snap.data();
}

async function deleteParts(deps, errandId, attId, chunks) {
  for (let i = 0; i < chunks; i++) {
    await deps.store.delete(uploadKey(errandId, attId, i)).catch(() => {});
  }
}

/** Uploads of this errand that are still open (abandoned ones are cleared). */
async function openUploads(deps, errandId) {
  const q = await deps.db.collection('attachmentUploads').where('errandId', '==', errandId).get();
  const live = [];
  for (const d of q.docs) {
    const u = d.data();
    if (deps.now - u.startedAt > LIMITS.staleUploadMs) {
      await deleteParts(deps, errandId, d.id, u.chunks);
      await d.ref.delete();
    } else {
      live.push({ id: d.id, ...u });
    }
  }
  return live;
}

async function readyAttachments(deps, errandId) {
  const q = await deps.db.collection(`errands/${errandId}/attachments`).get();
  return q.docs.map((d) => ({ id: d.id, ...d.data() }));
}

async function start(uid, body, deps) {
  const e = await errandFor(deps, body.errandId);
  if (e.requesterId !== uid) fail(403, 'Only the requester can attach files to this errand.');
  if (!CATEGORIES.has(e.category)) fail(400, 'This kind of errand does not take attachments.');
  if (!EDITABLE.has(e.status)) fail(409, 'Files can no longer be changed for this errand.');
  const student = await deps.db.doc(`students/${uid}`).get();
  if (!student.exists || student.data().suspended === true) fail(403, 'Your account cannot upload files.');

  const name = cleanName(body.name);
  const ext = extOf(name);
  if (!name || !TYPES[ext]) {
    fail(415, 'Only Word (.doc, .docx), PDF, JPG and PNG files can be attached.');
  }
  const size = body.size;
  if (!Number.isInteger(size) || size <= 0) fail(400, 'This file is empty.');
  if (size > LIMITS.maxFileBytes) fail(413, `Files can be up to ${LIMITS.maxFileBytes / MB} MB each.`);
  if (!HEX64.test(body.sha256 || '')) fail(400, 'Bad request');

  const ready = await readyAttachments(deps, body.errandId);
  const open = await openUploads(deps, body.errandId);
  if (ready.length + open.length >= LIMITS.maxFiles) {
    fail(409, `An errand can have up to ${LIMITS.maxFiles} files.`);
  }
  const total = [...ready, ...open].reduce((s, a) => s + a.size, 0) + size;
  if (total > LIMITS.maxTotalBytes) {
    fail(413, `All files together can be up to ${LIMITS.maxTotalBytes / MB} MB.`);
  }
  const ref = deps.db.collection('attachmentUploads').doc();
  await ref.set({
    errandId: body.errandId,
    uploadedBy: uid,
    name,
    ext,
    size,
    sha256: body.sha256,
    chunks: chunkCount(size),
    startedAt: deps.now,
  });
  return { attachmentId: ref.id, chunkBytes: LIMITS.chunkBytes, chunks: chunkCount(size) };
}

async function uploadFor(uid, body, deps) {
  if (!ID_RE.test(body.attachmentId || '')) fail(400, 'Bad request');
  const snap = await deps.db.doc(`attachmentUploads/${body.attachmentId}`).get();
  if (!snap.exists) fail(404, 'This upload expired. Please attach the file again.');
  const u = snap.data();
  if (u.uploadedBy !== uid || u.errandId !== body.errandId) fail(403, 'Not your upload.');
  return { ref: snap.ref || deps.db.doc(`attachmentUploads/${body.attachmentId}`), u };
}

async function chunk(uid, body, deps) {
  const { u } = await uploadFor(uid, body, deps);
  const i = body.index;
  if (!Number.isInteger(i) || i < 0 || i >= u.chunks) fail(400, 'Bad request');
  if (typeof body.data !== 'string') fail(400, 'Bad request');
  const bytes = Buffer.from(body.data, 'base64');
  if (bytes.length !== expectedChunk(u.size, i)) fail(400, 'Part of the file was lost. Please try again.');
  await deps.store.set(uploadKey(body.errandId, body.attachmentId, i), bytes);
  return { index: i };
}

async function finish(uid, body, deps) {
  const { ref, u } = await uploadFor(uid, body, deps);
  const e = await errandFor(deps, body.errandId);
  if (e.requesterId !== uid || !EDITABLE.has(e.status)) {
    await deleteParts(deps, body.errandId, body.attachmentId, u.chunks);
    await ref.delete();
    fail(409, 'Files can no longer be changed for this errand.');
  }
  const parts = [];
  for (let i = 0; i < u.chunks; i++) {
    const p = await deps.store.get(uploadKey(body.errandId, body.attachmentId, i), { type: 'arrayBuffer' });
    if (!p) fail(409, 'Part of the file is missing. Please send it again.');
    parts.push(Buffer.from(p));
  }
  const file = Buffer.concat(parts);
  const sha = crypto.createHash('sha256').update(file).digest('hex');
  let problem = null;
  if (file.length !== u.size || sha !== u.sha256) {
    problem = 'The file changed during upload. Please try again.';
  } else {
    problem = checkContent(u.ext, file);
  }
  if (problem) {
    await deleteParts(deps, body.errandId, body.attachmentId, u.chunks);
    await ref.delete();
    fail(422, problem);
  }
  const att = {
    id: body.attachmentId,
    errandId: body.errandId,
    name: u.name,
    ext: u.ext,
    mime: TYPES[u.ext].mime,
    size: u.size,
    sha256: u.sha256,
    chunks: u.chunks,
    storage: `netlify-blobs:attachments/f/${body.errandId}/${body.attachmentId}`,
    uploadedBy: uid,
    uploadedAt: deps.now,
    status: 'ready',
  };
  await deps.db.doc(`errands/${body.errandId}/attachments/${body.attachmentId}`).set(att);
  await ref.delete();
  await syncCount(deps, body.errandId);
  deps.log({ event: 'attachment_ready', errandId: body.errandId, attachmentId: body.attachmentId, size: u.size, ext: u.ext });
  return { attachment: att };
}

async function syncCount(deps, errandId) {
  const n = (await readyAttachments(deps, errandId)).length;
  await deps.db.doc(`errands/${errandId}`).update({ attachmentCount: n });
}

async function isAdmin(deps, uid) {
  return (await deps.db.doc(`admins/${uid}`).get()).exists;
}

async function download(uid, body, deps) {
  const e = await errandFor(deps, body.errandId);
  const allowed =
    e.requesterId === uid ||
    (e.runnerId === uid && RUNNER_CAN_READ.has(e.status)) ||
    (await isAdmin(deps, uid));
  if (!allowed) fail(403, 'You do not have access to this file.');
  if (!ID_RE.test(body.attachmentId || '')) fail(400, 'Bad request');
  const snap = await deps.db.doc(`errands/${body.errandId}/attachments/${body.attachmentId}`).get();
  if (!snap.exists) fail(404, 'This file was removed.');
  const a = snap.data();
  const i = body.index;
  if (!Number.isInteger(i) || i < 0 || i >= a.chunks) fail(400, 'Bad request');
  const part = await deps.store.get(uploadKey(body.errandId, body.attachmentId, i), { type: 'arrayBuffer' });
  if (!part) fail(410, 'This file is no longer available.');
  return {
    index: i,
    chunks: a.chunks,
    name: a.name,
    mime: a.mime,
    size: a.size,
    sha256: a.sha256,
    data: Buffer.from(part).toString('base64'),
  };
}

async function remove(uid, body, deps) {
  const e = await errandFor(deps, body.errandId);
  if (e.requesterId !== uid) fail(403, 'Only the requester can remove files.');
  if (!ID_RE.test(body.attachmentId || '')) fail(400, 'Bad request');
  // An unfinished upload of the requester's can always be dropped.
  const up = await deps.db.doc(`attachmentUploads/${body.attachmentId}`).get();
  if (up.exists && up.data().uploadedBy === uid && up.data().errandId === body.errandId) {
    await deleteParts(deps, body.errandId, body.attachmentId, up.data().chunks);
    await deps.db.doc(`attachmentUploads/${body.attachmentId}`).delete();
    return { removed: true };
  }
  if (!EDITABLE.has(e.status)) fail(409, 'Files can no longer be changed for this errand.');
  const ref = deps.db.doc(`errands/${body.errandId}/attachments/${body.attachmentId}`);
  const snap = await ref.get();
  if (!snap.exists) return { removed: true };
  await deleteParts(deps, body.errandId, body.attachmentId, snap.data().chunks);
  await ref.delete();
  await syncCount(deps, body.errandId);
  return { removed: true };
}

const ACTIONS = { start, chunk, finish, download, remove };

async function handleAttachments(req, deps) {
  try {
    const action = ACTIONS[req.body && req.body.action];
    if (!action) fail(400, 'Bad request');
    const uid = await caller(req, deps);
    if (deps.limit && !(await deps.limit(uid))) {
      fail(429, 'Too many requests. Wait a minute and try again.');
    }
    return { status: 200, json: await action(uid, req.body, deps) };
  } catch (e) {
    if (e instanceof AttachError) return { status: e.status, json: { error: e.message } };
    (deps.log || console.log)({ event: 'attachment_error', error: e.message });
    return { status: 500, json: { error: 'Something went wrong. Please try again.' } };
  }
}

/** Scheduled: removes parts of uploads abandoned for over an hour. */
async function sweepUploads(deps) {
  const q = await deps.db
    .collection('attachmentUploads')
    .where('startedAt', '<', deps.now - LIMITS.staleUploadMs)
    .get();
  for (const d of q.docs) {
    const u = d.data();
    await deleteParts(deps, u.errandId, d.id, u.chunks);
    await d.ref.delete();
  }
  return { abandonedUploads: q.docs.length };
}

module.exports = { handleAttachments, sweepUploads, checkContent, cleanName, LIMITS, TYPES };
