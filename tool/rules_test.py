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


def m_exists_after(path, value=True):
    return {'function': 'existsAfter', 'args': [{'exactValue': doc(path)}],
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
         mocks=(), time=NOW, email=None, email_verified=None):
    req = {'path': doc(path), 'method': method, 'time': time}
    if uid:
        req['auth'] = {'uid': uid}
        token = {}
        if email:
            token['email'] = email
        if email_verified is not None:
            token['email_verified'] = email_verified
        if token:
            req['auth']['token'] = token
    if new is not None:
        req['resource'] = {'data': new}
    # A test's own mock replaces the default for the same lookup.
    own = {(m['function'], json.dumps(m['args'])) for m in mocks}
    base = [m for m in BASE_MOCKS
            if (m['function'], json.dumps(m['args'])) not in own]
    tc = {'expectation': expect, 'request': req,
          'functionMocks': list(mocks) + base}
    if resource is not None:
        tc['resource'] = {'data': resource}
    return name, tc


def admin_doc(role='admin'):
    return {'fullName': 'New Admin', 'office': 'OSA', 'email': 'n@x',
            'role': role, 'status': 'active', 'createdAt': NOW_MS}


def upd(old, **changes):
    d = dict(old)
    d.update(changes)
    return d


def archive(old, by='admin1', at=NOW_MS):
    """What FirestoreService.archiveErrand writes."""
    return upd(old, archived=True, archivedAt=at, archivedBy=by, details='',
               instructions='', requesterId='', runnerId=None)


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


def log_entry(action='approve_errand', admin='admin1', target='e1',
              reason=''):
    return {'adminId': admin, 'action': action, 'targetType': 'errand',
            'targetId': target, 'reason': reason, 'reportId': None,
            'at': NOW_MS}


def log_after(action, admin='admin1', target='e1'):
    """The audit entry an admin decision points to (same transaction)."""
    return m_get_after('adminLogs/L1', log_entry(action, admin, target))


def approve(e, by='admin1'):
    return upd(e, status='posted', reviewedBy=by, reviewedAt=NOW_MS,
               reviewLogId='L1', deadlineAt=NOW_MS + 1800000)


def review(e, status, note, by='admin1'):
    return upd(e, status=status, reviewedBy=by, reviewedAt=NOW_MS,
               reviewLogId='L1', reviewNote=note)


def errand_report(reporter='run', **changes):
    r = {'id': f'errand_e1_{reporter}', 'reporterId': reporter,
         'reportedId': 'req', 'errandId': 'e1', 'type': 'errand',
         'reason': 'Fraud or scam attempt', 'details': 'Asks for GCash first',
         'status': 'open', 'resolution': '', 'createdAt': NOW_MS,
         'resolvedAt': None}
    r.update(changes)
    return r


def txn(item_pay='cash', fee_pay='cash', item=100, fee=20, runner='run',
        **changes):
    pts = (item if item_pay == 'points' else 0) + \
          (fee if fee_pay == 'points' else 0)
    t = {'id': 'e1', 'errandId': 'e1', 'requesterId': 'req',
         'runnerId': runner, 'itemCost': item, 'serviceFee': fee,
         'itemPayMethod': item_pay, 'feePayMethod': fee_pay,
         'pointsToRunner': pts, 'hoursEarned': pts / 200,
         'createdAt': NOW_MS}
    t.update(changes)
    return t


def balance_after(points):
    return m_get_after('students/req', student('req', '2024000001',
                                               points=points))


def notif(to='req', frm='run', type_='delivered', errand_id='e1'):
    n = {'id': 'n1', 'toUid': to, 'fromUid': frm, 'type': type_,
         'title': 'Runner is on the way', 'body': 'E1001', 'read': False,
         'createdAt': NOW_MS}
    if errand_id:
        n['errandId'] = errand_id
    return n


def activity(uid='req', type_='sign_in', **changes):
    a = {'uid': uid, 'type': type_, 'role': 'student',
         'platform': 'android', 'at': NOW_MS}
    a.update(changes)
    return a


def ehash(email):
    import hashlib
    return hashlib.sha256(email.strip().lower().encode()).hexdigest()


def failed(email='stud@gmail.com', **changes):
    """What FirestoreService.recordFailedSignIn writes."""
    f = {'type': 'sign_in_failed', 'emailHash': ehash(email),
         'emailHint': 'st***@gmail.com', 'reason': 'wrong_password',
         'role': 'student', 'platform': 'web', 'at': NOW_MS}
    f.update(changes)
    return f


# A new errand stamps the poster's profile with the request time.
POST_STAMP = [m_get_after('students/req',
                          dict(student('req', '2024000001'), lastPostAt=NOW))]


def posted_recently(seconds_ago):
    t = f'2026-11-28T09:59:{60 - seconds_ago:02d}Z' if seconds_ago <= 60         else '2026-11-28T09:50:00Z'
    return [m_get('students/req',
                  dict(student('req', '2024000001'), lastPostAt=t))]


ROSTER_ON = [m_exists('config/registration'),
             m_get('config/registration', {'requireRoster': True})]


RATING = {'id': 'e1_req', 'errandId': 'e1', 'raterId': 'req',
          'rateeId': 'run', 'role': 'runner', 'stars': 4, 'feedback': '',
          'createdAt': NOW_MS}


posted = errand()                 # approved by an admin, open to runners
pending = errand('pending')       # submitted, awaiting admin approval
declined = upd(errand('declined'), reviewedBy='admin1', reviewNote='No')
late = upd(errand(), deadlineAt=NOW_MS - 60000)    # open, deadline passed
expired = upd(errand('expired'), deadlineAt=NOW_MS - 60000,
              expiredAt=NOW_MS - 30000)


running = errand('accepted', runner='run')            # nothing bought yet
overdue = upd(running, deadlineAt=NOW_MS - 16 * 60000)  # 16 min past deadline
bought = upd(running, status='awaiting_delivery', hasReceipt=True,
             actualCost=110)
asked = upd(bought, cancelRequestedBy='run', cancelRequestReason='Shop closed',
            cancelRequestedAt=NOW_MS)
gone = upd(errand('cancelled', runner='run'), cancelReason='x',
           cancelledBy='run', cancelledAt=NOW_MS)


def cancelled(e, by, reason):
    return upd(e, status='cancelled', cancelReason=reason, cancelledBy=by,
               cancelledAt=NOW_MS)


def cancel_request(e, by, reason='Shop closed'):
    return upd(e, cancelRequestedBy=by, cancelRequestReason=reason,
               cancelRequestedAt=NOW_MS)


asked_clean = cancel_request(running, 'run')      # nothing bought yet
asked_old = upd(asked, cancelRequestedAt=NOW_MS - 31 * 60000)  # no reply 31 min
escalated = upd(asked_old, cancelEscalatedAt=NOW_MS - 60000,
                cancelEscalation='no_response', cancelEscalatedBy='system')
agreed_old = upd(asked, cancelEscalatedAt=NOW_MS - 60000,
                 cancelEscalation='agreed_after_purchase', cancelEscalatedBy='req',
                 cancelAgreedBy='req')
NO_ESC = dict(cancelEscalatedAt=None, cancelEscalation=None,
              cancelEscalatedBy=None, cancelAgreedBy=None)


def agreed(e, by):
    """Agreement after a purchase: delivery cancelled, expense pending."""
    return upd(cancelled(e, by, 'Cancelled by agreement: ' + e['cancelRequestReason']),
               settlementStatus='pending', settlementRequestedAt=NOW_MS)


def escalate(e, by, kind='no_response', **extra):
    return upd(e, cancelEscalatedAt=NOW_MS, cancelEscalation=kind,
               cancelEscalatedBy=by, **extra)


pending_settle = None  # set below, after agreed()


def withdraw(e):
    return upd(e, cancelRequestedBy=None, cancelRequestReason='',
               cancelRequestedAt=None, **NO_ESC)


def resolve(e, outcome, note='Receipt checked', by='admin1', **extra):
    """What FirestoreService.resolveCancel writes (with its log entry)."""
    d = upd(e, cancelResolvedBy=by, cancelResolvedAt=NOW_MS,
            cancelResolution=outcome, cancelResolutionNote=note,
            cancelResolutionLogId='log1', **extra)
    if outcome == 'cancelled':
        d = upd(d, status='cancelled', cancelledBy=by, cancelledAt=NOW_MS,
                cancelReason='Cancelled by USG/OSA: ' + note)
    elif outcome == 'completed':
        d = upd(d, status='handed_off', completedAt=NOW_MS)
    else:
        d = withdraw(d)
    return d


def _late_fixtures():
    global pending_settle
    pending_settle = agreed(asked, 'req')


def resolve_log(action='resolve_cancel', admin='admin1', target='e1'):
    return m_get_after('adminLogs/log1', log_entry(action, admin, target))


LOCK = {'errandId': 'e1', 'at': NOW_MS}


def lock_after(eid):
    return m_get_after('runnerActive/run', {'errandId': eid, 'at': NOW_MS})


def accepted_after(eid):
    return m_get_after(f'errands/{eid}', upd(posted, status='accepted',
                                             runnerId='run'))


def old_errand(status):
    return [m_exists('errands/old'),
            m_get('errands/old', upd(errand(status, runner='run'), id='old'))]


def settle(e, by='admin1', note='Requester pays P110 in cash'):
    """What FirestoreService.settleExpense writes (with its log entry)."""
    return upd(e, settlementStatus='settled', settledBy=by, settledAt=NOW_MS,
               settlementNote=note, settlementLogId='log2')


def settle_log(action='settle_expense', admin='admin1'):
    return m_get_after('adminLogs/log2', log_entry(action, admin, 'e1'))


def hours_pending(**changes):
    return upd(errand('hours_pending', runner='run'), **changes)


def decided(status, remarks='', by='admin1', at=NOW_MS):
    """What FirestoreService.decideHours writes on the errand."""
    return upd(hours_pending(), status=status, hoursReviewedBy=by,
               hoursReviewedAt=at, hoursRemarks=remarks, hoursLogId='L1')


def hours_tx():
    # 120 points paid -> 0.6 hours (100 points = 30 minutes).
    return m_get('transactions/e1', txn('points', 'points'))


def runner_after(hours):
    r = student('run', '2024000002')
    r['serviceHours'] = hours
    return m_get_after('students/run', r)


def requester_after(points):
    return m_get_after('students/req', student('req', '2024000001',
                                               points=points))


def settled_hours(base=None, by='admin1', remark='Processed by OSA',
                  at=NOW_MS):
    """What FirestoreService.settleHours writes on an approved errand."""
    return upd(base or decided('approved'), hoursSettledBy=by,
               hoursSettledAt=at, hoursSettlementRemark=remark,
               hoursSettleLogId='L2')


def settle_hours_log(action='settle_hours', admin='admin1'):
    return m_get_after('adminLogs/L2', log_entry(action, admin, 'e1'))


def edit(e, **changes):
    """What FirestoreService.editOwnErrand writes: new details, back to
    review, edit time and count."""
    d = upd(e, title='Pancit + iced tea', details='2 meals', pickup='Stall 2',
            dropoff='Gym', itemCost=150, spendLimit=180, serviceFee=25,
            urgency='needed_now', timeLimitMinutes=60,
            deadlineAt=NOW_MS + 3600000, status='pending', editedAt=NOW_MS,
            editCount=e.get('editCount', 0) + 1)
    d.update(changes)
    return d


