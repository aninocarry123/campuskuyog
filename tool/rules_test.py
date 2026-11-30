"""Firestore security-rules test suite for CampusKuyog.

Runs firestore.rules against simulated requests through the Firebase Rules
API `projects.test` endpoint. Nothing is read from or written to the real
database: every document lookup (get/exists/getAfter) is mocked below.

The request payloads mirror what the Flutter app writes (see
lib/services/*.dart), so a passing run means "the backend accepts what the
frontend sends, and rejects what it must".

Usage (needs `firebase login` with access to the project):
    python tool/rules_test.py [project-id]
"""
import json
import os
import sys
import urllib.error
import urllib.request

PROJECT = sys.argv[1] if len(sys.argv) > 1 else 'activity-57280'
DB = '/databases/(default)/documents'
NOW = '2026-11-28T10:00:00Z'
NOW_MS = 1795860000000


def token():
    cfg = os.path.join(os.path.expanduser('~'), '.config', 'configstore',
                       'firebase-tools.json')
    return json.load(open(cfg, encoding='utf-8'))['tokens']['access_token']


# ------------------------------------------------------------------ fixtures

def student(uid, sid, status='approved', suspended=False, points=500):
    return {
        'uid': uid, 'studentId': sid, 'fullName': 'Test ' + uid, 'email': '',
        'program': 'BSIT', 'yearLevel': '3rd Year', 'phone': '',
        'points': points, 'serviceHours': 0, 'validationStatus': status,
        'verificationNote': '', 'shareDetails': False,
        'permissionRequested': False, 'deletionRequested': False,
        'suspended': suspended, 'available': True, 'breakUntil': None,
        'notifPrefs': {}, 'createdAt': NOW_MS,
    }


def errand(status='posted', runner=None, receipt=True, has_receipt=False,
           spend=120, item=95, fee=20, actual=None):
    return {
        'id': 'e1', 'number': 'E1001', 'requesterId': 'req', 'runnerId': runner,
        'category': 'Canteen / Food order', 'title': 'Adobo rice',
        'details': '1 rice meal', 'pickup': 'Main Canteen',
        'dropoff': 'Library', 'instructions': '', 'itemCost': item,
        'spendLimit': spend, 'serviceFee': fee, 'receiptRequired': receipt,
        'hasReceipt': has_receipt, 'actualCost': actual,
        'urgency': 'can_wait', 'timeLimitMinutes': 30,
        'deadlineAt': NOW_MS + 1800000, 'status': status, 'handoffPin': '',
        'archived': False, 'createdAt': NOW_MS, 'acceptedAt': None,
        'startedAt': None, 'deliveredAt': None, 'completedAt': None,
        'disputeReason': '', 'cancelReason': '',
    }


def doc(path):
    return f'{DB}/{path}'


def m_get(path, data):
    return {'function': 'get', 'args': [{'exactValue': doc(path)}],
            'result': {'value': {'data': data}}}


def m_get_after(path, data):
    return {'function': 'getAfter', 'args': [{'exactValue': doc(path)}],
            'result': {'value': {'data': data}}}


def m_exists(path, value=True):
    return {'function': 'exists', 'args': [{'exactValue': doc(path)}],
            'result': {'value': value}}


# Lookups every test may hit. Unlisted admins/receipts don't exist.
BASE_MOCKS = [
    m_get('students/req', student('req', '2024000001')),
    m_get('students/run', student('run', '2024000002')),
    m_get('students/new', student('new', '2024000003', status='pending')),
    m_get('students/sus', student('sus', '2024000004', suspended=True)),
    m_exists('students/req'), m_exists('students/run'),
    m_exists('students/new'), m_exists('students/sus'),
    m_exists('admins/admin1'),
    {'function': 'exists', 'args': [{'anyValue': {}}],
     'result': {'value': False}},
]


def case(name, expect, method, path, uid, *, resource=None, new=None,
         mocks=(), time=NOW):
    req = {'path': doc(path), 'method': method, 'time': time}
    if uid:
        req['auth'] = {'uid': uid}
    if new is not None:
        req['resource'] = {'data': new}
    tc = {'expectation': expect, 'request': req,
          'functionMocks': list(mocks) + BASE_MOCKS}
    if resource is not None:
        tc['resource'] = {'data': resource}
    return name, tc


def upd(old, **changes):
    d = dict(old)
    d.update(changes)
    return d


