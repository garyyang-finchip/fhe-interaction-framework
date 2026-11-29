# Filing with the ERCs repository

The specification is filed with `ethereum/ERCs` as a new draft. It was filed with the placeholder number 9999; an editor assigned the number 8525 on 2026-11-29.

| | |
| --- | --- |
| Number | 8525, assigned on 2026-11-29 in a review conversation on the specification file |
| Title | FHE Interaction Framework |
| Short name | FHE-IF |
| Requires | 165, 712, 1271 |
| Discussion | [Ethereum Magicians, topic 30542](https://ethereum-magicians.org/t/erc-8525-fhe-interaction-framework-fhe-if/30542), opened on 2026-11-28, renamed `ERC-8525: FHE Interaction Framework (FHE-IF)` on 2026-11-29 |
| Pull request | [ethereum/ERCs#2239](https://github.com/ethereum/ERCs/pull/2239), `Add ERC: FHE Interaction Framework`, opened on 2026-11-28 from the branch `add-erc-fhe-interaction` of the fork `garyyang-finchip/ERCs` |

## What is filed

`python3 scripts/make-filing-package.py` checks the specification against the files it quotes and writes the package to `ercs-pr-package/`. That directory is generated and is not kept in this repository.

| Path in the ERCs repository | Content | Files |
| --- | --- | --- |
| `ERCS/erc-8525.md` | The specification | 1 |
| `assets/erc-8525/contracts/` | Reference implementation: `FHEIFRegistry.sol`, `FHEIFLedger.sol` | 2 |
| `assets/erc-8525/contracts/interfaces/` | Types and the three interfaces | 4 |
| `assets/erc-8525/contracts/modules/` | The example authorizer | 1 |
| `assets/erc-8525/schemas/` | JSON Schemas of the documents | 9 |
| `assets/erc-8525/examples/matching/` | Documents of the matching case, with its programs and view outputs | 19 |
| `assets/erc-8525/vectors/` | Test vectors | 3 |

Thirty-nine files, about 380 kB. Tests, the backend, scripts and tools stay in this repository and are not filed.

The script refuses to write the package when the preamble breaks a limit the ERCs repository enforces, when an interface quoted in the specification differs from its file, when the table of identifiers or a type string differs from the vectors, when a quoted identifier, hash or address is in no vector file, when an example document is not valid under its schema, when an asset is not linked or a link does not resolve, when the text has a form the ERCs validator rejects, or when a file is empty or not plain ASCII.

In the text of the specification, links to assets are written `../assets/eip-8525/...` although the directory is `assets/erc-8525/`: the site of the ERCs repository is built with that name.

The specification passes the ERCs validator (eipw with the configuration of the ERCs repository), the Markdown linter and the spell checker locally. The link checkers need the pull request itself.

## Order of steps

These are the steps by which the proposal was filed, with the placeholder number it carried then. Steps 1 to 7 were carried out on 2026-11-28. The link of the topic was put on the `discussions-to` line, in this repository and in the branch, and into the description of the pull request, after the pull request was opened; the pull request link was then added to the first post of the topic.

1. **Repository.** Create `github.com/garyyang-finchip/fhe-interaction-framework` and upload this package. It has no dotfiles in subdirectories; the one dotfile is `.gitignore` at the root. Shell and Python scripts are run as `bash scripts/<name>.sh` and `python3 <path>.py`, so they need no executable bit.
2. **Discussion topic.** Open the topic on Ethereum Magicians in the category ERCs with the title and text of [magicians-post.md](magicians-post.md).
3. **Discussion link.** Until the topic exists, the `discussions-to` line of the specification ends in the placeholder `/00000`. `python3 scripts/make-filing-package.py --discussions-to <link of the topic>` puts the link on that line of `ERCS/erc-9999.md` in this repository and writes the package with it. Replacing `00000` on that line by hand, in the repository and in the branch, gives the same result.
4. **Branch, from upstream.** The branch is cut from `ethereum/ERCs` `master`, not from the `master` of the fork, and the fork's `master` is left as it is:
    1. Open `https://github.com/ethereum/ERCs/tree/master/ERCS`, choose Add file, Create new file.
    2. Name the file `erc-9999.md` (the path shown has to read `ERCs/ERCS/erc-9999.md`) and paste the content of `ercs-pr-package/ERCS/erc-9999.md`.
    3. Choose Commit changes, then Propose changes, with the message `Add ERC: FHE Interaction Framework`. GitHub creates a branch `patch-<n>` in the fork from the upstream `master`. Do not open the pull request yet.
    4. In the fork, rename that branch to `add-erc-fhe-interaction`.
5. **Upload the assets.** In that branch of the fork choose Add file, Upload files, and drop the folder `assets` from `ercs-pr-package/`. Commit to the branch with the message `Add ERC: FHE Interaction Framework`.
6. **Check the branch.** `https://github.com/ethereum/ERCs/compare/master...garyyang-finchip:ERCs:add-erc-fhe-interaction` has to show 39 changed files, all of them `ERCS/erc-9999.md` or under `assets/erc-9999/`.
7. **Pull request.** Open a pull request from the branch to `ethereum/ERCs` `master`.

    Title:

    ```text
    Add ERC: FHE Interaction Framework
    ```

    Description:

    ```text
    Adds a draft ERC, FHE Interaction Framework (FHE-IF): scopes, key contexts,
    disclosure views and records for interactions computed on fully
    homomorphically encrypted objects, independent of the encryption scheme.

    - Specification: ERCS/erc-9999.md (placeholder number)
    - Assets: interfaces and reference implementation, an example authorizer,
      JSON Schemas of the documents, example documents and test vectors
    - Discussion: <link of the topic>
    - Reference repository with tests and an example backend:
      https://github.com/garyyang-finchip/fhe-interaction-framework
    ```

8. **Checks.** The pull request runs the ERCs validator, the Markdown linter, the spell checker and the link checkers.
9. **After the pull request exists.** Add its link to the first post of the discussion topic, to the README and to [magicians-post.md](magicians-post.md).

## When the number is assigned

An editor assigns the number in a review conversation on the specification file. The number 8525 was assigned on 2026-11-29. Revision 0.1.3 of this repository renumbered the files (`ERCS/erc-8525.md`, `assets/erc-8525/`, `eip: 8525`, every link and path that carried 9999), and the package is written from it.

In the branch, the numbered files replace the placeholder files in three commits, in this order, so that the branch never holds both sets:

1. Open the folder `assets/erc-9999`, choose Delete directory and commit to the branch.
2. Open `ERCS/erc-9999.md`, choose Delete file and commit to the branch.
3. At the root of the branch choose Add file, Upload files, and drop the two folders `ERCS` and `assets` of the new package together. Commit to the branch.
4. Check the compare page: 39 changed files, all of them `ERCS/erc-8525.md` or under `assets/erc-8525/`, none with 9999 in its path.
5. Replace the placeholder path in the description of the pull request with `ERCS/erc-8525.md`, and rename the discussion topic to `ERC-8525: FHE Interaction Framework (FHE-IF)`.
6. When the checks are green, answer inside the editor's review conversation and resolve it.

The branch keeps its name while the pull request is open: renaming the head branch of an open pull request closes it.

## After the merge

The specification is then a Draft in the ERCs repository. Later changes are filed as pull requests titled `Update ERC-8525: <what changes>` from a new branch of the same fork, cut from the upstream `master` the same way, with the files of a freshly written package.
