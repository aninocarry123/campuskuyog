// In-memory Firestore and FCM stand-ins shared by the job tests.
/** Firestore stand-in with where('status','==',x), update preconditions. */
function fakeDb(seed) {
  const docs = new Map(Object.entries(seed).map(([k, v]) => [k, { data: v, v: 1 }]));
  let auto = 0;
  const ref = (path) => ({
    path,
    id: path.split('/').pop(),
    async get() {
      const d = docs.get(path);
      return { exists: !!d, data: () => d && { ...d.data } };
    },
    async set(data) {
      docs.set(path, { data, v: 1 });
    },
    async update(patch, pre) {
      const d = docs.get(path);
      if (pre && pre.lastUpdateTime !== d.v) throw new Error('FAILED_PRECONDITION');
      docs.set(path, { data: { ...d.data, ...patch }, v: d.v + 1 });
    },
  });
  return {
    docs,
    data: (path) => docs.get(path) && docs.get(path).data,
    bump(path, patch) {
      const d = docs.get(path);
      docs.set(path, { data: { ...d.data, ...patch }, v: d.v + 1 });
    },
    doc: ref,
    collection(name) {
      const children = () =>
        [...docs.keys()].filter(
          (k) => k.startsWith(`${name}/`) && !k.slice(name.length + 1).includes('/'),
        );
      return {
        doc: () => ref(`${name}/auto${++auto}`),
        async get() {
          return { docs: children().map((k) => snap(k)) };
        },
        where(field, op, value) {
          return {
            async get() {
              return {
                docs: children()
                  .filter((k) => docs.get(k).data[field] === value)
                  .map((k) => snap(k)),
              };
            },
          };
        },
      };
    },
  };
  function snap(k) {
    const d = docs.get(k);
    return { id: k.split('/').pop(), ref: ref(k), updateTime: d.v, data: () => ({ ...d.data }) };
  }
}

function fakeMessaging() {
  const sent = [];
  return {
    sent,
    async sendEachForMulticast(m) {
      sent.push(m);
      return { successCount: m.tokens.length, responses: m.tokens.map(() => ({ success: true })) };
    },
  };
}

module.exports = { fakeDb, fakeMessaging };