ALLOW, DENY = 'ALLOW', 'DENY'
pin_ok = m_get('errands/e1/private/pin',
               {'pin': '123456', 'expiresAt': '2026-11-28T10:05:00Z'})
pin_old = m_get('errands/e1/private/pin',
                {'pin': '123456', 'expiresAt': '2026-11-28T09:55:00Z'})


def errand_mock(e):
    return m_get('errands/e1', e)


def attempt(n, pin, runner='run'):
    return m_get(f'errands/e1/attempts/{n}',
                 {'pin': pin, 'runnerId': runner, 'at': NOW_MS})


def confirm(e, pin, n=1):
    return upd(e, status='handed_off', pinAttempt=pin, attemptNo=n,
               completedAt=NOW_MS)


def stats(sum_, count, rs=0, rc=0, qs=0, qc=0, last='e1_req'):
    return {'sum': sum_, 'count': count, 'runnerSum': rs, 'runnerCount': rc,
            'requesterSum': qs, 'requesterCount': qc, 'lastRatingId': last}


RATING = {'id': 'e1_req', 'errandId': 'e1', 'raterId': 'req',
          'rateeId': 'run', 'role': 'runner', 'stars': 4, 'feedback': '',
          'createdAt': NOW_MS}


posted = errand()
accepted = errand('accepted', runner='run')
inprog = errand('in_progress', runner='run')
inprog_r = errand('in_progress', runner='run', has_receipt=True)
awaiting = errand('awaiting_delivery', runner='run', has_receipt=True,
                  actual=100)
handed = errand('handed_off', runner='run', has_receipt=True, actual=100)

