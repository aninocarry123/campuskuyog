"""Prints a new single-use admin access code for CampusKuyog.

The code is random (16 letters/digits, ~80 bits), so it cannot be guessed.
The Firestore rules reject codes shorter than 12 characters after "KUYOG-".
Nothing is written anywhere: add the code yourself, then give it privately
to the new USG / OSA administrator.

Usage:
    python tool/new_admin_code.py

Then in the Firebase console -> Firestore -> adminCodes -> Add document:
    Document ID: the printed code
    Field:       used (boolean) = false
"""
import secrets
import string

# No 0/O or 1/I, so the code is easy to read out and type.
ALPHABET = ''.join(c for c in string.ascii_uppercase + string.digits
                   if c not in '0O1I')


def new_code(length=16):
    return 'KUYOG-' + ''.join(secrets.choice(ALPHABET) for _ in range(length))


if __name__ == '__main__':
    print(new_code())
