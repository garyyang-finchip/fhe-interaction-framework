#!/usr/bin/env python3
# SPDX-License-Identifier: CC0-1.0
"""Checks the specification against the files it quotes and builds the ERCs filing package.

    python3 scripts/make-filing-package.py           checks, then writes the package
    python3 scripts/make-filing-package.py --check   checks only, writes nothing
    python3 scripts/make-filing-package.py --discussions-to <link of the topic>
                                                     puts the link on the discussions-to line of the
                                                     specification, then checks and writes

The package is written to ercs-pr-package/, which is not kept in the repository, and holds
exactly what goes to the ERCs repository: ERCS/erc-8525.md and assets/erc-8525/. The number 8525
was assigned by an editor on 2026-11-29; until then the proposal carried the placeholder 9999.

Before anything is written the script verifies that

  * the preamble satisfies the limits the ERCs repository enforces;
  * every interface quoted in the specification is identical to its file;
  * the table of well-known identifiers and the type strings are those of the vectors;
  * every identifier, hash and address quoted in the specification is in the vectors;
  * every example document is valid under its schema;
  * every asset is linked from the specification and every link resolves;
  * the text avoids the forms the ERCs validator rejects;
  * every file is plain ASCII and non-empty.
"""

import argparse
import hashlib
import json
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
NUMBER = "8525"
SPEC = ROOT / "ERCS" / f"erc-{NUMBER}.md"
ASSETS = ROOT / "assets" / f"erc-{NUMBER}"
DISCUSSION = re.compile(r"^https://ethereum-magicians\.org/t/[^/\s]+/[0-9]+$")
PLACEHOLDER_TOPIC = "/00000"
REQUIRES = "165, 712, 1271"
SECTIONS = [
    "Abstract",
    "Motivation",
    "Specification",
    "Rationale",
    "Backwards Compatibility",
    "Test Cases",
    "Reference Implementation",
    "Security Considerations",
    "Copyright",
]
KEYWORDS = re.compile(r"\b(MUST|SHALL|SHOULD|REQUIRED|RECOMMENDED|OPTIONAL|MAY)\b")
SCHEMA_OF = [
    ("profile*.json", "profile"),
    ("key-context.json", "key-context"),
    ("key-material-*.json", "key-material"),
    ("key-access-*.json", "key-access"),
    ("scope.json", "scope"),
    ("policy.json", "policy"),
    ("programs/*.json", "program"),
    ("views/*.json", "view-output"),
    ("conformance.json", "conformance"),
]

problems = []
notices = []


def problem(message):
    problems.append(message)


def preamble(text):
    match = re.match(r"---\n(.*?)\n---\n", text, re.S)
    if not match:
        problem("the specification has no preamble")
        return {}
    fields = {}
    for line in match.group(1).splitlines():
        key, _, value = line.partition(":")
        fields[key.strip()] = value.strip()
    return fields


def check_preamble(text):
    fields = preamble(text)
    order = ["eip", "title", "description", "author", "discussions-to", "status", "type", "category", "created", "requires"]
    if list(fields) != order:
        problem(f"preamble headers are {list(fields)}, expected {order}")
    if fields.get("eip") != NUMBER:
        problem(f"the preamble does not carry the number {NUMBER}")
    if len(fields.get("title", "")) > 44:
        problem("title is longer than 44 characters")
    description = fields.get("description", "")
    if len(description) > 140:
        problem(f"description is {len(description)} characters, longer than 140")
    if ":" in description:
        problem("description contains a colon")
    if re.search(r"standar\w*", description + fields.get("title", ""), re.I):
        problem("title or description contains the word standard")
    discussion = fields.get("discussions-to", "")
    if not DISCUSSION.match(discussion):
        problem("discussions-to is not an ethereum-magicians.org topic link")
    elif discussion.endswith(PLACEHOLDER_TOPIC):
        notices.append("discussions-to is still the placeholder: replace it with the link of the topic before filing")
    if fields.get("author") != "Gary Yang (@garyyang-finchip)":
        problem("the author line changed")
    if fields.get("requires") != REQUIRES:
        problem(f"requires is {fields.get('requires')}, expected {REQUIRES}")
    return fields