CASES = [
    # --- registration & verification
    case('register: new student (unsubmitted)', ALLOW, 'create',
         'students/u9', 'u9', new=student('u9', '2024999999', 'unsubmitted')),
    case('register: cannot self-verify', DENY, 'create', 'students/u9', 'u9',
         new=student('u9', '2024999999', 'approved')),
    case('register: cannot grant extra points', DENY, 'create',
         'students/u9', 'u9',
         new=student('u9', '2024999999', 'unsubmitted', points=9999)),
    case('register: reserve student ID', ALLOW, 'create',
         'studentIds/2024999999', 'u9', new={'uid': 'u9'}),
    case('register: cannot reserve ID for someone else', DENY, 'create',
         'studentIds/2024999999', 'u9', new={'uid': 'other'}),
    case('verify: upload own ID photo', ALLOW, 'create', 'verifications/u9',
         'u9', new={'uid': 'u9', 'studentId': '2024999999', 'fullName': 'X',
                    'program': 'BSIT', 'yearLevel': '1st Year',
                    'image': 'aGVsbG8=', 'submittedAt': NOW_MS}),
    case('verify: mark self pending', ALLOW, 'update', 'students/u9', 'u9',
         resource=student('u9', '2024999999', 'unsubmitted'),
         new=student('u9', '2024999999', 'pending')),
    case('verify: cannot jump to approved', DENY, 'update', 'students/u9',
         'u9', resource=student('u9', '2024999999', 'pending'),
         new=student('u9', '2024999999', 'approved')),
    case('verify: cannot unsuspend self', DENY, 'update', 'students/sus',
         'sus', resource=student('sus', '1', suspended=True),
         new=student('sus', '1', suspended=False)),
    case('profile: availability toggle', ALLOW, 'update', 'students/run',
         'run', resource=student('run', '2024000002'),
         new=upd(student('run', '2024000002'), available=False,
                 breakUntil=NOW_MS + 900000)),
    case('admin: approve verification', ALLOW, 'update', 'students/new',
         'admin1', resource=student('new', '3', 'pending'),
         new=student('new', '3', 'approved')),
    case('admin: read verification photo', ALLOW, 'get',
         'verifications/new', 'admin1', resource={'uid': 'new', 'image': 'x'}),
    case('other student cannot read ID photo', DENY, 'get',
         'verifications/new', 'run', resource={'uid': 'new', 'image': 'x'}),

    # --- posting
    case('post: verified student', ALLOW, 'create', 'errands/e1', 'req',
         new=posted),
    case('post: unverified student blocked', DENY, 'create', 'errands/e1',
         'new', new=upd(posted, requesterId='new')),
    case('post: suspended student blocked', DENY, 'create', 'errands/e1',
         'sus', new=upd(posted, requesterId='sus')),
    case('post: limit below item cost rejected', DENY, 'create',
         'errands/e1', 'req', new=upd(posted, spendLimit=50)),
    case('post: reward below minimum rejected', DENY, 'create',
         'errands/e1', 'req', new=upd(posted, serviceFee=5)),
    case('post: create private PIN', ALLOW, 'create',
         'errands/e1/private/pin', 'req',
         new={'pin': '123456', 'expiresAt': NOW},
         mocks=[m_get_after('errands/e1', posted)]),

    # --- accepting
    case('accept: verified runner', ALLOW, 'update', 'errands/e1', 'run',
         resource=posted,
         new=upd(posted, status='accepted', runnerId='run',
                 acceptedAt=NOW_MS)),
    case('accept: already taken', DENY, 'update', 'errands/e1', 'run',
         resource=upd(posted, runnerId='someone'),
         new=upd(posted, status='accepted', runnerId='run')),
    case('accept: own errand', DENY, 'update', 'errands/e1', 'req',
         resource=posted,
         new=upd(posted, status='accepted', runnerId='req')),
    case('accept: unverified runner', DENY, 'update', 'errands/e1', 'new',
         resource=posted,
         new=upd(posted, status='accepted', runnerId='new')),

    # --- execution
    case('runner starts', ALLOW, 'update', 'errands/e1', 'run',
         resource=accepted,
         new=upd(accepted, status='in_progress', startedAt=NOW_MS)),
    case('requester cannot start', DENY, 'update', 'errands/e1', 'req',
         resource=accepted, new=upd(accepted, status='in_progress')),
    case('runner uploads receipt photo', ALLOW, 'create',
         'errands/e1/receipt/main', 'run',
         new={'image': 'aGVsbG8=', 'runnerId': 'run', 'uploadedAt': NOW_MS},
         mocks=[errand_mock(inprog)]),
    case('runner flags receipt uploaded', ALLOW, 'update', 'errands/e1',
         'run', resource=inprog, new=upd(inprog, hasReceipt=True),
         mocks=[m_exists('errands/e1/receipt/main')]),
    case('receipt flag without photo', DENY, 'update', 'errands/e1', 'run',
         resource=inprog, new=upd(inprog, hasReceipt=True)),
    case('awaiting: cost within limit', ALLOW, 'update', 'errands/e1', 'run',
         resource=inprog_r,
         new=upd(inprog_r, status='awaiting_delivery', actualCost=110,
                 deliveredAt=NOW_MS)),
    case('awaiting: cost above limit rejected', DENY, 'update', 'errands/e1',
         'run', resource=inprog_r,
         new=upd(inprog_r, status='awaiting_delivery', actualCost=150,
                 deliveredAt=NOW_MS)),
    case('awaiting: receipt required first', DENY, 'update', 'errands/e1',
         'run', resource=inprog,
         new=upd(inprog, status='awaiting_delivery', actualCost=90,
                 deliveredAt=NOW_MS)),
    case('requester raises spending limit', ALLOW, 'update', 'errands/e1',
         'req', resource=inprog, new=upd(inprog, spendLimit=200)),
    case('runner cannot raise spending limit', DENY, 'update', 'errands/e1',
         'run', resource=inprog, new=upd(inprog, spendLimit=200)),

    # --- hand-off
    case('requester refreshes PIN', ALLOW, 'update',
         'errands/e1/private/pin', 'req',
         resource={'pin': '111111', 'expiresAt': NOW},
         new={'pin': '123456', 'expiresAt': '2026-11-28T10:10:00Z'},
         mocks=[errand_mock(awaiting)]),
    case('PIN validity capped at 15 min', DENY, 'update',
         'errands/e1/private/pin', 'req',
         resource={'pin': '111111', 'expiresAt': NOW},
         new={'pin': '123456', 'expiresAt': '2026-11-29T10:00:00Z'},
         mocks=[errand_mock(awaiting)]),
    case('runner cannot read PIN', DENY, 'get', 'errands/e1/private/pin',
         'run', resource={'pin': '123456'}, mocks=[errand_mock(awaiting)]),
    case('confirm: correct PIN (attempt 1)', ALLOW, 'update', 'errands/e1',
         'run', resource=awaiting, new=confirm(awaiting, '123456'),
         mocks=[pin_ok, attempt(1, '123456')]),
    case('confirm: wrong PIN', DENY, 'update', 'errands/e1', 'run',
         resource=awaiting, new=confirm(awaiting, '000000'),
         mocks=[pin_ok, attempt(1, '000000')]),
    case('confirm: guess not recorded as attempt', DENY, 'update',
         'errands/e1', 'run', resource=awaiting,
         new=confirm(awaiting, '123456', 2),
         mocks=[pin_ok, attempt(1, '000000'), attempt(2, '000000')]),
    case('confirm: attempt 6 not allowed', DENY, 'update', 'errands/e1',
         'run', resource=awaiting, new=confirm(awaiting, '123456', 6),
         mocks=[pin_ok, attempt(6, '123456')]),
    case('confirm: expired PIN', DENY, 'update', 'errands/e1', 'run',
         resource=awaiting, new=confirm(awaiting, '123456'),
         mocks=[pin_old, attempt(1, '123456')]),
    case('confirm: reuse after completion', DENY, 'update', 'errands/e1',
         'run', resource=handed, new=confirm(handed, '123456'),
         mocks=[pin_ok, attempt(1, '123456')]),
    case('confirm: skip receipt step', DENY, 'update', 'errands/e1', 'run',
         resource=inprog, new=confirm(inprog, '123456'),
         mocks=[pin_ok, attempt(1, '123456')]),
    case('confirm: no-purchase errand from in_progress', ALLOW, 'update',
         'errands/e1', 'run',
         resource=upd(inprog, receiptRequired=False, spendLimit=0, itemCost=0),
         new=confirm(upd(inprog, receiptRequired=False, spendLimit=0,
                         itemCost=0), '123456'),
         mocks=[pin_ok, attempt(1, '123456')]),
    case('attempt: runner records guess 1', ALLOW, 'create',
         'errands/e1/attempts/1', 'run',
         new={'pin': '123456', 'runnerId': 'run', 'at': NOW_MS},
         mocks=[errand_mock(awaiting)]),
    case('attempt: no 6th guess', DENY, 'create', 'errands/e1/attempts/6',
         'run', new={'pin': '123456', 'runnerId': 'run', 'at': NOW_MS},
         mocks=[errand_mock(awaiting)]),
    case('attempt: cannot overwrite a guess', DENY, 'update',
         'errands/e1/attempts/1', 'run',
         resource={'pin': '000000', 'runnerId': 'run', 'at': NOW_MS},
         new={'pin': '123456', 'runnerId': 'run', 'at': NOW_MS},
         mocks=[errand_mock(awaiting)]),
    case('attempt: requester can reset', ALLOW, 'delete',
         'errands/e1/attempts/1', 'req',
         resource={'pin': '000000', 'runnerId': 'run', 'at': NOW_MS},
         mocks=[errand_mock(awaiting)]),
    case('attempt: runner cannot reset', DENY, 'delete',
         'errands/e1/attempts/1', 'run',
         resource={'pin': '000000', 'runnerId': 'run', 'at': NOW_MS},
         mocks=[errand_mock(awaiting)]),

    # --- payment, cancel, dispute
    case('requester pays', ALLOW, 'update', 'errands/e1', 'req',
         resource=handed, new=upd(handed, status='paid')),
    case('requester cancels pending', ALLOW, 'update', 'errands/e1', 'req',
         resource=posted, new=upd(posted, status='cancelled')),
    case('cannot cancel after accept', DENY, 'update', 'errands/e1', 'req',
         resource=accepted, new=upd(accepted, status='cancelled')),
    case('runner raises dispute', ALLOW, 'update', 'errands/e1', 'run',
         resource=awaiting,
         new=upd(awaiting, status='disputed', disputeReason='Overcharged')),
    case('outsider cannot dispute', DENY, 'update', 'errands/e1', 'new',
         resource=awaiting, new=upd(awaiting, status='disputed')),
    case('admin settles dispute', ALLOW, 'update', 'errands/e1', 'admin1',
         resource=upd(awaiting, status='disputed'),
         new=upd(awaiting, status='cancelled')),

    # --- notifications
    case('notify other party', ALLOW, 'create', 'notifications/n1', 'run',
         new={'id': 'n1', 'toUid': 'req', 'fromUid': 'run',
              'type': 'accepted', 'title': 'Runner accepted',
              'body': 'Hi', 'errandId': 'e1', 'read': False,
              'createdAt': NOW_MS}),
    case('cannot forge sender', DENY, 'create', 'notifications/n1', 'run',
         new={'id': 'n1', 'toUid': 'req', 'fromUid': 'admin1',
              'type': 'system', 'title': 'x', 'body': 'x', 'read': False,
              'createdAt': NOW_MS}),
    case('read own notification', ALLOW, 'get', 'notifications/n1', 'req',
         resource={'toUid': 'req', 'read': False}),
    case('cannot read others notification', DENY, 'get', 'notifications/n1',
         'run', resource={'toUid': 'req', 'read': False}),
    case('mark notification read', ALLOW, 'update', 'notifications/n1',
         'req', resource={'toUid': 'req', 'read': False},
         new={'toUid': 'req', 'read': True}),

    # --- chat
    case('chat: check before it exists', ALLOW, 'get', 'chats/e1', 'run',
         mocks=[errand_mock(accepted)]),
    case('chat: outsider cannot open', DENY, 'get', 'chats/e1', 'new',
         mocks=[errand_mock(accepted)]),
    case('chat: inbox query', ALLOW, 'list', 'chats/e1', 'req',
         resource={'participants': ['req', 'run']}),
    case('chat: create between participants', ALLOW, 'create', 'chats/e1',
         'run', new={'participants': ['req', 'run'], 'errandId': 'e1',
                     'errandNumber': 'E1001', 'errandTitle': 'Adobo',
                     'lastMessage': '', 'lastSender': '', 'lastAt': NOW_MS,
                     'readAt': {}}, mocks=[errand_mock(accepted)]),
    case('chat: outsider cannot create', DENY, 'create', 'chats/e1', 'new',
         new={'participants': ['req', 'run']}, mocks=[errand_mock(accepted)]),
    case('chat: send message', ALLOW, 'create', 'chats/e1/messages/m1',
         'req', new={'senderId': 'req', 'text': 'Hello', 'createdAt': NOW_MS},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: outsider cannot read', DENY, 'get', 'chats/e1/messages/m1',
         'new', resource={'senderId': 'req', 'text': 'x'},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: update last message', ALLOW, 'update', 'chats/e1', 'req',
         resource={'participants': ['req', 'run'], 'lastMessage': '',
                   'lastSender': '', 'lastAt': 0, 'readAt': {}},
         new={'participants': ['req', 'run'], 'lastMessage': 'Hello',
              'lastSender': 'req', 'lastAt': NOW_MS,
              'readAt': {'req': NOW_MS}}),

    # --- ratings & reports
    case('rate runner after completion', ALLOW, 'create',
         'ratings/e1_req', 'req',
         new={'id': 'e1_req', 'errandId': 'e1', 'raterId': 'req',
              'rateeId': 'run', 'role': 'runner', 'stars': 5,
              'feedback': 'Fast!', 'createdAt': NOW_MS},
         mocks=[errand_mock(handed)]),
    case('cannot rate before completion', DENY, 'create', 'ratings/e1_req',
         'req', new={'id': 'e1_req', 'errandId': 'e1', 'raterId': 'req',
                     'rateeId': 'run', 'role': 'runner', 'stars': 5,
                     'feedback': '', 'createdAt': NOW_MS},
         mocks=[errand_mock(awaiting)]),
    case('stars must be 1-5', DENY, 'create', 'ratings/e1_req', 'req',
         new={'id': 'e1_req', 'errandId': 'e1', 'raterId': 'req',
              'rateeId': 'run', 'role': 'runner', 'stars': 9,
              'feedback': '', 'createdAt': NOW_MS},
         mocks=[errand_mock(handed)]),
    case('stats: first rating creates totals', ALLOW, 'create',
         'ratingStats/run', 'req', new=stats(4, 1, rs=4, rc=1),
         mocks=[m_get_after('ratings/e1_req', RATING)]),
    case('stats: add rating to totals', ALLOW, 'update', 'ratingStats/run',
         'req', resource=stats(9, 2, rs=9, rc=2, last='e0_x'),
         new=stats(13, 3, rs=13, rc=3),
         mocks=[m_get_after('ratings/e1_req', RATING)]),
    case('stats: cannot inflate totals', DENY, 'update', 'ratingStats/run',
         'req', resource=stats(9, 2, rs=9, rc=2, last='e0_x'),
         new=stats(15, 3, rs=15, rc=3),
         mocks=[m_get_after('ratings/e1_req', RATING)]),
    case('stats: cannot write without a rating', DENY, 'update',
         'ratingStats/run', 'req', resource=stats(9, 2, rs=9, rc=2),
         new=stats(10, 3, rs=10, rc=3, last='nope'),
         mocks=[m_get_after('ratings/nope', {})]),
    case('stats: cannot re-count existing rating', DENY, 'update',
         'ratingStats/run', 'req', resource=stats(9, 2, rs=9, rc=2),
         new=stats(13, 3, rs=13, rc=3),
         mocks=[m_get_after('ratings/e1_req', RATING),
                m_exists('ratings/e1_req')]),
    case('device: save own push token', ALLOW, 'create',
         'students/req/devices/tok123', 'req',
         new={'token': 'tok123', 'platform': 'android', 'updatedAt': NOW_MS}),
    case('device: cannot register for others', DENY, 'create',
         'students/run/devices/tok123', 'req',
         new={'token': 'tok123', 'platform': 'android', 'updatedAt': NOW_MS}),
    case('file report', ALLOW, 'create', 'reports/r1', 'req',
         new={'id': 'r1', 'reporterId': 'req', 'reportedId': 'run',
              'errandId': 'e1', 'type': 'report', 'reason': 'Rude',
              'details': 'Details here', 'status': 'open',
              'resolution': '', 'createdAt': NOW_MS, 'resolvedAt': None}),
    case('reports private from reported user', DENY, 'get', 'reports/r1',
         'run', resource={'reporterId': 'req', 'reportedId': 'run'}),
    case('admin resolves report', ALLOW, 'update', 'reports/r1', 'admin1',
         resource={'reporterId': 'req', 'status': 'open'},
         new={'reporterId': 'req', 'status': 'resolved'}),

    # --- profile photos
    case('avatar: upload own photo', ALLOW, 'create', 'avatars/req', 'req',
         new={'image': 'aGVsbG8=', 'updatedAt': NOW_MS}),
    case('avatar: replace own photo', ALLOW, 'update', 'avatars/req', 'req',
         resource={'image': 'b2xk', 'updatedAt': 1},
         new={'image': 'bmV3', 'updatedAt': NOW_MS}),
    case('avatar: cannot upload for others', DENY, 'create', 'avatars/run',
         'req', new={'image': 'aGVsbG8=', 'updatedAt': NOW_MS}),
    case('avatar: oversized rejected', DENY, 'create', 'avatars/req', 'req',
         new={'image': 'A' * 290000, 'updatedAt': NOW_MS}),
    case('avatar: extra fields rejected', DENY, 'create', 'avatars/req',
         'req', new={'image': 'aGVsbG8=', 'updatedAt': NOW_MS,
                     'isAdmin': True}),
    case('avatar: remove own photo', ALLOW, 'delete', 'avatars/req', 'req',
         resource={'image': 'b2xk', 'updatedAt': 1}),
    case('avatar: admin can view', ALLOW, 'get', 'avatars/req', 'admin1',
         resource={'image': 'b2xk', 'updatedAt': 1}),
    case('avatar: other students cannot view', DENY, 'get', 'avatars/req',
         'run', resource={'image': 'b2xk', 'updatedAt': 1}),

    # --- anonymous
    case('signed-out users read nothing', DENY, 'get', 'errands/e1', None,
         resource=posted),
]


