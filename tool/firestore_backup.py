"""Firestore backup and restore for CampusKuyog (works on the free Spark plan).

Managed Firestore exports and point-in-time recovery need the Blaze plan, so
this script copies every document (including subcollections such as
errands/*/private and chats/*/messages) to a local JSON file through the
Firestore REST API, and can write a backup back.

It signs in with the Firebase CLI login of the responsible administrator
(`firebase login`); no service-account key is needed or stored. Requests made
with that login act as the project owner, so the security rules do not apply:
keep backup files private, they contain personal data.

Usage (from the project folder):
    python tool/firestore_backup.py backup                  # -> backups/
    python tool/firestore_backup.py verify  backups/<file>  # summary only
    python tool/firestore_backup.py restore backups/<file>  # dry run
    python tool/firestore_backup.py restore backups/<file> --yes
    python tool/firestore_backup.py restore backups/<file> --yes --only errands
    python tool/firestore_backup.py compare backups/<a> backups/<b>

Restore test without touching live data (Firestore emulator, free):
    firebase emulators:exec --only firestore --project demo-campuskuyog
        "python tool/firestore_backup.py --project demo-campuskuyog
         --emulator 127.0.0.1:8080 restore backups/<file> --yes"
    (tool/restore_test.py does this and compares every document.)

Restore overwrites each backed-up document with its saved contents. It does
not delete documents created after the backup was taken.
"""
import argparse
import datetime
import http.client
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter

DEFAULT_PROJECT = 'activity-57280'
API = 'https://firestore.googleapis.com/v1'


def token_path():
    return os.path.join(os.path.expanduser('~'), '.config', 'configstore',
                        'firebase-tools.json')


def read_token():
    try:
        with open(token_path(), encoding='utf-8') as f:
            return json.load(f)['tokens']['access_token']
    except (OSError, KeyError, ValueError):
        sys.exit('Not logged in. Run:  firebase login')


def wait(attempt, why):
    seconds = 2 ** attempt * 2  # 2, 4, 8, 16, 32
    print(f'  {why}; retrying in {seconds} s…', flush=True)
    time.sleep(seconds)


def refresh_token():
    """Any Firebase CLI command refreshes the saved access token."""
    exe = shutil.which('firebase') or shutil.which('firebase.cmd')
    if not exe:
        return False
    subprocess.run([exe, 'projects:list'], capture_output=True, check=False)
    return True


class Client:
    def __init__(self, project, emulator=None):
        self.root = f'projects/{project}/databases/(default)/documents'
        self.api = API
        if emulator:
            # Local Firestore emulator: never the live database. "owner"
            # is the emulator's admin token (security rules not applied).
            if not project.startswith('demo-'):
                sys.exit('Use a demo-... project id with --emulator.')
            self.api = f'http://{emulator}/v1'
            self.token = 'owner'
        else:
            self.token = read_token()
        self.retried = self.token == 'owner'

    # A backup makes over a thousand requests; on a shaky connection one of
    # them can drop. Retry dropped connections and server hiccups (429/5xx)
    # instead of losing the whole run.
    RETRIES = 5

    def call(self, method, url, body=None):
        data = json.dumps(body).encode() if body is not None else None
        for attempt in range(self.RETRIES + 1):
            req = urllib.request.Request(
                url, data=data, method=method,
                headers={'Authorization': 'Bearer ' + self.token,
                         'Content-Type': 'application/json'})
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    return json.load(r)
            except urllib.error.HTTPError as e:
                if e.code == 401 and not self.retried and refresh_token():
                    self.retried = True
                    self.token = read_token()
                    continue
                if e.code in (429, 500, 502, 503, 504) and attempt < self.RETRIES:
                    wait(attempt, f'server error {e.code}')
                    continue
                detail = e.read().decode()[:500]
                sys.exit(f'Firestore API error {e.code}: {detail}')
            except (urllib.error.URLError, http.client.HTTPException,
                    ConnectionError, TimeoutError) as e:
                if attempt == self.RETRIES:
                    sys.exit(f'Network error after {self.RETRIES} retries: {e}. '
                             'Check the internet connection and run the backup again.')
                wait(attempt, f'network error ({type(e).__name__})')

    def path(self, name):
        """A document name for a URL: IDs may hold ':' (phone notification
        tokens), which must be encoded or the API reads it as a method."""
        if name == self.root:
            return name
        rest = name[len(self.root) + 1:]
        return f'{self.root}/{urllib.parse.quote(rest, safe="/")}'

    def collection_ids(self, parent):
        ids, page = [], None
        while True:
            body = {'pageSize': 300}
            if page:
                body['pageToken'] = page
            res = self.call('POST', f'{self.api}/{self.path(parent)}:listCollectionIds', body)
            ids += res.get('collectionIds', [])
            page = res.get('nextPageToken')
            if not page:
                return ids

    def documents(self, parent, collection):
        page = None
        while True:
            q = {'pageSize': '300', 'showMissing': 'true'}
            if page:
                q['pageToken'] = page
            url = (f'{self.api}/{self.path(parent)}/{urllib.parse.quote(collection)}?'
                   + urllib.parse.urlencode(q))
            res = self.call('GET', url)
            yield from res.get('documents', [])
            page = res.get('nextPageToken')
            if not page:
                return

    def walk(self, parent):
        """Every document under parent, depth first, subcollections included."""
        for cid in self.collection_ids(parent):
            for d in self.documents(parent, cid):
                if 'fields' in d or 'createTime' in d:
                    yield d
                # Missing parents can still hold subcollections.
                yield from self.walk(d['name'])


