"""Real restore test for a CampusKuyog backup, without touching live data.

Restores a backup file into the local Firestore emulator (an empty practice
database on this computer), then reads every backed-up document back by its
exact name and checks that it came back with exactly the same data.

Run it inside the emulator (Java is needed; free, no Firebase billing):
    firebase emulators:exec --only firestore --project demo-campuskuyog
        "python tool/restore_test.py backups/<file>.json"

The "demo-" project id means the emulator can never reach a real project.
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, 'firestore_backup.py')
PROJECT = 'demo-campuskuyog'


def run(*args):
    print('>', 'firestore_backup.py', *args[2:])
    r = subprocess.run([sys.executable, TOOL, *args], check=False)
    if r.returncode:
        sys.exit(f'Step failed: {" ".join(args)}')


def read_back(backup, host):
    """Fetch every document of the backup from the emulator (batchGet takes
    names in the request body, so IDs with ':' are no problem)."""
    sys.path.insert(0, HERE)
    import firestore_backup as fb
    docs = fb.load(backup)['documents']
    c = fb.Client(PROJECT, host)
    got = {}
    for i in range(0, len(docs), 100):
        names = [f"{c.root}/{d['path']}" for d in docs[i:i + 100]]
        for r in c.call('POST', f'{c.api}/{c.root}:batchGet',
                        {'documents': names}):
            if 'found' in r:
                path = r['found']['name'][len(c.root) + 1:]
                got[path] = r['found'].get('fields', {})
    missing = [d['path'] for d in docs if d['path'] not in got]
    changed = [d['path'] for d in docs
               if d['path'] in got and got[d['path']] != d['fields']]
    print(f'{len(docs)} documents in the backup: {len(got)} read back, '
          f'{len(missing)} missing, {len(changed)} different.')
    for p in (missing + changed)[:10]:
        print('  ', p)
    if missing or changed:
        sys.exit('RESTORE TEST FAILED')


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    backup = sys.argv[1]
    host = os.environ.get('FIRESTORE_EMULATOR_HOST')
    if not host:
        sys.exit('Not inside the emulator. Run it with firebase '
                 'emulators:exec (see the top of this file).')
    common = ['--project', PROJECT, '--emulator', host]
    run(*common, 'verify', backup)
    run(*common, 'restore', backup, '--yes')
    read_back(backup, host)
    print('\nRESTORE TEST PASSED: the backup restores completely.')


if __name__ == '__main__':
    main()
