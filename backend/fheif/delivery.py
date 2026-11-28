# SPDX-License-Identifier: CC0-1.0
"""Delivery of a holder's contribution to the audience of a release.

A contribution is sealed to the delivery key the disclosure request committed to, so only the
audience of that request can open it. For a release to the public it is not sealed.
"""

from eth_utils import keccak
from nacl.public import PrivateKey, PublicKey, SealedBox


def new_delivery_key():
    return PrivateKey.generate()


def delivery_key_hash(private_key):
    return keccak(bytes(private_key.public_key))


def seal(public_key_bytes, data):
    return SealedBox(PublicKey(public_key_bytes)).encrypt(data)


def open_sealed(private_key, sealed):
    return SealedBox(private_key).decrypt(sealed)