def check_sections(text):
    found = re.findall(r"^## (.+)$", text, re.M)
    if found != SECTIONS:
        problem(f"sections are {found}, expected {SECTIONS}")
    security = text.split("## Security Considerations", 1)[-1].split("## Copyright", 1)[0]
    used = sorted(set(KEYWORDS.findall(security)))
    if used:
        problem(f"Security Considerations uses requirement keywords: {', '.join(used)}")


def interface_body(path):
    """The file without licence line, pragma and imports, as the specification quotes it."""
    kept, in_import = [], False
    for line in path.read_text().splitlines():
        if line.startswith("// SPDX") or line.startswith("pragma "):
            continue
        if in_import or line.startswith("import"):
            in_import = not line.rstrip().endswith(";")
            continue
        kept.append(line)
    return "\n".join(kept).strip("\n")


def check_interfaces(text):
    blocks = re.findall(r"```solidity\n(.*?)\n```", text, re.S)
    files = sorted((ASSETS / "contracts" / "interfaces").glob("*.sol"))
    for path in files:
        if interface_body(path) not in blocks:
            problem(f"{path.name}: the specification does not quote this file as it is")
    if len(blocks) != len(files):
        problem(f"the specification has {len(blocks)} Solidity blocks for {len(files)} interface files")


def check_values(text):
    prose = re.sub(r"```solidity\n.*?\n```", "", text, flags=re.S)
    constants = json.loads((ASSETS / "vectors" / "constants.json").read_text())
    vectors = "\n".join(p.read_text() for p in sorted((ASSETS / "vectors").glob("*.json"))).lower()
    quoted = set(re.findall(r"0x[0-9a-fA-F]{64}\b|0x[0-9a-fA-F]{40}\b|0x[0-9a-fA-F]{8}\b", prose))
    for value in sorted(quoted):
        if value.lower() not in vectors:
            problem(f"{value} is quoted in the specification and is in no vector file")
    if len(quoted) < 50:
        problem("fewer quoted values than expected; the check may have stopped matching")

    table = dict(re.findall(r"^\| `(fheif\.[a-z0-9.-]+)` \| `(0x[0-9a-f]{64})` \|$", prose, re.M))
    if table != constants["identifiers"]:
        missing = sorted(set(constants["identifiers"]) ^ set(table))
        problem(f"the table of well-known identifiers differs from the vectors: {missing or 'values differ'}")
    for name in ("OperationRequest", "DisclosureRequest"):
        if constants["typeStrings"][name] not in prose:
            problem(f"the type string of {name} in the specification differs from the vectors")
    for source in (ASSETS / "contracts").rglob("*.sol"):
        code = source.read_text()
        for name in re.findall(r'keccak256\("(fheif\.[a-z0-9.-]+)"\)', code):
            if name not in constants["identifiers"]:
                problem(f"{source.name} uses the identifier {name}, which the vectors do not list")


def check_documents():
    try:
        import jsonschema
    except ImportError:
        notices.append("jsonschema is not installed: the example documents were not validated against their schemas")
        return
    examples = ASSETS / "examples" / "matching"
    covered = set()
    for pattern, name in SCHEMA_OF:
        schema = json.loads((ASSETS / "schemas" / f"fheif-{name}.schema.json").read_text())
        jsonschema.Draft202012Validator.check_schema(schema)
        matched = sorted(examples.glob(pattern))
        if not matched:
            problem(f"no example document for the schema {name}")
        for path in matched:
            covered.add(path)
            for error in jsonschema.Draft202012Validator(schema).iter_errors(json.loads(path.read_text())):
                problem(f"{path.relative_to(ASSETS)}: {error.message[:120]}")
    for path in sorted(examples.rglob("*.json")):
        if path not in covered:
            problem(f"{path.relative_to(ASSETS)} is validated by no schema")


def check_links(text):
    linked = set(re.findall(rf"\]\(\.\./assets/eip-{NUMBER}/([^)]+)\)", text))
    present = {p.relative_to(ASSETS).as_posix() for p in ASSETS.rglob("*") if p.is_file()}
    for missing in sorted(linked - present):
        problem(f"link to assets/{missing} does not resolve")
    for orphan in sorted(present - linked):
        problem(f"assets/{orphan} is not linked from the specification")
    for target in re.findall(r"\]\(([^)]+)\)", text):
        if target.startswith(f"../assets/eip-{NUMBER}/") or target == "../LICENSE.md":
            continue
        if re.fullmatch(r"\./eip-[0-9]+\.md", target) or target.startswith("https://www.rfc-editor.org/rfc/"):
            continue
        problem(f"link target {target} is not one the ERCs repository accepts")