def main():
    source = open('firestore.rules', encoding='utf-8').read()
    body = {
        'source': {'files': [{'name': 'firestore.rules', 'content': source}]},
        'testSuite': {'testCases': [tc for _, tc in CASES]},
    }
    req = urllib.request.Request(
        f'https://firebaserules.googleapis.com/v1/projects/{PROJECT}:test',
        data=json.dumps(body).encode(), method='POST',
        headers={'Authorization': 'Bearer ' + token(),
                 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            res = json.load(r)
    except urllib.error.HTTPError as e:
        print('API error', e.code, e.read().decode()[:2000])
        return 2

    if res.get('issues'):
        print('Rules compile issues:')
        for i in res['issues']:
            pos = i.get('sourcePosition', {})
            print(f"  {i.get('severity')} line {pos.get('line')}: "
                  f"{i.get('description')}")
    failed = 0
    for (name, _), r in zip(CASES, res.get('testResults', [])):
        ok = r.get('state') == 'SUCCESS'
        failed += not ok
        print(f"{'PASS' if ok else 'FAIL'}  {name}")
        if not ok:
            for d in r.get('debugMessages', [])[:4]:
                print('       ', d)
            for e in r.get('errorPosition', {}) and [r['errorPosition']]:
                print('        at line', e.get('line'))
    print(f'\n{len(CASES) - failed}/{len(CASES)} passed')
    return 1 if failed or res.get('issues') else 0


if __name__ == '__main__':
    sys.exit(main())