def relative(name, root):
    return name[len(root) + 1:]


def backup(args):
    c = Client(args.project, args.emulator)
    docs = []
    for d in c.walk(c.root):
        docs.append({'path': relative(d['name'], c.root),
                     'fields': d.get('fields', {}),
                     'updateTime': d.get('updateTime')})
        if len(docs) % 200 == 0:
            print(f'  {len(docs)} documents…')
    stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
    os.makedirs(args.out, exist_ok=True)
    path = os.path.join(args.out, f'firestore-{args.project}-{stamp}.json')
    with open(path, 'w', encoding='utf-8') as f:
        json.dump({'project': args.project,
                   'createdAt': datetime.datetime.now().isoformat(),
                   'count': len(docs), 'documents': docs}, f)
    summary(docs)
    print(f'\nSaved {len(docs)} documents to {path}')
    print('Keep this file private: it contains personal data.')


def load(path):
    with open(path, encoding='utf-8') as f:
        data = json.load(f)
    docs = data.get('documents')
    if not isinstance(docs, list) or data.get('count') != len(docs):
        sys.exit('Backup file is incomplete or corrupted (count mismatch).')
    for d in docs:
        if not isinstance(d.get('path'), str) or not isinstance(
                d.get('fields'), dict):
            sys.exit(f'Backup file is corrupted near {d!r:.80}')
    return data


def summary(docs):
    per = Counter(d['path'].split('/')[0] for d in docs)
    for col, n in sorted(per.items()):
        print(f'  {col:<16} {n}')


def verify(args):
    data = load(args.file)
    print(f"Backup of {data['project']} taken {data['createdAt']}: "
          f"{data['count']} documents, file is consistent.")
    summary(data['documents'])


def restore(args):
    data = load(args.file)
    docs = data['documents']
    if args.only:
        docs = [d for d in docs if d['path'].split('/')[0] in args.only]
    if data['project'] != args.project and not args.yes:
        print(f"Note: backup is from {data['project']}, restoring into "
              f'{args.project}.')
    print(f'{len(docs)} documents would be written to {args.project}:')
    summary(docs)
    if not args.yes:
        print('\nDry run only. Add --yes to write them.')
        return
    c = Client(args.project, args.emulator)
    for i in range(0, len(docs), 400):
        chunk = docs[i:i + 400]
        res = c.call('POST', f'{c.api}/{c.root}:batchWrite', {'writes': [
            {'update': {'name': f"{c.root}/{d['path']}", 'fields': d['fields']}}
            for d in chunk]})
        failed = [s for s in res.get('status', []) if s.get('code')]
        if failed:
            sys.exit(f'{len(failed)} writes failed, e.g. {failed[0]}')
        print(f'  restored {min(i + 400, len(docs))}/{len(docs)}')
    print('Restore complete.')


def compare(args):
    """Every document in backup A is in backup B with the same fields."""
    a = {d['path']: d['fields'] for d in load(args.a)['documents']}
    b = {d['path']: d['fields'] for d in load(args.b)['documents']}
    missing = sorted(set(a) - set(b))
    changed = sorted(p for p in set(a) & set(b) if a[p] != b[p])
    extra = sorted(set(b) - set(a))
    print(f'{len(a)} documents in A, {len(b)} in B: {len(missing)} missing, '
          f'{len(changed)} different, {len(extra)} extra.')
    for p in (missing + changed)[:10]:
        print('  ', p)
    if missing or changed:
        sys.exit(1)
    print('Identical: every document came back with the same data.')


def main():
    p = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    p.add_argument('--project', default=DEFAULT_PROJECT)
    p.add_argument('--emulator', metavar='HOST:PORT',
                   help='use the local Firestore emulator (demo- project)')
    sub = p.add_subparsers(dest='cmd', required=True)
    b = sub.add_parser('backup')
    b.add_argument('--out', default='backups')
    v = sub.add_parser('verify')
    v.add_argument('file')
    r = sub.add_parser('restore')
    r.add_argument('file')
    r.add_argument('--yes', action='store_true', help='actually write')
    r.add_argument('--only', nargs='+', help='top-level collections only')
    c = sub.add_parser('compare')
    c.add_argument('a')
    c.add_argument('b')
    args = p.parse_args()
    {'backup': backup, 'verify': verify, 'restore': restore,
     'compare': compare}[args.cmd](args)


if __name__ == '__main__':
    main()
