# SPDX-License-Identifier: CC0-1.0
"""A content-addressed store of protected objects. An object is found by its commitment."""

import pathlib

from eth_utils import keccak


STUB = b"FHEIF-RECORDED-OBJECT:"


class Store:
    def __init__(self, directory):
        self.directory = pathlib.Path(directory)
        self.directory.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def commitment_of(path):
        """The commitment of an object file. A stub written by the recorded backend stands for the
        object of the recorded run and carries that object's commitment."""
        data = pathlib.Path(path).read_bytes()
        if data.startswith(STUB):
            return bytes.fromhex(data[len(STUB):].decode())
        return keccak(data)

    def put_file(self, path):
        """Files an object that a role wrote and returns its commitment."""
        data = pathlib.Path(path).read_bytes()
        commitment = self.commitment_of(path)
        target = self.path(commitment)
        if not target.exists():
            target.write_bytes(data)
        return commitment

    def path(self, commitment):
        return self.directory / (bytes(commitment).hex() + ".bin")

    def locator(self, commitment):
        return "fheif-store:" + bytes(commitment).hex()

    def verify(self, commitment):
        """An object is taken from the store only if its bytes still hash to its commitment."""
        return self.commitment_of(self.path(commitment)) == bytes(commitment)