def renew(e, minutes=30):
    """What FirestoreService.renewErrand writes."""
    return upd(e, status='posted', timeLimitMinutes=minutes, renewedAt=NOW_MS,
               deadlineAt=NOW_MS + minutes * 60000,
               renewCount=e.get('renewCount', 0) + 1)
removed = upd(errand('removed', runner='run'), reviewedBy='admin1',
              reviewNote='Scam')
accepted = errand('accepted', runner='run')
inprog = errand('in_progress', runner='run')
inprog_r = errand('in_progress', runner='run', has_receipt=True)
awaiting = errand('awaiting_delivery', runner='run', has_receipt=True,
                  actual=100)
handed = errand('handed_off', runner='run', has_receipt=True, actual=100)

# --- points-to-hours conversion

def runner_doc(earned=None, **changes):
    r = student('run', '2024000002')
    if earned is not None:
        r['earnedPoints'] = earned
    r.update(changes)
    return r


def paid_run(**changes):
    return upd(errand('paid', runner='run'), **changes)


def credited_errand(**changes):
    """What FirestoreService.creditEarnedPoints writes on the errand."""
    return upd(paid_run(pointsCredited=True, pointsCreditedAt=NOW_MS),
               **changes)


def conversion(points=120, status='pending', uid='run', **changes):
    """What FirestoreService.convertPoints creates (120 points = 0.6 h)."""
    d = {'id': 'c1', 'uid': uid, 'points': points, 'hours': points / 200,
         'status': status, 'createdAt': NOW_MS}
    d.update(changes)
    return d


def conv_decided(status, remarks='', by='admin1', at=NOW_MS):
    """What FirestoreService.decideConversion writes."""
    return upd(conversion(), status=status, reviewedBy=by, reviewedAt=at,
               remarks=remarks, logId='L1')


def conv_settled(by='admin1', remark='Processed by OSA', at=NOW_MS):
    """What FirestoreService.settleConversion writes."""
    return upd(conv_decided('approved'), settledBy=by, settledAt=at,
               settlementRemark=remark, settleLogId='L2')


def conv_log(action, admin='admin1', lid='L1'):
    return m_get_after(f'adminLogs/{lid}',
                       upd(log_entry(action, admin, 'c1'),
                           targetType='conversion'))


def run_after(**changes):
    return m_get_after('students/run', runner_doc(**changes))


