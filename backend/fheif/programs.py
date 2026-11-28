# SPDX-License-Identifier: CC0-1.0
"""The example programs of the matching case, written over an abstract set of gates.

A gate set offers `xor`, `negate`, `conj` and `pack`. The OpenFHE backend supplies gates over
ciphertexts; the test-only backend supplies gates over plain bits. A value is a list of bits, least
significant first; an object is a list of such bits in the layout the program documents state.
"""

# The multiplicative depth the profile of the example allows, and the deepest program needs.
DEPTH = 12


def less_than(gates, a, b):
    """1 when the number a is strictly below the number b. Depth: log2(bits) + 1."""
    n = len(a)
    equal = [gates.negate(gates.xor(a[i], b[i])) for i in range(n)]
    below = [gates.conj(gates.negate(a[i]), b[i]) for i in range(n)]
    suffix, distance = list(equal), 1
    while distance < n:
        suffix = [
            gates.conj(suffix[i], suffix[i + distance]) if i + distance < n else suffix[i] for i in range(n)
        ]
        distance *= 2
    result = below[n - 1]
    for i in range(n - 1):
        result = gates.xor(result, gates.conj(below[i], suffix[i + 1]))
    return result


def best_quote(gates, quote_a, quote_b):
    """State 1: [a_is_lower, lower quote bits]. A wins only when strictly lower; a tie goes to B."""
    a_is_lower = less_than(gates, quote_a, quote_b)
    lower = [gates.xor(quote_b[i], gates.conj(a_is_lower, gates.xor(quote_a[i], quote_b[i]))) for i in range(len(quote_a))]
    return [a_is_lower] + lower


def cap_check(gates, state_one, cap):
    """State 2: [deal, a_is_lower, lower quote bits]. A deal when the lower quote does not exceed the cap."""
    a_is_lower, lower = state_one[0], state_one[1:]
    deal = gates.negate(less_than(gates, cap, lower))
    return [deal, a_is_lower] + lower


def view_client(gates, state_two):
    """Packed [deal, deal and A won, price bits if deal]. Nothing about the losing quote."""
    deal, a_is_lower, lower = state_two[0], state_two[1], state_two[2:]
    return [gates.pack([deal, gates.conj(deal, a_is_lower)] + [gates.conj(deal, bit) for bit in lower])]


def view_supplier_a(gates, state_two):
    """Packed [A won the deal]."""
    return [gates.pack([gates.conj(state_two[0], state_two[1])])]


def view_supplier_b(gates, state_two):
    """Packed [B won the deal]."""
    deal, a_is_lower = state_two[0], state_two[1]
    return [gates.pack([gates.xor(deal, gates.conj(deal, a_is_lower))])]


def view_public(gates, state_two):
    """Packed [deal]. The output object holds this one ciphertext and nothing else of the state."""
    return [gates.pack([state_two[0]])]


PROGRAMS = {
    "best-quote": (best_quote, 2),
    "cap-check": (cap_check, 2),
    "view-client": (view_client, 1),
    "view-supplier-a": (view_supplier_a, 1),
    "view-supplier-b": (view_supplier_b, 1),
    "view-public": (view_public, 1),
}


def run(gates, name, inputs):
    if name not in PROGRAMS:
        raise ValueError(f"unknown program {name}")
    function, arity = PROGRAMS[name]
    if len(inputs) != arity:
        raise ValueError(f"{name} takes {arity} input object(s)")
    return function(gates, *inputs)


# The same programs over plain integers: the relation the encrypted results are checked against.
def reference(quote_a, quote_b, cap, bits):
    a_is_lower = int(quote_a < quote_b)
    lower = quote_a if a_is_lower else quote_b
    deal = int(lower <= cap)
    price_bits = [((lower >> i) & 1) & deal for i in range(bits)]
    return {
        "state-1": [[a_is_lower]] + [[(lower >> i) & 1] for i in range(bits)],
        "state-2": [[deal], [a_is_lower]] + [[(lower >> i) & 1] for i in range(bits)],
        "view-client": [[deal, deal & a_is_lower] + price_bits],
        "view-supplier-a": [[deal & a_is_lower]],
        "view-supplier-b": [[deal & (1 - a_is_lower)]],
        "view-public": [[deal]],
    }
