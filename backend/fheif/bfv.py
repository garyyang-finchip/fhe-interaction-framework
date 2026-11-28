# SPDX-License-Identifier: CC0-1.0
"""Threshold BFV over bits with OpenFHE: context, serialization and the example programs.

Every protected value is a list of ciphertexts, one bit each, least significant bit first. The
plaintext modulus is 2, so addition is XOR and multiplication is AND. A program uses the public
evaluation key only. No function in this module touches a secret share except `partial_decrypt`,
which takes the share as an argument.
"""

import struct

import openfhe as fhe

from . import programs

MAGIC = b"FHEIFOBJ1"
DEPTH = programs.DEPTH


def make_context(depth=DEPTH):
    params = fhe.CCParamsBFVRNS()
    params.SetPlaintextModulus(2)
    params.SetMultiplicativeDepth(depth)
    # Noise flooding of partial decryptions: the protection this profile declares for released results.
    params.SetMultipartyMode(fhe.NOISE_FLOODING_MULTIPARTY)
    context = fhe.GenCryptoContext(params)
    for feature in (fhe.PKE, fhe.KEYSWITCH, fhe.LEVELEDSHE, fhe.ADVANCEDSHE, fhe.MULTIPARTY):
        context.Enable(feature)
    return context


def dump(item):
    return fhe.Serialize(item, fhe.BINARY)


def load_context(data):
    return _first(fhe.DeserializeCryptoContextString(data, fhe.BINARY))


def load_public_key(data):
    return _first(fhe.DeserializePublicKeyString(data, fhe.BINARY))


def load_private_key(data):
    return _first(fhe.DeserializePrivateKeyString(data, fhe.BINARY))


def load_eval_key(data):
    return _first(fhe.DeserializeEvalKeyString(data, fhe.BINARY))


def load_ciphertext(data):
    return _first(fhe.DeserializeCiphertextString(data, fhe.BINARY))


def _first(result):
    return result[0] if isinstance(result, tuple) else result


# Objects: a framed list of serialized ciphertexts. The commitment of an object is the hash of these bytes.


def pack_object(ciphertexts):
    parts = [MAGIC, struct.pack(">I", len(ciphertexts))]
    for ciphertext in ciphertexts:
        data = dump(ciphertext)
        parts.append(struct.pack(">Q", len(data)))
        parts.append(data)
    return b"".join(parts)


def unpack_object(data):
    if data[: len(MAGIC)] != MAGIC:
        raise ValueError("not a protected object of this profile")
    (count,) = struct.unpack_from(">I", data, len(MAGIC))
    offset = len(MAGIC) + 4
    ciphertexts = []
    for _ in range(count):
        (length,) = struct.unpack_from(">Q", data, offset)
        offset += 8
        ciphertexts.append(load_ciphertext(data[offset : offset + length]))
        offset += length
    if offset != len(data):
        raise ValueError("trailing bytes in a protected object")
    return ciphertexts


# Encryption and decryption


def encrypt_bits(context, public_key, value, bits):
    if not 0 <= value < (1 << bits):
        raise ValueError("value out of the declared range")
    return [
        context.Encrypt(public_key, context.MakeCoefPackedPlaintext([(value >> i) & 1])) for i in range(bits)
    ]


def partial_decrypt(context, secret_share, ciphertexts, lead):
    """One holder's contribution to the decryption of every ciphertext of an object."""
    if lead:
        return list(context.MultipartyDecryptLead(ciphertexts, secret_share))
    return list(context.MultipartyDecryptMain(ciphertexts, secret_share))


def fuse(context, partials_per_holder, length):
    """Combines the contributions of all holders. Returns the first `length` plaintext coefficients
    of every ciphertext of the object, as bits."""
    values = []
    for parts in zip(*partials_per_holder):
        plaintext = context.MultipartyDecryptFusion(list(parts))
        plaintext.SetLength(length)
        values.append([int(v) & 1 for v in plaintext.GetCoefPackedValue()[:length]])
    return values


# Gates


class Gates:
    """Boolean gates over ciphertexts of single bits. Counts multiplications."""

    def __init__(self, context):
        self.context = context
        self.one = context.MakeCoefPackedPlaintext([1])
        self.multiplications = 0

    def xor(self, a, b):
        return self.context.EvalAdd(a, b)

    def negate(self, a):
        return self.context.EvalAdd(a, self.one)

    def conj(self, a, b):
        self.multiplications += 1
        return self.context.EvalMult(a, b)

    def pack(self, bits):
        """One ciphertext whose plaintext coefficients are the given bits, in order, and zero elsewhere.
        Each input encrypts a constant; multiplying by a monomial moves it to its coefficient."""
        packed = bits[0]
        for i in range(1, len(bits)):
            monomial = self.context.MakeCoefPackedPlaintext([0] * i + [1])
            packed = self.context.EvalAdd(packed, self.context.EvalMult(bits[i], monomial))
        return packed


def run_program(context, name, inputs):
    gates = Gates(context)
    return programs.run(gates, name, inputs), gates.multiplications