_late_fixtures()
ID_PHOTO = {'uid': 'u9', 'studentId': '2024999999', 'fullName': 'X',
            'program': 'BSIT', 'yearLevel': '1st Year',
            'image': 'aGVsbG8=', 'submittedAt': NOW_MS}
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
         'u9', email_verified=True, new=ID_PHOTO),
    case('verify: ID photo needs a confirmed email', DENY, 'create',
         'verifications/u9', 'u9', email_verified=False, new=ID_PHOTO),
    case('verify: mark self pending', ALLOW, 'update', 'students/u9', 'u9',
         email_verified=True,
         resource=student('u9', '2024999999', 'unsubmitted'),
         new=student('u9', '2024999999', 'pending')),
    case('verify: pending needs a confirmed email', DENY, 'update',
         'students/u9', 'u9', email_verified=False,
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

    # --- posting (every request waits for admin approval)
    case('post: verified student submits for approval', ALLOW, 'create',
         'errands/e1', 'req', new=pending, mocks=POST_STAMP),
    case('post: must stamp the poster (rate limit)', DENY, 'create',
         'errands/e1', 'req', new=pending,
         mocks=[m_get_after('students/req', student('req', '2024000001'))]),
    case('post: second errand within a minute blocked', DENY, 'create',
         'errands/e1', 'req', new=pending,
         mocks=POST_STAMP + posted_recently(30)),
    case('post: allowed again after a minute', ALLOW, 'create',
         'errands/e1', 'req', new=pending,
         mocks=POST_STAMP + posted_recently(600)),
    case('profile: post stamp must be server time', DENY, 'update',
         'students/req', 'req', resource=student('req', '2024000001'),
         new=dict(student('req', '2024000001'),
                  lastPostAt='2020-01-01T00:00:00Z')),
    case('post: cannot skip approval (status posted)', DENY, 'create',
         'errands/e1', 'req', new=posted),
    case('post: cannot forge an approval', DENY, 'create', 'errands/e1',
         'req', new=upd(pending, reviewedBy='admin1', reviewedAt=NOW_MS)),
    case('post: unverified student blocked', DENY, 'create', 'errands/e1',
         'new', new=upd(pending, requesterId='new')),
    case('post: suspended student blocked', DENY, 'create', 'errands/e1',
         'sus', new=upd(pending, requesterId='sus')),
    case('post: limit below item cost rejected', DENY, 'create',
         'errands/e1', 'req', new=upd(pending, spendLimit=50)),
    case('post: reward below minimum (P4) rejected', DENY, 'create',
         'errands/e1', 'req', new=upd(pending, serviceFee=4),
         mocks=POST_STAMP),
    case('post: default reward P5 accepted', ALLOW, 'create',
         'errands/e1', 'req', new=upd(pending, serviceFee=5),
         mocks=POST_STAMP),
    case('post: reward above P500 rejected', DENY, 'create',
         'errands/e1', 'req', new=upd(pending, serviceFee=501),
         mocks=POST_STAMP),
    case('post: reward must be whole pesos', DENY, 'create',
         'errands/e1', 'req', new=upd(pending, serviceFee=5.5),
         mocks=POST_STAMP),

    # --- who can see an errand
    case('see: runner cannot read a pending errand', DENY, 'get',
         'errands/e1', 'run', resource=pending),
    case('see: runner feed query excludes pending', DENY, 'list',
         'errands/e1', 'run', resource=pending),
    case('see: runner cannot read a declined errand', DENY, 'get',
         'errands/e1', 'run', resource=declined),
    case('see: requester reads own pending errand', ALLOW, 'get',
         'errands/e1', 'req', resource=pending),
    case('see: admin reads pending errand', ALLOW, 'get', 'errands/e1',
         'admin1', resource=pending),
    case('see: runner reads approved errand', ALLOW, 'get', 'errands/e1',
         'run', resource=posted),
    case('see: runner feed query lists approved errands', ALLOW, 'list',
         'errands/e1', 'run', resource=posted),
    case('see: assigned runner still sees a removed errand', ALLOW, 'get',
         'errands/e1', 'run', resource=removed),
    case('see: other students cannot read a removed errand', DENY, 'get',
         'errands/e1', 'new', resource=removed),

    # --- admin approval
    case('approve: admin with audit entry', ALLOW, 'update', 'errands/e1',
         'admin1', resource=pending, new=approve(pending),
         mocks=[log_after('approve_errand')]),
    case('approve: without an audit entry', DENY, 'update', 'errands/e1',
         'admin1', resource=pending, new=approve(pending),
         mocks=[m_get_after('adminLogs/L1', {})]),
    case('approve: audit entry for another errand', DENY, 'update',
         'errands/e1', 'admin1', resource=pending, new=approve(pending),
         mocks=[log_after('approve_errand', target='e2')]),
    case('approve: audit entry for a different action', DENY, 'update',
         'errands/e1', 'admin1', resource=pending, new=approve(pending),
         mocks=[log_after('decline_errand')]),
    case('approve: recorded under another admin', DENY, 'update',
         'errands/e1', 'admin1', resource=pending,
         new=approve(pending, by='admin2'),
         mocks=[log_after('approve_errand')]),
    case('approve: student cannot approve', DENY, 'update', 'errands/e1',
         'run', resource=pending, new=approve(pending, by='run'),
         mocks=[log_after('approve_errand', admin='run')]),
    case('approve: requester cannot approve own', DENY, 'update',
         'errands/e1', 'req', resource=pending, new=approve(pending, by='req'),
         mocks=[log_after('approve_errand', admin='req')]),
    case('approve: admin cannot approve own request', DENY, 'update',
         'errands/e1', 'admin1', resource=upd(pending, requesterId='admin1'),
         new=approve(upd(pending, requesterId='admin1')),
         mocks=[log_after('approve_errand')]),
    case('approve: cannot change the errand while approving', DENY, 'update',
         'errands/e1', 'admin1', resource=pending,
         new=upd(approve(pending), serviceFee=400),
         mocks=[log_after('approve_errand')]),
    case('approve: legacy edit cannot open a pending errand', DENY,
         'update', 'errands/e1', 'admin1', resource=pending,
         new=upd(pending, status='posted')),
    case('accept: pending errand cannot be accepted', DENY, 'update',
         'errands/e1', 'run', resource=pending,
         new=upd(pending, status='accepted', runnerId='run',
                 acceptedAt=NOW_MS)),

    # --- admin rejection / removal
    case('decline: admin with reason and audit entry', ALLOW, 'update',
         'errands/e1', 'admin1', resource=pending,
         new=review(pending, 'declined', 'Off-campus pick-up'),
         mocks=[log_after('decline_errand')]),
    case('decline: reason required', DENY, 'update', 'errands/e1', 'admin1',
         resource=pending, new=review(pending, 'declined', ''),
         mocks=[log_after('decline_errand')]),
    case('decline: student cannot decline', DENY, 'update', 'errands/e1',
         'run', resource=pending, new=review(pending, 'declined', 'x', 'run'),
         mocks=[log_after('decline_errand', admin='run')]),
    case('decline: cannot reopen a declined errand', DENY, 'update',
         'errands/e1', 'admin1', resource=declined,
         new=upd(declined, status='posted')),
    case('remove: admin removes an approved errand', ALLOW, 'update',
         'errands/e1', 'admin1', resource=posted,
         new=review(posted, 'removed', 'Confirmed scam'),
         mocks=[log_after('remove_errand')]),
    case('remove: needs an audit entry', DENY, 'update', 'errands/e1',
         'admin1', resource=posted,
         new=review(posted, 'removed', 'Confirmed scam'),
         mocks=[m_get_after('adminLogs/L1', {})]),
    case('remove: student cannot remove', DENY, 'update', 'errands/e1',
         'run', resource=posted,
         new=review(posted, 'removed', 'x', 'run'),
         mocks=[log_after('remove_errand', admin='run')]),
    case('archive: admin archives a declined errand', ALLOW, 'update',
         'errands/e1', 'admin1', resource=declined,
         new=archive(declined)),
    case('archive: settled errand', ALLOW, 'update', 'errands/e1', 'admin1',
         resource=errand('fulfilled', runner='run'),
         new=archive(errand('fulfilled', runner='run'))),
    case('archive: running errand is refused', DENY, 'update', 'errands/e1',
         'admin1', resource=errand('in_progress', runner='run'),
         new=archive(errand('in_progress', runner='run'))),
    case('archive: open errand is refused', DENY, 'update', 'errands/e1',
         'admin1', resource=posted, new=archive(posted)),
    case('archive: student cannot archive', DENY, 'update', 'errands/e1',
         'req', resource=declined, new=archive(declined, by='req')),
    # Points & hours: a runner still reads errands it ran after archiving
    # (the runner field is cleared), so its hours stay listed.
    case('archived: former runner reads approved errand', ALLOW, 'get',
         'errands/e1', 'run',
         resource=archive(errand('approved', runner='run'))),
    case('archived: former runner reads rejected errand', ALLOW, 'get',
         'errands/e1', 'run',
         resource=archive(errand('rejected', runner='run'))),
    case('archive: must name the archiving admin', DENY, 'update',
         'errands/e1', 'admin1', resource=declined,
         new=archive(declined, by='admin2')),
    case('archive: cannot be backdated', DENY, 'update', 'errands/e1',
         'admin1', resource=declined,
         new=archive(declined, at=NOW_MS - 86400000)),
    case('archive: personal details must be cleared', DENY, 'update',
         'errands/e1', 'admin1', resource=declined,
         new=upd(archive(declined), requesterId='req')),
    case('archive: cannot change the status while archiving', DENY,
         'update', 'errands/e1', 'admin1', resource=declined,
         new=upd(archive(declined), status='posted')),
    case('archive: cannot archive twice', DENY, 'update', 'errands/e1',
         'admin1', resource=archive(declined),
         new=upd(archive(declined), archivedAt=NOW_MS + 1)),
    case('archive: archived record cannot be unarchived', DENY, 'update',
         'errands/e1', 'admin1', resource=archive(declined),
         new=upd(archive(declined), archived=False)),
    case('archive: archived record cannot be edited', DENY, 'update',
         'errands/e1', 'admin1',
         resource=archive(errand('fulfilled', runner='run')),
         new=upd(archive(errand('fulfilled', runner='run')),
                 status='approved')),
    case('archive: admin can still delete an archived record', ALLOW,
         'delete', 'errands/e1', 'admin1', resource=archive(declined)),
    case('post: create private PIN', ALLOW, 'create',
         'errands/e1/private/pin', 'req',
         new={'pin': '123456', 'expiresAt': NOW},
         mocks=[m_get_after('errands/e1', posted)]),

    # --- expiry and recovery (renew / repost / cancel)
    case('expiry: runner cannot accept after the deadline', DENY, 'update',
         'errands/e1', 'run', resource=late,
         new=upd(late, status='accepted', runnerId='run', acceptedAt=NOW_MS)),
    case('expiry: runner cannot accept an expired errand', DENY, 'update',
         'errands/e1', 'run', resource=expired,
         new=upd(expired, status='accepted', runnerId='run',
                 acceptedAt=NOW_MS)),
    case('expiry: runner cannot accept a cancelled errand', DENY, 'update',
         'errands/e1', 'run', resource=errand('cancelled'),
         new=upd(errand('cancelled'), status='accepted', runnerId='run')),
    case('expiry: requester marks a late errand expired', ALLOW, 'update',
         'errands/e1', 'req', resource=late,
         new=upd(late, status='expired', expiredAt=NOW_MS)),
    case('expiry: cannot expire before the deadline', DENY, 'update',
         'errands/e1', 'req', resource=posted,
         new=upd(posted, status='expired', expiredAt=NOW_MS)),
    case('expiry: an accepted errand never expires', DENY, 'update',
         'errands/e1', 'req',
         resource=upd(late, status='accepted', runnerId='run'),
         new=upd(late, status='expired', runnerId='run', expiredAt=NOW_MS)),
    case('expiry: others cannot mark it expired', DENY, 'update',
         'errands/e1', 'run', resource=late,
         new=upd(late, status='expired', expiredAt=NOW_MS)),
    case('renew: requester renews an expired errand', ALLOW, 'update',
         'errands/e1', 'req', resource=expired, new=renew(expired)),
    case('renew: also straight from a late, unmarked errand', ALLOW,
         'update', 'errands/e1', 'req', resource=late, new=renew(late)),
    case('renew: someone else cannot renew it', DENY, 'update',
         'errands/e1', 'run', resource=expired, new=renew(expired)),
    case('renew: unverified requester cannot reopen it', DENY, 'update',
         'errands/e1', 'new', resource=upd(expired, requesterId='new'),
         new=renew(upd(expired, requesterId='new'))),
    case('renew: open errand cannot be renewed', DENY, 'update',
         'errands/e1', 'req', resource=posted, new=renew(posted)),
    case('renew: completed errand cannot be renewed', DENY, 'update',
         'errands/e1', 'req', resource=errand('fulfilled', runner='run'),
         new=renew(errand('fulfilled', runner='run'))),
    case('renew: declined errand cannot be renewed', DENY, 'update',
         'errands/e1', 'req', resource=declined, new=renew(declined)),
    case('renew: only offered time limits', DENY, 'update', 'errands/e1',
         'req', resource=expired, new=renew(expired, minutes=999)),
    case('renew: deadline must match the time limit', DENY, 'update',
         'errands/e1', 'req', resource=expired,
         new=upd(renew(expired), deadlineAt=NOW_MS + 86400000)),
    case('renew: count must go up by one (no replay)', DENY, 'update',
         'errands/e1', 'req', resource=expired,
         new=upd(renew(expired), renewCount=0)),
    case('renew: at most 3 times', DENY, 'update', 'errands/e1', 'req',
         resource=upd(expired, renewCount=3),
         new=renew(upd(expired, renewCount=3))),
    case('renew: cannot change the errand details', DENY, 'update',
         'errands/e1', 'req', resource=expired,
         new=upd(renew(expired), serviceFee=500)),
    case('renew: not after it was reposted', DENY, 'update', 'errands/e1',
         'req', resource=upd(expired, repostedAs='e2'),
         new=renew(upd(expired, repostedAs='e2'))),
    # --- requester edits their own errand before a runner takes it
    case('edit: requester edits a pending errand', ALLOW, 'update',
         'errands/e1', 'req', resource=pending, new=edit(pending)),
    case('edit: requester edits an approved, untaken errand (back to review)',
         ALLOW, 'update', 'errands/e1', 'req', resource=posted,
         new=edit(posted)),
    case('edit: cannot keep it live (must go back to review)', DENY,
         'update', 'errands/e1', 'req', resource=posted,
         new=edit(posted, status='posted')),
    case('edit: someone else cannot edit it', DENY, 'update', 'errands/e1',
         'run', resource=pending, new=edit(pending)),
    case('edit: suspended requester cannot edit', DENY, 'update',
         'errands/e1', 'sus', resource=upd(pending, requesterId='sus'),
         new=edit(upd(pending, requesterId='sus'))),
    case('edit: not after a runner accepted it', DENY, 'update',
         'errands/e1', 'req', resource=accepted, new=edit(accepted)),
    case('edit: not after the deadline passed', DENY, 'update',
         'errands/e1', 'req', resource=late, new=edit(late)),
    case('edit: not a declined errand', DENY, 'update', 'errands/e1', 'req',
         resource=declined, new=edit(declined)),
    case('edit: not an expired errand', DENY, 'update', 'errands/e1', 'req',
         resource=expired, new=edit(expired)),
    case('edit: category cannot change', DENY, 'update', 'errands/e1',
         'req', resource=pending,
         new=edit(pending, category='Printing / Photocopy')),
    case('edit: cannot assign a runner', DENY, 'update', 'errands/e1', 'req',
         resource=pending, new=edit(pending, runnerId='run')),
    case('edit: reward below the minimum refused', DENY, 'update',
         'errands/e1', 'req', resource=pending,
         new=edit(pending, serviceFee=4)),
    case('edit: spending limit below the item cost refused', DENY, 'update',
         'errands/e1', 'req', resource=pending,
         new=edit(pending, itemCost=200, spendLimit=100)),
    case('edit: oversized title refused', DENY, 'update', 'errands/e1',
         'req', resource=pending, new=edit(pending, title='x' * 121)),
    case('edit: deadline must be ahead', DENY, 'update', 'errands/e1', 'req',
         resource=pending, new=edit(pending, deadlineAt=NOW_MS - 1000)),
    case('edit: deadline at most a day ahead', DENY, 'update', 'errands/e1',
         'req', resource=pending,
         new=edit(pending, deadlineAt=NOW_MS + 2 * 86400000)),
    case('edit: back-dated edit time refused', DENY, 'update', 'errands/e1',
         'req', resource=pending,
         new=edit(pending, editedAt=NOW_MS - 86400000)),
    case('edit: count must go up by one', DENY, 'update', 'errands/e1',
         'req', resource=pending, new=edit(pending, editCount=0)),
    case('edit: at most 5 times', DENY, 'update', 'errands/e1', 'req',
         resource=upd(pending, editCount=5),
         new=edit(upd(pending, editCount=5))),
    case('edit: cannot forge review fields', DENY, 'update', 'errands/e1',
         'req', resource=pending, new=edit(pending, reviewedBy='admin1')),
    case('edit: not an archived errand', DENY, 'update', 'errands/e1', 'req',
         resource=upd(pending, archived=True),
         new=edit(upd(pending, archived=True))),
    case('repost: requester links the new errand', ALLOW, 'update',
         'errands/e1', 'req', resource=expired,
         new=upd(expired, repostedAs='e2')),
    case('repost: only once', DENY, 'update', 'errands/e1', 'req',
         resource=upd(expired, repostedAs='e2'),
         new=upd(expired, repostedAs='e3')),
    case('repost: not by someone else', DENY, 'update', 'errands/e1', 'run',
         resource=expired, new=upd(expired, repostedAs='e2')),
    case('cancel: requester cancels an expired errand', ALLOW, 'update',
         'errands/e1', 'req', resource=expired,
         new=upd(expired, status='cancelled', cancelReason='')),
    case('cancel: someone else cannot cancel it', DENY, 'update',
         'errands/e1', 'run', resource=expired,
         new=upd(expired, status='cancelled', cancelReason='')),

    # --- accepting
    case('accept: verified runner (lock written with it)', ALLOW, 'update',
         'errands/e1', 'run', resource=posted,
         new=upd(posted, status='accepted', runnerId='run', acceptedAt=NOW_MS),
         mocks=[lock_after('e1')]),
    case('accept: not without the one-errand lock', DENY, 'update',
         'errands/e1', 'run', resource=posted,
         new=upd(posted, status='accepted', runnerId='run', acceptedAt=NOW_MS)),
    case('accept: lock pointing at another errand', DENY, 'update',
         'errands/e1', 'run', resource=posted,
         new=upd(posted, status='accepted', runnerId='run', acceptedAt=NOW_MS),
         mocks=[lock_after('e9')]),

    # --- one errand at a time (runnerActive lock)
    case('lock: first accept creates it', ALLOW, 'create', 'runnerActive/run',
         'run', new=LOCK, mocks=[accepted_after('e1')]),
    case('lock: replaced when the old errand was cancelled', ALLOW, 'update',
         'runnerActive/run', 'run', resource=upd(LOCK, errandId='old'),
         new=LOCK, mocks=[accepted_after('e1'), *old_errand('cancelled')]),
    case('lock: replaced when the old errand was completed', ALLOW, 'update',
         'runnerActive/run', 'run', resource=upd(LOCK, errandId='old'),
         new=LOCK, mocks=[accepted_after('e1'), *old_errand('handed_off')]),
    case('lock: replaced when the old errand was deleted', ALLOW, 'update',
         'runnerActive/run', 'run', resource=upd(LOCK, errandId='old'),
         new=LOCK, mocks=[accepted_after('e1'), m_exists('errands/old', False)]),
    case('lock: refused while another errand is still running', DENY,
         'update', 'runnerActive/run', 'run', resource=upd(LOCK, errandId='old'),
         new=LOCK, mocks=[accepted_after('e1'), *old_errand('awaiting_delivery')]),
    case('lock: refused while one waits for USG/OSA (still running)', DENY,
         'update', 'runnerActive/run', 'run', resource=upd(LOCK, errandId='old'),
         new=LOCK, mocks=[accepted_after('e1'), *old_errand('in_progress')]),
    case('lock: only for an errand this runner just accepted', DENY, 'create',
         'runnerActive/run', 'run', new=LOCK,
         mocks=[m_get_after('errands/e1', upd(posted, status='accepted', runnerId='sus'))]),
    case('lock: nobody writes someone else\'s lock', DENY, 'create',
         'runnerActive/run', 'sus', new=LOCK, mocks=[accepted_after('e1')]),
    case('lock: runner cannot delete it to dodge the check', DENY, 'delete',
         'runnerActive/run', 'run', resource=LOCK),
    case('lock: other students cannot read it', DENY, 'get',
         'runnerActive/run', 'sus', resource=LOCK),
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
    # --- document attachments (records written only by the backend)
    case('attachment: requester reads the file details', ALLOW, 'get',
         'errands/e1/attachments/a1', 'req', mocks=[errand_mock(inprog)]),
    case('attachment: assigned runner reads the file details', ALLOW, 'get',
         'errands/e1/attachments/a1', 'run', mocks=[errand_mock(inprog)]),
    case('attachment: admin reads the file details', ALLOW, 'get',
         'errands/e1/attachments/a1', 'admin1', mocks=[errand_mock(inprog)]),
    case('attachment: other student cannot see it', DENY, 'get',
         'errands/e1/attachments/a1', 'new', mocks=[errand_mock(inprog)]),
    case('attachment: runner not on the errand cannot see it', DENY, 'list',
         'errands/e1/attachments/a1', 'run', mocks=[errand_mock(posted)]),
    case('attachment: signed out cannot see it', DENY, 'get',
         'errands/e1/attachments/a1', None, mocks=[errand_mock(inprog)]),
    case('attachment: requester cannot fake a record', DENY, 'create',
         'errands/e1/attachments/a1', 'req',
         new={'name': 'x.docx', 'status': 'ready', 'size': 1},
         mocks=[errand_mock(posted)]),
    case('attachment: admin cannot write records either', DENY, 'update',
         'errands/e1/attachments/a1', 'admin1',
         resource={'name': 'x.docx'}, new={'name': 'y.docx'},
         mocks=[errand_mock(posted)]),
    case('attachment: nobody deletes records directly', DENY, 'delete',
         'errands/e1/attachments/a1', 'req', mocks=[errand_mock(posted)]),
    case('upload records are backend-only', DENY, 'get',
         'attachmentUploads/a1', 'req'),
    case('upload records cannot be created by clients', DENY, 'create',
         'attachmentUploads/a1', 'req', new={'errandId': 'e1'}),
    case('requester cannot set the attachment count', DENY, 'update',
         'errands/e1', 'req', resource=posted,
         new=upd(posted, attachmentCount=3)),
    case('runner cannot set the attachment count', DENY, 'update',
         'errands/e1', 'run', resource=inprog,
         new=upd(inprog, attachmentCount=0)),
    case('post: cannot create an errand with an attachment count', DENY,
         'create', 'errands/e1', 'req',
         new=upd(pending, attachmentCount=2), mocks=POST_STAMP),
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

    # --- leaving an accepted / overdue errand
    case('release: runner drops an errand before buying', ALLOW, 'update',
         'errands/e1', 'run', resource=running,
         new=cancelled(running, 'run', 'Runner released the errand: sick')),
    case('release: runner drops an in-progress errand', ALLOW, 'update',
         'errands/e1', 'run', resource=upd(running, status='in_progress'),
         new=cancelled(upd(running, status='in_progress'), 'run', 'x: y')),
    case('release: not after a receipt was uploaded', DENY, 'update',
         'errands/e1', 'run', resource=upd(running, hasReceipt=True),
         new=cancelled(upd(running, hasReceipt=True), 'run', 'x')),
    case('release: not after the cost was recorded', DENY, 'update',
         'errands/e1', 'run', resource=upd(running, status='awaiting_delivery', actualCost=100),
         new=cancelled(upd(running, status='awaiting_delivery', actualCost=100), 'run', 'x')),
    case('release: another student cannot release it', DENY, 'update',
         'errands/e1', 'sus', resource=running,
         new=cancelled(running, 'sus', 'x')),
    case('release: cannot record someone else as canceller', DENY, 'update',
         'errands/e1', 'run', resource=running,
         new=cancelled(running, 'req', 'x')),
    case('release: cannot also change the runner or fee', DENY, 'update',
         'errands/e1', 'run', resource=running,
         new=upd(cancelled(running, 'run', 'x'), serviceFee=500)),
    case('release: reason is required', DENY, 'update',
         'errands/e1', 'run', resource=running,
         new=cancelled(running, 'run', '')),
    case('release: a completed errand cannot be cancelled', DENY, 'update',
         'errands/e1', 'run', resource=upd(running, status='handed_off'),
         new=cancelled(upd(running, status='handed_off'), 'run', 'x')),

    case('overdue: requester cancels 15+ min past deadline', ALLOW, 'update',
         'errands/e1', 'req', resource=overdue,
         new=cancelled(overdue, 'req', 'Cancelled by requester (overdue): x')),
    case('overdue: not before the 15-minute grace', DENY, 'update',
         'errands/e1', 'req', resource=upd(running, deadlineAt=NOW_MS - 60000),
         new=cancelled(upd(running, deadlineAt=NOW_MS - 60000), 'req', 'x')),
    case('overdue: not on time', DENY, 'update',
         'errands/e1', 'req', resource=running,
         new=cancelled(running, 'req', 'x')),
    case('overdue: not after the runner bought items', DENY, 'update',
         'errands/e1', 'req', resource=upd(overdue, hasReceipt=True),
         new=cancelled(upd(overdue, hasReceipt=True), 'req', 'x')),
    case('overdue: another student cannot cancel it', DENY, 'update',
         'errands/e1', 'sus', resource=overdue,
         new=cancelled(overdue, 'sus', 'x')),

    case('cancel request: runner asks', ALLOW, 'update', 'errands/e1',
         'run', resource=bought, new=cancel_request(bought, 'run')),
    case('cancel request: requester asks', ALLOW, 'update', 'errands/e1',
         'req', resource=bought, new=cancel_request(bought, 'req')),
    case('cancel request: outsider cannot ask', DENY, 'update', 'errands/e1',
         'sus', resource=bought, new=cancel_request(bought, 'sus')),
    case('cancel request: cannot ask in the other\'s name', DENY, 'update',
         'errands/e1', 'run', resource=bought, new=cancel_request(bought, 'req')),
    case('cancel request: no duplicate request', DENY, 'update', 'errands/e1',
         'req', resource=asked, new=cancel_request(asked, 'req')),
    case('cancel request: not on an open errand', DENY, 'update', 'errands/e1',
         'req', resource=posted, new=cancel_request(posted, 'req')),
    case('cancel request: back-dated request time is refused', DENY,
         'update', 'errands/e1', 'run', resource=bought,
         new=upd(cancel_request(bought, 'run'), cancelRequestedAt=NOW_MS - 20 * 60000)),
    case('cancel request: other party approves (nothing bought)', ALLOW,
         'update', 'errands/e1', 'req', resource=asked_clean,
         new=cancelled(asked_clean, 'req', 'Cancelled by agreement: Shop closed')),
    case('cancel request: approving cannot cancel after a purchase', DENY,
         'update', 'errands/e1', 'req', resource=asked,
         new=cancelled(asked, 'req', 'Cancelled by agreement: Shop closed')),
    case('agreed after purchase: delivery cancelled now, expense pending',
         ALLOW, 'update', 'errands/e1', 'req', resource=asked,
         new=agreed(asked, 'req')),
    case('agreed after purchase: the asker cannot agree alone', DENY,
         'update', 'errands/e1', 'run', resource=asked, new=agreed(asked, 'run')),
    case('agreed after purchase: settlement must be marked pending', DENY,
         'update', 'errands/e1', 'req', resource=asked,
         new=cancelled(asked, 'req', 'Cancelled by agreement: Shop closed')),
    case('agreed after purchase: cannot wipe the cost or receipt', DENY,
         'update', 'errands/e1', 'req', resource=asked,
         new=upd(agreed(asked, 'req'), actualCost=None, hasReceipt=False)),
    case('agreed after purchase: cannot mark the expense settled', DENY,
         'update', 'errands/e1', 'req', resource=asked,
         new=upd(agreed(asked, 'req'), settlementStatus='settled')),
    case('agreed after purchase: outsider cannot', DENY, 'update',
         'errands/e1', 'sus', resource=asked, new=agreed(asked, 'sus')),
    case('older agreed case: the runner finishes the cancellation', ALLOW,
         'update', 'errands/e1', 'run', resource=agreed_old,
         new=agreed(agreed_old, 'run')),
    case('older agreed case: the requester can too', ALLOW, 'update',
         'errands/e1', 'req', resource=agreed_old, new=agreed(agreed_old, 'req')),
    case('no-answer case is NOT cancelled by one side alone', DENY, 'update',
         'errands/e1', 'run', resource=escalated, new=agreed(escalated, 'run')),

    # --- expense settlement (separate from the delivery)
    case('settle: admin records the settlement with log', ALLOW, 'update',
         'errands/e1', 'admin1', resource=pending_settle,
         new=settle(pending_settle), mocks=[settle_log()]),
    case('settle: not without the audit entry', DENY, 'update', 'errands/e1',
         'admin1', resource=pending_settle, new=settle(pending_settle)),
    case('settle: note is required', DENY, 'update', 'errands/e1', 'admin1',
         resource=pending_settle, new=settle(pending_settle, note=''),
         mocks=[settle_log()]),
    case('settle: only once', DENY, 'update', 'errands/e1', 'admin1',
         resource=settle(pending_settle), new=settle(settle(pending_settle), note='again'),
         mocks=[settle_log()]),
    case('settle: cannot reopen the delivery', DENY, 'update', 'errands/e1',
         'admin1', resource=pending_settle,
         new=upd(settle(pending_settle), status='awaiting_delivery'),
         mocks=[settle_log()]),
    case('settle: students cannot', DENY, 'update', 'errands/e1', 'req',
         resource=pending_settle, new=settle(pending_settle, by='req'),
         mocks=[settle_log(admin='req')]),
    case('settle: admin catch-all cannot touch settlement fields', DENY,
         'update', 'errands/e1', 'admin1', resource=pending_settle,
         new=upd(pending_settle, settlementStatus='settled')),
    case('settle: cancelled errand can still be reposted', ALLOW, 'update',
         'errands/e1', 'req', resource=pending_settle,
         new=upd(pending_settle, repostedAs='e2')),
    case('cancel request: asker cannot approve their own', DENY, 'update',
         'errands/e1', 'req', resource=cancel_request(running, 'req'),
         new=cancelled(cancel_request(running, 'req'), 'req',
                       'Cancelled by agreement: Shop closed')),
    case('cancel request: approval must keep the given reason', DENY,
         'update', 'errands/e1', 'req', resource=asked_clean,
         new=cancelled(asked_clean, 'req', 'Cancelled by agreement: other')),
    case('cancel request: other party declines', ALLOW, 'update', 'errands/e1',
         'req', resource=asked, new=upd(asked, cancelRequestedBy=None,
                                         cancelRequestReason='', cancelRequestedAt=None)),
    case('cancel request: asker withdraws', ALLOW, 'update', 'errands/e1',
         'run', resource=asked, new=upd(asked, cancelRequestedBy=None,
                                         cancelRequestReason='', cancelRequestedAt=None)),
    case('cancel request: outsider cannot decline', DENY, 'update',
         'errands/e1', 'sus', resource=asked,
         new=upd(asked, cancelRequestedBy=None, cancelRequestReason='',
                 cancelRequestedAt=None)),
    case('cancel request: approving cannot skip to completed', DENY,
         'update', 'errands/e1', 'req', resource=asked_clean,
         new=upd(cancelled(asked_clean, 'req', 'Cancelled by agreement: Shop closed'),
                 status='handed_off')),

    # --- no reply within 30 minutes: USG/OSA review
    case('timeout: runner sends an unanswered request to USG/OSA', ALLOW,
         'update', 'errands/e1', 'run', resource=asked_old,
         new=escalate(asked_old, 'run')),
    case('timeout: requester can send it too', ALLOW, 'update', 'errands/e1',
         'req', resource=asked_old, new=escalate(asked_old, 'req')),
    case('timeout: not before 30 minutes', DENY, 'update', 'errands/e1',
         'run', resource=upd(asked, cancelRequestedAt=NOW_MS - 29 * 60000),
         new=escalate(upd(asked, cancelRequestedAt=NOW_MS - 29 * 60000), 'run')),
    case('timeout: outsider cannot escalate', DENY, 'update', 'errands/e1',
         'sus', resource=asked_old, new=escalate(asked_old, 'sus')),
    case('timeout: cannot escalate in someone else\'s name', DENY, 'update',
         'errands/e1', 'run', resource=asked_old,
         new=escalate(asked_old, 'system')),
    case('timeout: back-dated escalation time is refused', DENY, 'update',
         'errands/e1', 'run', resource=asked_old,
         new=upd(escalate(asked_old, 'run'), cancelEscalatedAt=NOW_MS - 3600000)),
    case('timeout: escalation cannot also cancel the errand', DENY, 'update',
         'errands/e1', 'run', resource=asked_old,
         new=upd(escalate(asked_old, 'run'), status='cancelled')),
    case('timeout: only once', DENY, 'update', 'errands/e1', 'req',
         resource=escalated, new=escalate(escalated, 'req')),
    case('timeout: no request, nothing to escalate', DENY, 'update',
         'errands/e1', 'run', resource=bought, new=escalate(bought, 'run')),
    case('escalated: the silent side can no longer just decline', DENY,
         'update', 'errands/e1', 'req', resource=escalated, new=withdraw(escalated)),
    case('escalated: the asker can still withdraw', ALLOW, 'update',
         'errands/e1', 'run', resource=escalated, new=withdraw(escalated)),
    case('escalated: withdrawing must clear the escalation', DENY, 'update',
         'errands/e1', 'run', resource=escalated,
         new=upd(escalated, cancelRequestedBy=None, cancelRequestReason='',
                 cancelRequestedAt=None)),
    case('escalated: hand-off still works', ALLOW, 'update', 'errands/e1',
         'run', resource=upd(escalated, actualCost=100),
         new=confirm(upd(escalated, actualCost=100), '123456'),
         mocks=[pin_ok, attempt(1, '123456')]),
    case('escalated: the runner cannot release it alone', DENY, 'update',
         'errands/e1', 'run', resource=escalated,
         new=cancelled(escalated, 'run', 'Runner released the errand: x')),

    # --- USG/OSA settles the case
    case('admin: cancels an escalated errand (with log)', ALLOW, 'update',
         'errands/e1', 'admin1', resource=escalated,
         new=resolve(escalated, 'cancelled'), mocks=[resolve_log()]),
    case('admin: lets it continue (request cleared)', ALLOW, 'update',
         'errands/e1', 'admin1', resource=escalated,
         new=resolve(escalated, 'continue'), mocks=[resolve_log()]),
    case('admin: marks it completed (requester then pays)', ALLOW, 'update',
         'errands/e1', 'admin1', resource=escalated,
         new=resolve(escalated, 'completed'), mocks=[resolve_log()]),
    case('admin: not without the audit entry', DENY, 'update', 'errands/e1',
         'admin1', resource=escalated, new=resolve(escalated, 'cancelled'),
         mocks=[resolve_log(action='approve_errand')]),
    case('admin: audit entry must name this admin', DENY, 'update',
         'errands/e1', 'admin1', resource=escalated,
         new=resolve(escalated, 'cancelled'), mocks=[resolve_log(admin='x')]),
    case('admin: note is required', DENY, 'update', 'errands/e1', 'admin1',
         resource=escalated, new=resolve(escalated, 'cancelled', note=''),
         mocks=[resolve_log()]),
    case('admin: only escalated cases', DENY, 'update', 'errands/e1',
         'admin1', resource=asked, new=resolve(asked, 'cancelled'),
         mocks=[resolve_log()]),
    case('admin: cannot forge escalation fields directly', DENY, 'update',
         'errands/e1', 'admin1', resource=asked,
         new=escalate(asked, 'system')),
    case('admin: cannot write a resolution without the checks', DENY,
         'update', 'errands/e1', 'admin1', resource=escalated,
         new=upd(escalated, cancelResolution='cancelled', status='cancelled')),
    case('student: cannot settle an escalated case', DENY, 'update',
         'errands/e1', 'req', resource=escalated,
         new=resolve(escalated, 'cancelled', by='req'),
         mocks=[resolve_log(admin='req')]),
    case('student: cannot fake escalation fields', DENY, 'update',
         'errands/e1', 'req', resource=bought,
         new=upd(bought, cancelEscalatedAt=NOW_MS)),

    case('hide: requester removes a cancelled errand from their list', ALLOW,
         'update', 'errands/e1', 'req', resource=gone,
         new=upd(gone, hiddenBy=['req'])),
    case('hide: runner removes it too', ALLOW, 'update', 'errands/e1', 'run',
         resource=upd(gone, hiddenBy=['req']),
         new=upd(gone, hiddenBy=['req', 'run'])),
    case('hide: restore it', ALLOW, 'update', 'errands/e1', 'req',
         resource=upd(gone, hiddenBy=['req', 'run']),
         new=upd(gone, hiddenBy=['run'])),
    case('hide: cannot remove someone else\'s entry', DENY, 'update',
         'errands/e1', 'req', resource=upd(gone, hiddenBy=['run']),
         new=upd(gone, hiddenBy=[])),
    case('hide: cannot hide it for someone else', DENY, 'update',
         'errands/e1', 'req', resource=gone,
         new=upd(gone, hiddenBy=['req', 'run'])),
    case('hide: outsider cannot hide it', DENY, 'update', 'errands/e1',
         'sus', resource=gone, new=upd(gone, hiddenBy=['sus'])),
    case('hide: not while the errand is running', DENY, 'update',
         'errands/e1', 'req', resource=running,
         new=upd(running, hiddenBy=['req'])),
    case('hide: expired errand can be hidden', ALLOW, 'update', 'errands/e1',
         'req', resource=expired, new=upd(expired, hiddenBy=['req'])),
    case('hide: nobody can delete an errand except admins', DENY, 'delete',
         'errands/e1', 'req', resource=gone),
    case('repost: a cancelled errand can be linked once', ALLOW, 'update',
         'errands/e1', 'req', resource=gone, new=upd(gone, repostedAs='e2')),
    case('cancelled: cannot be accepted', DENY, 'update', 'errands/e1',
         'sus', resource=upd(errand('cancelled'), runnerId=None),
         new=upd(errand('cancelled'), status='accepted', runnerId='sus')),

    # --- community service hours: submission and USG/OSA decision
    case('hours: runner submits with a submission id', ALLOW, 'update',
         'errands/e1', 'run', resource=errand('paid', runner='run'),
         new=upd(errand('paid', runner='run'), status='hours_pending',
                 hoursSubmissionId='S1', hoursSubmittedAt=NOW_MS)),
    case('hours: old app submits the status alone', ALLOW, 'update',
         'errands/e1', 'run', resource=errand('paid', runner='run'),
         new=upd(errand('paid', runner='run'), status='hours_pending')),
    case('hours: submission time must be now', DENY, 'update', 'errands/e1',
         'run', resource=errand('paid', runner='run'),
         new=upd(errand('paid', runner='run'), status='hours_pending',
                 hoursSubmissionId='S1', hoursSubmittedAt=NOW_MS - 86400000)),
    case('hours: cannot submit twice', DENY, 'update', 'errands/e1', 'run',
         resource=hours_pending(hoursSubmissionId='S1'),
         new=hours_pending(hoursSubmissionId='S2', hoursSubmittedAt=NOW_MS)),
    case('hours: runner cannot approve own hours', DENY, 'update',
         'errands/e1', 'run', resource=hours_pending(),
         new=decided('approved'),
         mocks=[hours_tx(), log_after('approve_hours', admin='run'),
                runner_after(0.6)]),
    case('hours: runner cannot fake a review while submitting', DENY,
         'update', 'errands/e1', 'run', resource=errand('paid', runner='run'),
         new=upd(errand('paid', runner='run'), status='hours_pending',
                 hoursReviewedBy='run')),
    case('hours: admin approves, exact hours added, logged', ALLOW,
         'update', 'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('approved'),
         mocks=[hours_tx(), log_after('approve_hours'), runner_after(0.6)]),
    case('hours: approve must add exactly the earned hours', DENY,
         'update', 'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('approved'),
         mocks=[hours_tx(), log_after('approve_hours'), runner_after(1.2)]),
    case('hours: approve needs its audit entry', DENY, 'update',
         'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('approved'), mocks=[hours_tx(), runner_after(0.6)]),
    case('hours: approve with a reject log entry is refused', DENY,
         'update', 'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('approved'),
         mocks=[hours_tx(), log_after('reject_hours'), runner_after(0.6)]),
    case('hours: cannot be decided twice', DENY, 'update', 'errands/e1',
         'admin1', resource=decided('approved'),
         new=decided('rejected', 'Not eligible'),
         mocks=[hours_tx(), log_after('reject_hours'),
                requester_after(620)]),
    case('hours: admin rejects with a reason, points refunded', ALLOW,
         'update', 'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('rejected', 'Errand was not community service'),
         mocks=[hours_tx(), log_after('reject_hours'),
                requester_after(620)]),
    case('hours: reject needs a reason', DENY, 'update', 'errands/e1',
         'admin1', resource=hours_pending(), new=decided('rejected', ''),
         mocks=[hours_tx(), log_after('reject_hours'),
                requester_after(620)]),
    case('hours: reject must refund exactly the points paid', DENY,
         'update', 'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('rejected', 'Not eligible'),
         mocks=[hours_tx(), log_after('reject_hours'),
                requester_after(500)]),
    case('hours: decision must name the deciding admin', DENY, 'update',
         'errands/e1', 'admin1', resource=hours_pending(),
         new=decided('approved', by='admin2'),
         mocks=[hours_tx(), log_after('approve_hours'), runner_after(0.6)]),
    case('hours: review fields cannot be edited afterwards', DENY,
         'update', 'errands/e1', 'admin1',
         resource=decided('approved'),
         new=upd(decided('approved'), hoursRemarks='changed later')),
    # --- community service hours settlement (after approval)
    case('settle: admin marks approved hours settled, logged', ALLOW,
         'update', 'errands/e1', 'admin1', resource=decided('approved'),
         new=settled_hours(), mocks=[settle_hours_log()]),
    case('settle: remark is optional', ALLOW, 'update', 'errands/e1',
         'admin1', resource=decided('approved'),
         new=settled_hours(remark=''), mocks=[settle_hours_log()]),
    case('settle: needs its audit entry', DENY, 'update', 'errands/e1',
         'admin1', resource=decided('approved'), new=settled_hours()),
    case('settle: wrong audit action refused', DENY, 'update',
         'errands/e1', 'admin1', resource=decided('approved'),
         new=settled_hours(), mocks=[settle_hours_log('approve_hours')]),
    case('settle: runner cannot settle own hours', DENY, 'update',
         'errands/e1', 'run', resource=decided('approved'),
         new=settled_hours(by='run'),
         mocks=[settle_hours_log(admin='run')]),
    case('settle: requester cannot settle', DENY, 'update', 'errands/e1',
         'req', resource=decided('approved'), new=settled_hours(by='req'),
         mocks=[settle_hours_log(admin='req')]),
    case('settle: rejected hours cannot be settled', DENY, 'update',
         'errands/e1', 'admin1',
         resource=decided('rejected', 'Not eligible'),
         new=settled_hours(decided('rejected', 'Not eligible')),
         mocks=[settle_hours_log()]),
    case('settle: pending hours cannot be settled', DENY, 'update',
         'errands/e1', 'admin1', resource=hours_pending(),
         new=settled_hours(hours_pending()), mocks=[settle_hours_log()]),
    case('settle: cannot be settled twice', DENY, 'update', 'errands/e1',
         'admin1', resource=settled_hours(),
         new=settled_hours(remark='again'), mocks=[settle_hours_log()]),
    case('settle: must name the settling admin', DENY, 'update',
         'errands/e1', 'admin1', resource=decided('approved'),
         new=settled_hours(by='admin2'), mocks=[settle_hours_log()]),
    case('settle: time must be now', DENY, 'update', 'errands/e1',
         'admin1', resource=decided('approved'),
         new=settled_hours(at=NOW_MS - 86400000),
         mocks=[settle_hours_log()]),
    case('settle: cannot change the decision at the same time', DENY,
         'update', 'errands/e1', 'admin1', resource=decided('approved'),
         new=upd(settled_hours(), hoursRemarks='edited'),
         mocks=[settle_hours_log()]),
    case('settle: cannot change the status', DENY, 'update', 'errands/e1',
         'admin1', resource=decided('approved'),
         new=upd(settled_hours(), status='rejected'),
         mocks=[settle_hours_log()]),
    case('settle: admin cannot set settlement fields without the log',
         DENY, 'update', 'errands/e1', 'admin1',
         resource=decided('approved'),
         new=upd(decided('approved'), hoursSettledAt=NOW_MS)),
    # --- earned points (runner) and conversion into hours
    case('register: cannot start with earned points', DENY, 'create',
         'students/u9', 'u9',
         new=upd(student('u9', '2024999999', 'unsubmitted'),
                 earnedPoints=1000)),
    case('earn: runner credits a paid errand to the earned balance', ALLOW,
         'update', 'students/run', 'run', resource=runner_doc(100),
         new=runner_doc(220, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', paid_run()),
                m_get_after('errands/e1', credited_errand()), hours_tx()]),
    case('earn: errand side, marked credited with the balance', ALLOW,
         'update', 'errands/e1', 'run', resource=paid_run(),
         new=credited_errand(),
         mocks=[run_after(earned=120, lastCreditedErrand='e1')]),
    case('earn: must add exactly the points paid', DENY, 'update',
         'students/run', 'run', resource=runner_doc(100),
         new=runner_doc(400, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', paid_run()),
                m_get_after('errands/e1', credited_errand()), hours_tx()]),
    case('earn: cannot credit the same errand twice', DENY, 'update',
         'students/run', 'run', resource=runner_doc(220,
                                                    lastCreditedErrand='e1'),
         new=runner_doc(340, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', credited_errand()),
                m_get_after('errands/e1', credited_errand()), hours_tx()]),
    case('earn: errand cannot be marked credited twice', DENY, 'update',
         'errands/e1', 'run', resource=credited_errand(),
         new=credited_errand(pointsCreditedAt=NOW_MS + 1000),
         mocks=[run_after(earned=240, lastCreditedErrand='e1')]),
    case("earn: cannot credit another runner's errand", DENY, 'update',
         'students/run', 'run', resource=runner_doc(0),
         new=runner_doc(120, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', upd(errand('paid', runner='other'))),
                m_get_after('errands/e1',
                            upd(errand('paid', runner='other'),
                                pointsCredited=True)),
                hours_tx()]),
    case('earn: balance needs the errand marked in the same write', DENY,
         'update', 'students/run', 'run', resource=runner_doc(0),
         new=runner_doc(120, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', paid_run()),
                m_get_after('errands/e1', paid_run()), hours_tx()]),
    case('earn: errand already sent the old way cannot be credited', DENY,
         'update', 'students/run', 'run', resource=runner_doc(0),
         new=runner_doc(120, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', hours_pending()),
                m_get_after('errands/e1',
                            hours_pending(pointsCredited=True)),
                hours_tx()]),
    case('earn: runner cannot simply raise the balance', DENY, 'update',
         'students/run', 'run', resource=runner_doc(0),
         new=runner_doc(9999)),
    case('earn: requester cannot credit the runner', DENY, 'update',
         'students/run', 'req', resource=runner_doc(0),
         new=runner_doc(120, lastCreditedErrand='e1'),
         mocks=[m_get('errands/e1', paid_run()),
                m_get_after('errands/e1', credited_errand()), hours_tx()]),
    case('earn: errand side needs the balance update', DENY, 'update',
         'errands/e1', 'run', resource=paid_run(), new=credited_errand(),
         mocks=[run_after(earned=0)]),
    case('earn: requester cannot mark the errand credited', DENY,
         'update', 'errands/e1', 'req', resource=paid_run(),
         new=credited_errand(),
         mocks=[run_after(earned=120, lastCreditedErrand='e1')]),
    case('earn: admin cannot mark an errand credited directly', DENY,
         'update', 'errands/e1', 'admin1', resource=paid_run(),
         new=credited_errand()),
    case('earn: credited errand cannot also be submitted the old way',
         DENY, 'update', 'errands/e1', 'run', resource=credited_errand(),
         new=credited_errand(status='hours_pending', hoursSubmissionId='S1',
                             hoursSubmittedAt=NOW_MS)),
    case('earn: uncredited paid errand can still be submitted (old app)',
         ALLOW, 'update', 'errands/e1', 'run', resource=paid_run(),
         new=paid_run(status='hours_pending', hoursSubmissionId='S1',
                      hoursSubmittedAt=NOW_MS)),
    case('convert: runner creates a pending conversion', ALLOW, 'create',
         'hoursConversions/c1', 'run', new=conversion(),
         mocks=[run_after(earned=180, lastConversionId='c1')]),
    case('convert: balance drops by exactly the converted points', ALLOW,
         'update', 'students/run', 'run', resource=runner_doc(300),
         new=runner_doc(180, lastConversionId='c1'),
         mocks=[m_get_after('hoursConversions/c1', conversion())]),
    case('convert: balance must drop by the full amount', DENY, 'update',
         'students/run', 'run', resource=runner_doc(300),
         new=runner_doc(250, lastConversionId='c1'),
         mocks=[m_get_after('hoursConversions/c1', conversion())]),
    case('convert: cannot convert more than the balance', DENY, 'update',
         'students/run', 'run', resource=runner_doc(100),
         new=runner_doc(-20, lastConversionId='c1'),
         mocks=[m_get_after('hoursConversions/c1', conversion())]),
    case('convert: an existing conversion cannot be reused', DENY,
         'update', 'students/run', 'run', resource=runner_doc(300),
         new=runner_doc(180, lastConversionId='c1'),
         mocks=[m_get_after('hoursConversions/c1', conversion()),
                m_exists('hoursConversions/c1')]),
    case("convert: cannot spend balance on someone else's conversion",
         DENY, 'update', 'students/run', 'run', resource=runner_doc(300),
         new=runner_doc(180, lastConversionId='c1'),
         mocks=[m_get_after('hoursConversions/c1', conversion(uid='req'))]),
    case('convert: rate is fixed (100 points = 30 minutes)', DENY,
         'create', 'hoursConversions/c1', 'run',
         new=conversion(hours=1.2),
         mocks=[run_after(earned=180, lastConversionId='c1')]),
    case('convert: must start pending', DENY, 'create',
         'hoursConversions/c1', 'run', new=conversion(status='approved'),
         mocks=[run_after(earned=180, lastConversionId='c1')]),
    case('convert: needs the balance drop in the same write', DENY,
         'create', 'hoursConversions/c1', 'run', new=conversion(),
         mocks=[run_after(earned=300)]),
    case('convert: cannot convert for another student', DENY, 'create',
         'hoursConversions/c1', 'req', new=conversion(),
         mocks=[run_after(earned=180, lastConversionId='c1')]),
    case('convert: zero points refused', DENY, 'create',
         'hoursConversions/c1', 'run', new=conversion(points=0),
         mocks=[run_after(earned=300, lastConversionId='c1')]),
    case('convert: cannot add review fields', DENY, 'create',
         'hoursConversions/c1', 'run',
         new=conversion(reviewedBy='run'),
         mocks=[run_after(earned=180, lastConversionId='c1')]),
    case('convert: owner reads own conversion', ALLOW, 'get',
         'hoursConversions/c1', 'run', resource=conversion()),
    case("convert: other students cannot read it", DENY, 'get',
         'hoursConversions/c1', 'req', resource=conversion()),
    case('convert: admin reads conversions', ALLOW, 'get',
         'hoursConversions/c1', 'admin1', resource=conversion()),
    case('convert: admin approves, exact hours added, logged', ALLOW,
         'update', 'hoursConversions/c1', 'admin1', resource=conversion(),
         new=conv_decided('approved'),
         mocks=[conv_log('approve_conversion'), run_after(serviceHours=0.6)]),
    case('convert: approve must add exactly its hours', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conversion(),
         new=conv_decided('approved'),
         mocks=[conv_log('approve_conversion'), run_after(serviceHours=5)]),
    case('convert: approve needs its audit entry', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conversion(),
         new=conv_decided('approved'), mocks=[run_after(serviceHours=0.6)]),
    case('convert: runner cannot approve own conversion', DENY, 'update',
         'hoursConversions/c1', 'run', resource=conversion(),
         new=conv_decided('approved', by='run'),
         mocks=[conv_log('approve_conversion', admin='run'),
                run_after(serviceHours=0.6)]),
    case('convert: reject with reason returns points to the runner', ALLOW,
         'update', 'hoursConversions/c1', 'admin1', resource=conversion(),
         new=conv_decided('rejected', 'Errands not eligible'),
         mocks=[conv_log('reject_conversion'), run_after(earned=120)]),
    case('convert: reject needs a reason', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conversion(),
         new=conv_decided('rejected', ''),
         mocks=[conv_log('reject_conversion'), run_after(earned=120)]),
    case('convert: reject must restore the runner balance', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conversion(),
         new=conv_decided('rejected', 'Not eligible'),
         mocks=[conv_log('reject_conversion'), run_after(earned=0),
                requester_after(620)]),
    case('convert: cannot be decided twice', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conv_decided('approved'),
         new=conv_decided('rejected', 'Changed my mind'),
         mocks=[conv_log('reject_conversion'), run_after(earned=120)]),
    case('convert: points cannot change while deciding', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conversion(),
         new=upd(conv_decided('approved'), points=999),
         mocks=[conv_log('approve_conversion'), run_after(serviceHours=0.6)]),
    case('convert: admin marks approved conversion settled', ALLOW,
         'update', 'hoursConversions/c1', 'admin1',
         resource=conv_decided('approved'), new=conv_settled(),
         mocks=[conv_log('settle_conversion', lid='L2')]),
    case('convert: settle needs its audit entry', DENY, 'update',
         'hoursConversions/c1', 'admin1',
         resource=conv_decided('approved'), new=conv_settled()),
    case('convert: cannot be settled twice', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conv_settled(),
         new=conv_settled(remark='again'),
         mocks=[conv_log('settle_conversion', lid='L2')]),
    case('convert: rejected conversion cannot be settled', DENY, 'update',
         'hoursConversions/c1', 'admin1',
         resource=conv_decided('rejected', 'No'),
         new=upd(conv_decided('rejected', 'No'), settledBy='admin1',
                 settledAt=NOW_MS, settlementRemark='', settleLogId='L2'),
         mocks=[conv_log('settle_conversion', lid='L2')]),
    case('convert: pending conversion cannot be settled', DENY, 'update',
         'hoursConversions/c1', 'admin1', resource=conversion(),
         new=upd(conversion(), settledBy='admin1', settledAt=NOW_MS,
                 settlementRemark='', settleLogId='L2'),
         mocks=[conv_log('settle_conversion', lid='L2')]),
    case('convert: runner cannot settle', DENY, 'update',
         'hoursConversions/c1', 'run', resource=conv_decided('approved'),
         new=conv_settled(by='run'),
         mocks=[conv_log('settle_conversion', admin='run', lid='L2')]),
    case('convert: never deleted, even by admins', DENY, 'delete',
         'hoursConversions/c1', 'admin1', resource=conversion()),
    case('convert: runner cannot delete own conversion', DENY, 'delete',
         'hoursConversions/c1', 'run', resource=conversion()),
    case('convert: runner leaves themselves a conversion receipt', ALLOW,
         'create', 'notifications/n9', 'run',
         new=upd(notif(to='run', frm='run', type_='hours'), errandId=None)),
    case('convert: receipt type cannot be sent to someone else', DENY,
         'create', 'notifications/n9', 'run',
         new=upd(notif(to='req', frm='run', type_='hours'), errandId=None)),
    # --- payment, cancel, dispute
    case('requester pays (points -> paid)', ALLOW, 'update', 'errands/e1',
         'req', resource=handed, new=upd(handed, status='paid'),
         mocks=[m_exists_after('transactions/e1'),
                m_get_after('transactions/e1', txn('points', 'points'))]),
    case('requester pays cash -> fulfilled', ALLOW, 'update', 'errands/e1',
         'req', resource=handed, new=upd(handed, status='fulfilled'),
         mocks=[m_exists_after('transactions/e1'),
                m_get_after('transactions/e1', txn())]),
    case('pay: cannot mark paid without a payment record', DENY, 'update',
         'errands/e1', 'req', resource=handed, new=upd(handed, status='paid'),
         mocks=[m_exists_after('transactions/e1', False)]),
    case('pay: cash payment cannot claim hours (paid)', DENY, 'update',
         'errands/e1', 'req', resource=handed, new=upd(handed, status='paid'),
         mocks=[m_exists_after('transactions/e1'),
                m_get_after('transactions/e1', txn())]),

    # --- transactions must match the errand
    case('tx: cash payment record', ALLOW, 'create', 'transactions/e1',
         'req', new=txn(), mocks=[errand_mock(handed), balance_after(500)]),
    case('tx: points payment deducts the points', ALLOW, 'create',
         'transactions/e1', 'req', new=txn('points', 'points'),
         mocks=[errand_mock(handed), balance_after(380)]),
    case('tx: points not actually deducted', DENY, 'create',
         'transactions/e1', 'req', new=txn('points', 'points'),
         mocks=[errand_mock(handed), balance_after(500)]),
    # 120 points: 0.6 h at the new rate (100 points = 30 minutes); 1.2 h
    # at the old rate is still allowed during the switch-over.
    case('tx: hours at the new rate (100 points = 30 min)', ALLOW, 'create',
         'transactions/e1', 'req', new=txn('points', 'points', hoursEarned=0.6),
         mocks=[errand_mock(handed), balance_after(380)]),
    case('tx: old rate still accepted during switch-over', ALLOW, 'create',
         'transactions/e1', 'req', new=txn('points', 'points', hoursEarned=1.2),
         mocks=[errand_mock(handed), balance_after(380)]),
    case('tx: any other hours are refused', DENY, 'create',
         'transactions/e1', 'req', new=txn('points', 'points', hoursEarned=0.9),
         mocks=[errand_mock(handed), balance_after(380)]),
    case('tx: inflated service hours', DENY, 'create', 'transactions/e1',
         'req', new=txn('points', 'points', hoursEarned=50.0),
         mocks=[errand_mock(handed), balance_after(380)]),
    case('tx: points to runner do not match methods', DENY, 'create',
         'transactions/e1', 'req', new=txn(pointsToRunner=120, hoursEarned=1.2),
         mocks=[errand_mock(handed), balance_after(380)]),
    case('tx: item cost must be the actual cost', DENY, 'create',
         'transactions/e1', 'req', new=txn(item=95),
         mocks=[errand_mock(handed), balance_after(500)]),
    case('tx: reward must match the errand', DENY, 'create',
         'transactions/e1', 'req', new=txn(fee=200),
         mocks=[errand_mock(handed), balance_after(500)]),
    case('tx: runner must be the errand runner', DENY, 'create',
         'transactions/e1', 'req', new=txn(runner='new'),
         mocks=[errand_mock(handed), balance_after(500)]),
    case('tx: not before hand-off', DENY, 'create', 'transactions/e1',
         'req', new=txn(), mocks=[errand_mock(awaiting), balance_after(500)]),
    case('tx: runner cannot write the payment record', DENY, 'create',
         'transactions/e1', 'run', new=upd(txn(), requesterId='run'),
         mocks=[errand_mock(handed), balance_after(500)]),
    case('tx: requester cannot edit it afterwards', DENY, 'update',
         'transactions/e1', 'req', resource=txn(),
         new=txn(pointsToRunner=500), mocks=[errand_mock(handed)]),
    case('requester cancels open errand', ALLOW, 'update', 'errands/e1',
         'req', resource=posted, new=upd(posted, status='cancelled')),
    case('requester cancels while awaiting approval', ALLOW, 'update',
         'errands/e1', 'req', resource=pending,
         new=upd(pending, status='cancelled')),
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
         new=notif(), mocks=[errand_mock(awaiting)]),
    case('notify: not someone outside the errand', DENY, 'create',
         'notifications/n1', 'run', new=notif(to='new'),
         mocks=[errand_mock(awaiting)]),
    case('notify: outsider cannot notify a participant', DENY, 'create',
         'notifications/n1', 'new', new=notif(frm='new'),
         mocks=[errand_mock(awaiting)]),
    case('notify: student cannot send fake system alerts', DENY, 'create',
         'notifications/n1', 'run',
         new=upd(notif(type_='system', errand_id=None),
                 title='Your account was suspended')),
    case('notify: unknown type rejected', DENY, 'create', 'notifications/n1',
         'run', new=notif(type_='verification'),
         mocks=[errand_mock(awaiting)]),
    case('notify: admin can notify anyone', ALLOW, 'create',
         'notifications/n1', 'admin1',
         new=notif(to='new', frm='admin1', type_='system', errand_id=None)),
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
    case('chat: message with extra fields denied', DENY, 'create',
         'chats/e1/messages/m2', 'req',
         new={'senderId': 'req', 'text': 'Hi', 'createdAt': NOW_MS,
              'blob': 'x' * 100},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: empty message denied', DENY, 'create', 'chats/e1/messages/m3',
         'req', new={'senderId': 'req', 'text': '', 'createdAt': NOW_MS},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: cannot send as the other person', DENY, 'create',
         'chats/e1/messages/m4', 'req',
         new={'senderId': 'run', 'text': 'Hi', 'createdAt': NOW_MS},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: message over 1000 characters denied', DENY, 'create',
         'chats/e1/messages/m5', 'req',
         new={'senderId': 'req', 'text': 'x' * 1001, 'createdAt': NOW_MS},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: send message with server time', ALLOW, 'create',
         'chats/e1/messages/m6', 'req',
         new={'senderId': 'req', 'text': 'Hi', 'createdAt': NOW_MS,
              'sentAt': NOW},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: made-up server time denied', DENY, 'create',
         'chats/e1/messages/m7', 'req',
         new={'senderId': 'req', 'text': 'Hi', 'createdAt': NOW_MS,
              'sentAt': '2026-11-28T09:50:00Z'},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: outsider cannot send', DENY, 'create',
         'chats/e1/messages/m8', 'new',
         new={'senderId': 'new', 'text': 'Hi', 'createdAt': NOW_MS},
         mocks=[m_get('chats/e1', {'participants': ['req', 'run']})]),
    case('chat: messages cannot be edited', DENY, 'update',
         'chats/e1/messages/m1', 'req',
         resource={'senderId': 'req', 'text': 'Hi', 'createdAt': NOW_MS},
         new={'senderId': 'req', 'text': 'Changed', 'createdAt': NOW_MS},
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
    case('errand report: student reports an approved errand', ALLOW,
         'create', 'reports/errand_e1_run', 'run', new=errand_report(),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('errand report: one per student (second is an update)', DENY,
         'update', 'reports/errand_e1_run', 'run',
         resource=errand_report(), new=errand_report(details='again'),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('errand report: free-form id cannot dodge the limit', DENY,
         'create', 'reports/r2', 'run', new=errand_report(),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('errand report: cannot report own errand', DENY, 'create',
         'reports/errand_e1_req', 'req', new=errand_report('req'),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('errand report: unverified student blocked', DENY, 'create',
         'reports/errand_e1_new', 'new', new=errand_report('new'),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('errand report: cannot pre-resolve', DENY, 'create',
         'reports/errand_e1_run', 'run',
         new=errand_report(resolution='nothing wrong'),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('errand report: must name the real requester', DENY, 'create',
         'reports/errand_e1_run', 'run',
         new=errand_report(reportedId='someone'),
         mocks=[errand_mock(posted), m_exists('errands/e1')]),
    case('reports: student cannot change a report', DENY, 'update',
         'reports/errand_e1_run', 'run', resource=errand_report(),
         new=errand_report(status='dismissed')),
    case('reports: admin marks under review', ALLOW, 'update',
         'reports/errand_e1_run', 'admin1', resource=errand_report(),
         new=errand_report(status='under_review', reviewedBy='admin1')),

    # --- audit log
    case('log: admin writes own entry', ALLOW, 'create', 'adminLogs/L1',
         'admin1', new=log_entry()),
    case('log: cannot write as another admin', DENY, 'create',
         'adminLogs/L1', 'admin1', new=log_entry(admin='admin2')),
    case('log: students cannot write', DENY, 'create', 'adminLogs/L1', 'run',
         new=log_entry(admin='run')),
    case('log: entries cannot be edited', DENY, 'update', 'adminLogs/L1',
         'admin1', resource=log_entry(), new=log_entry(reason='changed')),
    case('log: entries cannot be deleted', DENY, 'delete', 'adminLogs/L1',
         'admin1', resource=log_entry()),
    case('log: students cannot read', DENY, 'get', 'adminLogs/L1', 'run',
         resource=log_entry()),
    case('log: admins can read', ALLOW, 'get', 'adminLogs/L1', 'admin1',
         resource=log_entry()),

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

    # --- input validation
    case('post: oversized title rejected', DENY, 'create', 'errands/e1',
         'req', new=upd(pending, title='x' * 500)),
    case('post: unknown category rejected', DENY, 'create', 'errands/e1',
         'req', new=upd(pending, category='Anything')),
    case('post: unknown urgency rejected', DENY, 'create', 'errands/e1',
         'req', new=upd(pending, urgency='asap!!')),
    case('post: zero time limit rejected', DENY, 'create', 'errands/e1',
         'req', new=upd(pending, timeLimitMinutes=0)),
    case('profile: oversized name rejected', DENY, 'update', 'students/req',
         'req', resource=student('req', '2024000001'),
         new=upd(student('req', '2024000001'), fullName='x' * 500)),
    case('profile: normal update', ALLOW, 'update', 'students/req', 'req',
         resource=student('req', '2024000001'),
         new=upd(student('req', '2024000001'), fullName='Maya Santos',
                 phone='09171234567')),

    # --- student ID roster
    case('roster off: any valid Student ID can register', ALLOW, 'create',
         'studentIds/2024999999', 'u9', new={'uid': 'u9'}),
    case('roster on: unlisted Student ID blocked', DENY, 'create',
         'studentIds/2024999999', 'u9', new={'uid': 'u9'}, mocks=ROSTER_ON),
    case('roster on: listed Student ID allowed', ALLOW, 'create',
         'studentIds/2024999999', 'u9', new={'uid': 'u9'},
         mocks=ROSTER_ON + [m_exists('roster/2024999999')]),
    case('register: malformed Student ID rejected', DENY, 'create',
         'studentIds/abc', 'u9', new={'uid': 'u9'}),
    case('roster: students cannot add themselves', DENY, 'create',
         'roster/2024999999', 'u9', new={'studentId': '2024999999'}),
    case('roster: admin manages roster', ALLOW, 'create',
         'roster/2024999999', 'admin1', new={'studentId': '2024999999'}),
    case('config: students cannot switch roster off', DENY, 'update',
         'config/registration', 'req', resource={'requireRoster': True},
         new={'requireRoster': False}),

    # --- account activity
    # --- failed sign-ins (written while signed out)
    case('failed sign-in: recorded while signed out', ALLOW, 'create',
         'failedSignIns/f1', None, new=failed()),
    case('failed sign-in: admin login failure recorded', ALLOW, 'create',
         'failedSignIns/f1', None, new=failed(role='admin', reason='too_many')),
    case('failed sign-in: no plain email field', DENY, 'create',
         'failedSignIns/f1', None, new=failed(email_plain='stud@gmail.com')),
    case('failed sign-in: no password field', DENY, 'create',
         'failedSignIns/f1', None, new=failed(password='secret1')),
    case('failed sign-in: hash must be a SHA-256 fingerprint', DENY,
         'create', 'failedSignIns/f1', None,
         new=failed(emailHash='stud@gmail.com')),
    case('failed sign-in: unknown reason refused', DENY, 'create',
         'failedSignIns/f1', None, new=failed(reason='hacked')),
    case('failed sign-in: unknown role refused', DENY, 'create',
         'failedSignIns/f1', None, new=failed(role='super_admin')),
    case('failed sign-in: missing field refused', DENY, 'create',
         'failedSignIns/f1', None,
         new={k: v for k, v in failed().items() if k != 'reason'}),
    case('failed sign-in: back-dated time refused', DENY, 'create',
         'failedSignIns/f1', None, new=failed(at=NOW_MS - 86400000)),
    case('failed sign-in: oversized hint refused', DENY, 'create',
         'failedSignIns/f1', None, new=failed(emailHint='x' * 61)),
    case('failed sign-in: owner reads attempts on their email', ALLOW,
         'get', 'failedSignIns/f1', 'req', resource=failed(),
         email='stud@gmail.com'),
    case('failed sign-in: email case does not matter', ALLOW, 'get',
         'failedSignIns/f1', 'req', resource=failed(), email='Stud@Gmail.com'),
    case('failed sign-in: others cannot read it', DENY, 'get',
         'failedSignIns/f1', 'run', resource=failed(),
         email='other@gmail.com'),
    case('failed sign-in: signed-out users cannot read it', DENY, 'get',
         'failedSignIns/f1', None, resource=failed()),
    case('failed sign-in: admin reads all', ALLOW, 'get',
         'failedSignIns/f1', 'admin1', resource=failed()),
    case('failed sign-in: cannot be edited', DENY, 'update',
         'failedSignIns/f1', 'req', resource=failed(),
         new=failed(reason='too_many'), email='stud@gmail.com'),
    case('failed sign-in: cannot be deleted, even by an admin', DENY,
         'delete', 'failedSignIns/f1', 'admin1', resource=failed()),
    case('activity: record own sign-in', ALLOW, 'create', 'activity/a1',
         'req', new=activity()),
    case('activity: cannot record for someone else', DENY, 'create',
         'activity/a1', 'req', new=activity(uid='run')),
    case('activity: unknown type rejected', DENY, 'create', 'activity/a1',
         'req', new=activity(type_='make_admin')),
    case('activity: extra fields rejected', DENY, 'create', 'activity/a1',
         'req', new=activity(ip='1.2.3.4', note='x')),
    case('activity: cannot be edited', DENY, 'update', 'activity/a1', 'req',
         resource=activity(), new=activity(at=1)),
    case('activity: cannot be deleted', DENY, 'delete', 'activity/a1', 'req',
         resource=activity()),
    case('activity: own history readable', ALLOW, 'get', 'activity/a1',
         'req', resource=activity()),
    case('activity: others cannot read it', DENY, 'get', 'activity/a1',
         'run', resource=activity()),
    case('activity: admins can review it', ALLOW, 'get', 'activity/a1',
         'admin1', resource=activity()),

    # --- administrator records: server only (netlify/functions/admin.mjs)
    case('admins: own record readable', ALLOW, 'get', 'admins/admin1',
         'admin1', resource=admin_doc('super_admin')),
    case('admins: a student cannot read admin records', DENY, 'get',
         'admins/admin1', 'req', resource=admin_doc('super_admin')),
    case('admins: nobody creates an admin record from the app', DENY,
         'create', 'admins/new', 'new', new=admin_doc()),
    case('admins: even an admin cannot create one from the app', DENY,
         'create', 'admins/new', 'admin1', new=admin_doc()),
    case('admins: an admin cannot promote itself', DENY, 'update',
         'admins/admin9', 'admin9', resource=admin_doc(),
         new=upd(admin_doc(), role='super_admin')),
    case('admins: an admin cannot reactivate itself', DENY, 'update',
         'admins/admin9', 'admin9',
         resource=upd(admin_doc(), status='inactive'),
         new=admin_doc()),
    case('admins: no deleting admin records from the app', DENY, 'delete',
         'admins/admin2', 'admin1', resource=admin_doc()),
    case('admins: a student cannot write its own admin record', DENY,
         'create', 'admins/req', 'req', new=admin_doc('super_admin')),
    case('invitations: unreadable from the app, even by admins', DENY,
         'get', 'adminInvitations/i1', 'admin1',
         resource={'email': 'n@x', 'codeHash': 'ab', 'status': 'pending'}),
    case('invitations: cannot be created from the app', DENY, 'create',
         'adminInvitations/i1', 'admin1',
         new={'email': 'n@x', 'codeHash': 'ab', 'status': 'pending'}),
    case('invitations: cannot be marked used from the app', DENY, 'update',
         'adminInvitations/i1', 'new',
         resource={'email': 'n@x', 'codeHash': 'ab', 'status': 'pending'},
         new={'email': 'n@x', 'codeHash': 'ab', 'status': 'used'}),
    case('deactivated admins: record unreadable from the app', DENY, 'get',
         'inactiveAdmins/admin9', 'admin1',
         resource=upd(admin_doc(), status='inactive')),
    case('deactivated admins: cannot be moved back from the app', DENY,
         'create', 'admins/admin9', 'admin9', new=admin_doc()),
    case('old admin codes: closed', DENY, 'update',
         'adminCodes/KUYOG-ABCD2345EFGH6789', 'new',
         resource={'used': False}, new={'used': True, 'usedBy': 'new'}),
    case('deactivated admin: no admin reads', DENY, 'get', 'activity/a1',
         'admin9', resource=activity()),
    case('deactivated admin: cannot suspend a student', DENY, 'update',
         'students/req', 'admin9', resource=student('req', '2024000001'),
         new=upd(student('req', '2024000001'), suspended=True,
                 suspensionReason='Repeated fake errands')),
    case('admin suspends a student', ALLOW, 'update', 'students/req',
         'admin1', resource=student('req', '2024000001'),
         new=upd(student('req', '2024000001'), suspended=True,
                 suspensionReason='Repeated fake errands')),

    # --- anonymous
    case('signed-out users read nothing', DENY, 'get', 'errands/e1', None,
         resource=posted),
    case('signed-out: no student profiles', DENY, 'get', 'students/req',
         None, resource=student('req', '2024000001')),
    case('signed-out: no reports', DENY, 'get', 'reports/r1', None,
         resource={'reporterId': 'req'}),
    case('signed-out: cannot post', DENY, 'create', 'errands/e1', None,
         new=pending),
]


BATCH = 200   # the Rules API refuses larger test suites


def main():
    source = open('firestore.rules', encoding='utf-8').read()
    res = {'testResults': []}
    for start in range(0, len(CASES), BATCH):
        body = {
            'source': {'files': [{'name': 'firestore.rules', 'content': source}]},
            'testSuite': {'testCases': [tc for _, tc in CASES[start:start + BATCH]]},
        }
        req = urllib.request.Request(
            f'https://firebaserules.googleapis.com/v1/projects/{PROJECT}:test',
            data=json.dumps(body).encode(), method='POST',
            headers={'Authorization': 'Bearer ' + token(),
                     'Content-Type': 'application/json'})
        try:
            with urllib.request.urlopen(req) as r:
                part = json.load(r)
        except urllib.error.HTTPError as e:
            print('API error', e.code, e.read().decode()[:2000])
            return 2
        res['testResults'] += part.get('testResults', [])
        res.setdefault('issues', part.get('issues'))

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
