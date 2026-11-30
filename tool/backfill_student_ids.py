"""Reserve Student IDs for accounts created before `studentIds/` existed.

New registrations write `studentIds/{studentId} = {uid}` so an ID cannot be
registered twice. Older accounts have no reservation; this script adds the
missing ones. It never overwrites an existing reservation and reports any
Student ID claimed by two accounts so an admin can resolve it.

Usage (needs `firebase login` with access to the project):
    python tool/backfill_student_ids.py            # dry run, read-only
    python tool/backfill_student_ids.py --apply    # create reservations
"""
import json
import os
import sys
import urllib.error
import urllib.request

PROJECT = 'activity-57280'
BASE = (f'https://firestore.googleapis.com/v1/projects/{PROJECT}'
        '/databases/(default)/documents')
APPLY = '--apply' in sys.argv


def token():
    cfg = os.path.join(os.path.expanduser('~'), '.config', 'configstore',
                       'firebase-tools.json')
    return json.load(open(cfg, encoding='utf-8'))['tokens']['access_token']


TOKEN = token()


def call(url, body=None, method='GET'):
    req = urllib.request.Request(
        url, data=None if body is None else json.dumps(body).encode(),
        method=method, headers={'Authorization': 'Bearer ' + TOKEN,
                                'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        return e.code, {'error': e.read().decode()[:300]}


def list_all(collection):
    docs, page = [], None
    while True:
        url = f'{BASE}/{collection}?pageSize=300'
        if page:
            url += '&pageToken=' + page
        status, res = call(url)
        if status != 200:
            sys.exit(f'Cannot list {collection}: {res}')
        docs += res.get('documents', [])
        page = res.get('nextPageToken')
        if not page:
            return docs


def field(doc, name):
    v = doc.get('fields', {}).get(name, {})
    return v.get('stringValue')


students = list_all('students')
reserved = {d['name'].rsplit('/', 1)[1]: field(d, 'uid')
            for d in list_all('studentIds')}

by_sid = {}
for s in students:
    uid = s['name'].rsplit('/', 1)[1]
    sid = (field(s, 'studentId') or '').strip()
    if sid:
        by_sid.setdefault(sid, []).append(uid)

missing, conflicts = [], []
for sid, uids in sorted(by_sid.items()):
    if len(uids) > 1:
        conflicts.append((sid, uids))
    if sid not in reserved:
        missing.append((sid, uids[0]))
    elif reserved[sid] not in uids:
        conflicts.append((sid, uids + [f'reserved-by:{reserved[sid]}']))

print(f'students: {len(students)}  reserved IDs: {len(reserved)}  '
      f'missing reservations: {len(missing)}  conflicts: {len(conflicts)}')
for sid, uids in conflicts:
    print(f'  CONFLICT Student ID {sid}: accounts {uids} (resolve in admin)')

if not APPLY:
    print('Dry run only. Re-run with --apply to create the reservations.')
    sys.exit(0)

made = 0
for sid, uid in missing:
    if any(sid == c[0] for c in conflicts):
        continue  # leave duplicates for an admin to decide
    status, res = call(f'{BASE}/studentIds?documentId={sid}',
                       {'fields': {'uid': {'stringValue': uid}}}, 'POST')
    if status == 200:
        made += 1
    else:
        print(f'  failed {sid}: {status} {res}')
print(f'created {made} reservation(s)')