def code_spans(body):
    """Inline code spans outside fenced blocks."""
    fenced = False
    for line in body.splitlines():
        if line.startswith("```"):
            fenced = not fenced
            continue
        if not fenced:
            yield from line.split("`")[1::2]


def check_validator_forms(text, fields):
    """Forms the ERCs validator rejects and that are easy to write by accident."""
    body = text.split("---\n", 2)[2]
    for span in code_spans(body):
        if re.search(r"\b(?:eip|erc)-[0-9]+", span, re.I):
            problem(f"proposal number inside a code span: {span}")
    for match in re.finditer(r"(?i)\b(?:eip|erc)[ ]*[0-9]+", body):
        problem(f"proposal reference not of the form ERC-N: {match.group(0)}")
    mentioned = set(re.findall(r"\b((?:ERC|EIP)-[0-9]+)\b", body))
    for name in sorted(mentioned):
        number = name.split("-")[1]
        link = body.find(f"[{name}](./eip-{number}.md)")
        if link < 0:
            problem(f"{name} is mentioned and never linked")
        elif link != re.search(rf"\b{name}\b", body).start() - 1:
            problem(f"the first mention of {name} is not the linked one")
    numbers = {name.split("-")[1] for name in mentioned}
    for number in re.findall(r"[0-9]+", fields.get("requires", "")):
        if number not in numbers:
            problem(f"requires lists {number}, which the text never mentions")
    if re.search("[\u2018\u2019\u201c\u201d]", text):
        problem("smart quotes")


def check_plain(path, data):
    if not data:
        problem(f"{path} is empty")
    try:
        data.decode("ascii")
    except UnicodeDecodeError as error:
        problem(f"{path} is not plain ASCII (byte {error.start})")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", default=str(ROOT / "ercs-pr-package"), help="output directory")
    parser.add_argument("--check", action="store_true", help="check only")
    parser.add_argument("--discussions-to", default=None, help="link of the discussion topic")
    args = parser.parse_args()

    text = SPEC.read_text()
    if args.discussions_to:
        if not DISCUSSION.match(args.discussions_to) or args.discussions_to.endswith(PLACEHOLDER_TOPIC):
            sys.exit("the link has to read https://ethereum-magicians.org/t/<name of the topic>/<its number>")
        text, count = re.subn(r"(?m)^discussions-to: .*$", "discussions-to: " + args.discussions_to, text, count=1)
        if count != 1:
            sys.exit("the specification has no discussions-to line")
        SPEC.write_text(text)
    fields = check_preamble(text)
    check_sections(text)
    check_interfaces(text)
    check_values(text)
    check_documents()
    check_links(text)
    check_validator_forms(text, fields)

    sources = {SPEC: pathlib.Path("ERCS") / SPEC.name}
    for path in sorted(ASSETS.rglob("*")):
        if path.is_file():
            sources[path] = pathlib.Path("assets") / ASSETS.name / path.relative_to(ASSETS)
    for path in sources:
        check_plain(path.relative_to(ROOT), path.read_bytes())

    if problems:
        for message in problems:
            print("FAIL " + message)
        sys.exit(f"{len(problems)} problem(s); nothing was written")
    print(f"checks passed: {len(sources)} files, number {fields['eip']}, title \"{fields['title']}\", requires {fields['requires']}")
    for message in notices:
        print("NOTE " + message)
    if args.check:
        return

    out = pathlib.Path(args.out)
    if out.exists():
        shutil.rmtree(out)
    for source, relative in sources.items():
        data = source.read_bytes()
        target = out / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        if target.read_bytes() != data:
            sys.exit(f"{relative} was not written correctly")
        print(f"{hashlib.sha256(data).hexdigest()[:16]}  {len(data):>7}  {relative.as_posix()}")
    print(f"wrote {len(sources)} files to {out.relative_to(ROOT) if out.is_relative_to(ROOT) else out}")
    print(f"discussions-to {fields['discussions-to']}")


if __name__ == "__main__":
    main()
