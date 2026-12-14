# sUIte upload security

Status (2026-12-14, sUIte 0.6.0): this is the foundation only. Nothing is deployed and nothing talks to a network. The folder holds:

| Path | What it is |
|---|---|
| `upload/docs/upload_security.md` | This design. |
| `upload/policy/make_policy.py` | Generates the allowlist policy from the designer's own data. |
| `upload/policy/suidoc_policy.json` | The generated policy (versioned by a content hash). |
| `upload/src/lib/` | The C++17 library: validator, canonicaliser, zip/inflate, PNG, Lua scanner, SHA-512, Ed25519, manifests, install identity. No dependencies. |
| `upload/src/suivalidate.cpp` | `suivalidate <input> --policy <file> --out <canonical> --log <audit.jsonl>` |
| `upload/src/suisign.cpp` | `suisign selftest / keygen / manifest / sign / verify / identity / request` |
| `upload/tests/make_corpus.py` | Writes the adversarial test corpus (about 100 cases). |
| `upload/tests/suitest.cpp` | The test runner: crypto vectors, corpus, store UIs, release signing, identity, fuzzing. |

The goal is an upload system for sharing UIs, UI packs and widgets (CurseForge-style) that **blocks payloads automatically**, so people only look at the small share of uploads that need it. It should be quick, but safety comes first: waiting a minute is fine.

Ground rule: **every file is hostile**, including files from trusted accounts. Accounts get stolen, and trusted people make mistakes.

---

## 1. What an upload is

sUIte uploads carry **design data, never programs**:

- **`.suiDoc`**: the designer's binary project file. It holds the shapes, the Frames/Layers tree and text properties. See `docs/props_v6.md` and `presets/tools/suidoc.py`. The validator reads formats 4 to 8. Format 8 (sUIte 0.6) lets parents nest: group parents have type `Group` and `pack.kind`.
- **A pack zip**: the folder that Share writes. It holds `design.suiDoc` (required), `thumbnail.png` and `info.txt`, plus up to 8 more `*.suiDoc` files.

The addon's Lua, the SVG parts and `layout.lua` are **not** uploaded. The exporter writes them on the user's own PC from the `.suiDoc`. So a pack never needs `.lua`, `.svg`, `.ttf`, `.tga`, `.dll` or nested archives, and the validator refuses all of them. This one decision removes most of the attack surface.

The one place code exists is the `code` property of Custom Element layers (`role=custom`). The addon runs it inside `AddOns/sUIte/Sandbox.lua`.

---

## 2. Threat model

### Who and what

- **Assets**:
  - the players who download designs: their WoW account, their PC, their chat (spam, phishing) and their UI (taint, lockups);
  - the designer program;
  - the store's reputation;
  - the release signing key;
  - the server.
- **Attackers**:
  - a griefer with a free account;
  - a scammer who wants clicks or gold (phishing links, fake "click here" UI);
  - a malware author looking for a parser bug or a way out of the sandbox;
  - a banned user who comes back;
  - someone who has stolen a trusted creator's account.

### sUIte-specific payload vectors and what stops them

| Vector | Example | Defence (where) |
|---|---|---|
| **Custom Lua: banned APIs** | `loadstring`, `getfenv`/`setfenv`, `debug`, `_G`, `RunScript`, `SendChatMessage`, `hooksecurefunc` | The static scan rejects these names anywhere in the code: as globals, fields and locals (`luascan.cpp`, `denied_names`). The runtime sandbox has no such names either (`Sandbox.lua`). |
| **Custom Lua: obfuscation** | `"\108oadstring"`, `"http\58//"`, `'\x68ttps://'`, `x["GetParent"]`, `_G["Send".."ChatMessage"]` | The lexer decodes every Lua 5.1 escape (`\ddd`, `\n` ...) before checking. Lua 5.2/Luau escapes (`\x`, `\u{}`, `\z`) are refused, because WoW's Lua 5.1 reads them differently than a scanner would. A string that equals a blocked name, or contains `Secure`/`Attribute`, is rejected (`CODE_DENIED_NAME_IN_STRING`). Built-up names (`"load".."string"`) can't be seen statically, so the runtime sandbox stays the backstop: such a name resolves to nothing in its environment. |
| **Custom Lua: anything outside the sandbox** | `C_Timer`, `CastSpellByName`, `CreateMacro` | **Allowlist**: every free (global) name must be in the sandbox environment. That is `SAFE_GLOBALS` and `env.*` in `Sandbox.lua`, read by `make_policy.py` (`CODE_UNKNOWN_GLOBAL`). |
| **Custom Lua: frame escapes** | `frame:GetParent()`, `:GetChildren()`, `Secure*`, `*Attribute` | Field and method denylist plus substrings (`CODE_DENIED_FIELD`). The runtime proxy blocks the same names. |
| **Bytecode** | `"\27Lua..."` chunks, a raw ESC byte | Rejected anywhere: raw, or decoded in a string (`CODE_BYTECODE`). Uploads that start with Lua or LuaJIT bytecode magic are rejected as `TYPE_FORBIDDEN`. |
| **Lockups** | `while true do end`, a 1 MB loop body | Size, line, token, nesting and long-bracket limits. `while true` / `until false` without any `break` is rejected (`CODE_ENDLESS_LOOP`). Static analysis can never prove that code ends, so the runtime budget and human review cover the rest (see 2.1). |
| **Phishing and spam through text** | `|Hurl:...|h[Click]|h`, `|T<path>|t`, web links in names, texts and `info.txt` | WoW escape sequences (`|c |r |T |t |H |h |K |A |n` ...) are refused in every user string (`SUIDOC_STRING_ESCAPE`). Web links and file paths are refused in code strings. At runtime, `Clean()` escapes text before it is shown. |
| **Spoofing** | Right-to-left override in a name (`Blade UI‮exe.txt`), zero-width characters, control characters | All control and direction characters are refused (`SUIDOC_STRING_CHARS`). Lone UTF-16 surrogates are refused (`SUIDOC_STRING_ENCODING`). |
| **Hooking arbitrary Blizzard frames** | `skin.frame = ChatFrame1EditBox` or `StaticPopup1`, to cover or fake a dialog | `skin.frame` may only name the frames the designer's own dropdown offers (`framelist`). |
| **Unknown or future fields** | A prop the addon might act on later; `evil.key` | Strict allowlist of keys, their scope (parent, visual or action layer) and their values: enums, number ranges, colours, id lists, templates whose `{tokens}` must be in `text_sources.txt` (`SUIDOC_PROP_*`, `SUIDOC_TEXT_TOKEN`). |
| **Hidden data** | Bytes after the document, the per-object opaque `data` blob, PNG text chunks, zip comments, gaps between zip entries, data after `IEND` | Trailing data is rejected. A non-empty object blob is rejected (`max_object_data_bytes = 0`). Zip entries must tile the file exactly. Canonicalisation drops everything that is not modelled. |
| **SVG, font and image tricks** | SVG `<script>`, external references, XXE, billion laughs; font parser exploits; PNG polyglots and decompression bombs | Packs carry **no SVG and no fonts** (refused by name *and* by magic bytes). The PNG's chunks are walked and its CRCs checked. Its image data is inflated with a hard cap to exactly the size the header implies, with valid filter bytes. It is re-written with critical chunks only. |
| **Path traversal (zip slip)** | `../../AddOns/evil.lua`, `..\x.dll`, `/etc/x`, `C:/x` | Rejected, and so are backslashes, `:` (alternate data streams), Windows device names, trailing dots or spaces, sub-folders and names that differ only in case (`ZIP_PATH_*`, `ZIP_DUPLICATE_NAME`). |
| **Symlinks** | A Unix symlink entry; a Windows reparse-point attribute | `ZIP_SYMLINK`. |
| **Zip bombs** | A high ratio (42.zip), overlapping entries (Fifield's non-recursive bomb), nested archives, a lying size | The size and ratio are checked from the directory *before* inflating. Overlaps and gaps are rejected. Nesting is limited (default depth 1, so no archive inside a pack, whatever its name). Inflate stops at the declared size (`ZIP_RATIO`, `ZIP_OVERLAP`, `ZIP_NESTED_ARCHIVE`, `ZIP_SIZE_MISMATCH`). |
| **Parser differentials** | Local header says one name or size and the central directory another; data descriptors; ZIP64; multi-disk | The local headers must agree with the central directory. ZIP64, multi-disk, encryption and methods other than stored/deflate are refused. |
| **Oversized documents** | 4 billion objects, 100k-character strings, 30 nested parents, parent cycles | Limits for every count and string. Counts are checked against the remaining bytes before anything is allocated. There are limits on depth (`max_parent_depth`) and cycles (`SUIDOC_TREE_CYCLE`). |
| **Parser crashes** in the designer (`Document.cpp`) and the exporter (`SuiDoc.cpp`) | A malformed `.suiDoc` that crashes or corrupts the designer | The validator is bounds-checked and fuzzed. Only its **canonical re-serialisation** is published, so the designer only ever opens files written by a known-good writer from a checked model. |
| **Tampering in transit or on the server** | A swapped download, a compromised CDN | Signed manifests (Ed25519) with a SHA-512 per file. The designer pins the public key (section 6). |

### 2.1 What the static checks cannot stop, and the recommended sandbox hardening

Static checks of Lua stop the obvious and the obfuscated-but-visible. Names built at run time and logic that only misbehaves in certain situations can't be seen. That is why the addon's sandbox stays in place, and why code-bearing uploads get a human look (section 4). Things noticed in `Sandbox.lua` while writing this, for the ADDON-CORE owner:

- **The string metatable is shared.** `("x"):rep(1e9)` reaches the real `string.rep` through the metatable, so the size-checked `env.string.rep` is bypassed (a memory spike or freeze). The same path reaches `string.dump` if the client has it. The validator rejects `dump` as a field. A Lua sandbox can't replace the shared metatable for one environment, so the robust fix is the runtime budget below plus review.
- **A first-run endless loop freezes the game.** Suggestion: don't run custom code from downloaded designs until the user switches it on for that design ("This design contains custom code from <author>. Run it?"). Off by default for designs that aren't from "verified" creators.
- Keep the scan in `Sandbox.lua` (`X.Check`) in step with `make_policy.py`. Both read the same lists today.

---

## 3. The user's ideas, evaluated honestly

### 3.1 "Re-create the project file during upload, and stop if it can't": **strongly recommended (implemented)**

This is **canonicalisation**, and it is the single most effective measure here. The validator parses the upload into a model and checks the model. It then **writes a new file from the model**, and only that new file is ever stored and published. It checks the new file again, which must give the same bytes (idempotency; the tests check this for every accepted input, including fuzzed ones).

- Anything the parser does not understand can't reach a downloader: trailing payloads, padding, odd encodings, PNG text chunks, zip extras, comments, timestamps and unknown fields.
- Downloaders' designers only parse files written by one known writer.
- If the model can't be built, the upload is refused. That is the "stop if it can't" part.

Limits: canonicalisation keeps everything the format *can* say. Hostile **meaning** survives a rewrite: allowed-looking Lua that misbehaves, offensive text, a misleading description. Those are covered by the code scan, the sandbox and review.

### 3.2 "A login that gives an upload key tied to this Designer install": **useful, as attribution and friction (stub implemented)**

Each install makes an Ed25519 keypair (`identity.cpp`): `%APPDATA%\sUIteDesigner\identity\identity.json`, with the secret wrapped by Windows DPAPI for the current user. The server registers the public key with the account at login, and every upload request is signed with it (`SignUploadRequest`; the server-side check is `VerifyUploadRequest`). This gives:

- **attribution**: every upload maps to an account *and* an install;
- **integrity**: the request (file hash, size, account) can't be altered in transit, and a nonce plus timestamp stop replays;
- **a second axis for rate limits, reputation and bans**: per account and per install.

It is **not a security boundary on its own**. The user owns the machine: they can copy, delete or regenerate the key, run a VM, or patch the program. Treat the key as a strong *signal*, never as proof.

### 3.3 "A ban locks the Designer install, not just the account": **do it on the server**

The server refuses uploads, logins and registration from a banned **account and its install keys**, and flags new accounts that appear from the same install key, IP range or payment and e-mail patterns. The designer itself should **not** lock or brick itself:

- a client-side lock is undone by deleting a folder or reinstalling;
- it punishes shared PCs and families;
- it breaks offline design work, which should always stay free.

What the client *can* honestly do is show the server's answer: "This install can't upload. Reason: ...".

### 3.4 "Store the key in several places so circumventing the ban is a hassle": **not recommended**

- Hiding copies in the registry, alternate data streams or odd folders is exactly what malware does. Antivirus heuristics may then flag the designer, which is the worst possible outcome for a tool people download.
- It annoys legitimate users: reinstalling, moving to a new PC, or cleaning up leaves "ghost" identities that are hard to reset.
- It stops nobody determined. Process Monitor shows every location within minutes.

**Better, server-side and cheap:**

1. **Reputation per account and per install key**: account age, verified e-mail, the number of accepted uploads, and past findings by severity.
2. **Rate limits**: uploads per hour and day per account, per install key and per IP. Lower limits for new accounts.
3. **A review queue for new accounts**: the first N uploads of a new account wait for a human, *only if they contain custom code* (designs without code are pure data after canonicalisation, so they can be published automatically).
4. **Hash denylist**: the SHA-512 of every rejected malicious input and of its canonical form, so re-uploads die instantly.
5. **Device attestation later, if needed**: a TPM-backed key (the Windows CNG "Microsoft Platform Crypto Provider") is the *honest* version of "tie it to the machine". It is still not proof (VMs, new hardware), but it is much harder to copy than a file.

---

## 4. The pipeline (Phase 2)

```
designer (Share)                     upload endpoint                      validation runner (isolated)             distribution (static)
-----------------                    ---------------                      ----------------------------             ---------------------
validate locally (same policy)  ->   auth (account + signed request)  ->  fetch from quarantine (read-only)    ->  publish canonical files only
sign request with install key        rate limit, size cap (8 MiB)         1 identify by magic bytes                   + manifest.json (SHA-512 each)
                                     store raw in quarantine               2 integrity: SHA-512, hash denylist        + manifest.sig (Ed25519)
                                     (private, random name, no serving)    3 structure: bounded parse                 immutable, content-addressed
                                     enqueue job                           4 policy: allowlists, limits, code scan   
                                                                           5 ClamAV on the raw input (defence in depth, intel)
                                                                           6 canonicalise; re-validate (idempotent)
                                                                           7 decide: accept / review / reject
                                                                           8 audit log line (hash-chained)
```

- **Step 0 runs in the designer.** Share runs the same validator, with the same policy file, before uploading, and shows the reasons in plain words. A legitimate user therefore almost never meets a server rejection. That is what makes "accidental or malicious" easy to tell apart (section 5).
- **Sandboxed processing**: the runner works in a throw-away container: no network (`--network none`), read-only root, non-root user, CPU, memory and time limits (for example 1 CPU, 512 MB, 60 s), seccomp default profile. The validator itself never runs, opens or renders anything from the upload. It only reads bytes.
- **Speed**: a store-size UI (about 0.5 MB, 800 tree items) takes milliseconds to validate. ClamAV and container start-up dominate, so expect 10 to 60 s from upload to decision on a CI runner. That is acceptable.
- **Decisions**:
  - **accept**: publish automatically. This applies to designs without custom code, and to code-bearing designs from established accounts.
  - **review**: accepted by the validator, but a human looks first. This applies to custom code from new or low-reputation accounts, and to the first upload of a new install key.
  - **reject**: the reason codes go to the user. The raw file stays in quarantine (for 30 days, or forever if the severity is malicious).
- **Re-validation**: when the policy changes (a new `policy_version`), a job re-validates every published artefact against the new policy. Anything that now fails is unpublished and added to the signed revocation list.

### Audit log

`suivalidate --log` appends one JSON line per decision:

- the time, tool version and policy version, and the SHA-512 of the policy file;
- the input name, uploader and input SHA-512;
- the detected type and the decision;
- the reason codes with their severity;
- the canonical SHA-512 and the elapsed time.

Each line also carries `prev_sha512`, the hash of the line before it. Deleting or editing a line breaks the chain, so the log is tamper-evident. For real immutability, store it where even the server can't rewrite it: an object store with object lock or retention (R2 or S3), or commits to a separate repository with protected history.

---

## 5. Enforcement (Phase 3)

Every reason code carries a **severity**: `format`, `policy` or `malicious`. See the table in section 9. The upload's severity is the worst one.

| Situation | How it is recognised | Action |
|---|---|---|
| Unsupported format or invalid structure | `format` (for example `SUIDOC_VERSION`, `SUIDOC_TRUNCATED`, `ZIP_CORRUPT`) | Reject. Tell the user how to fix it. No strike. |
| Outside the allowlist or limits | `policy` (for example `SUIDOC_PROP_UNKNOWN`, `CODE_UNKNOWN_GLOBAL`, `ZIP_TOO_LARGE`) | Reject. No strike the first times; repeated identical rejections hit the rate limiter. |
| Known malicious content | The hash is on the denylist, or ClamAV has a hit | Reject, keep in quarantine, open a case, and one strike. |
| Confirmed payload | `malicious` findings (traversal, symlink, bomb, bytecode, sandbox-escape names, hidden data), **confirmed by a person** | Suspend the account and install key pending review. |
| Deliberate circumvention | The same payload reworded after rejections, new accounts from a banned install key, or evasion patterns (`CODE_DENIED_NAME_IN_STRING`, escape-encoded URLs) | Permanent ban of the account, install key and linked identities. |
| Repeat violations | Strikes within 90 days | 1: warning. 2: uploads go to review for 30 days. 3: 7-day upload suspension. 4: ban. |

**Telling accidental from malicious failures:**

- The designer never writes a `malicious`-class structure: trailing data, zip traversal, duplicate props, bytecode. Designs made with the designer pass Share's local check before upload.
- A `malicious` finding in a request signed by a real install, for a file the local check would have refused, is therefore a strong signal of hand-crafting.
- Even so, **suspensions and bans need a human confirmation**. Automation only rejects, quarantines and queues.
- Keep an appeal path, and log every enforcement action in the same hash-chained way.

---

## 6. Distribution (Phase 4)

- **Separate upload and distribution.** The upload endpoint and runner never serve files. Distribution is static hosting of canonical artefacts only, with no server-side execution and no user-controlled names.
- **Read-only, content-addressed releases**: `designs/<sha512-prefix>/<name>.zip`. They are never overwritten; a new version is a new file.
- **Signed manifests**: `manifest.json` lists each file's path, size and SHA-512, plus `policy_version`. `manifest.sig` is an Ed25519 signature over its exact bytes (`suisign manifest|sign|verify`). The designer:
  - pins the release public key (ship two, so the key can be rotated);
  - verifies the signature;
  - verifies every file's size and hash;
  - refuses unlisted files before opening anything.
- **Versioned policies**: every manifest and audit line names the policy version that accepted it.
- **Revocation**: a signed `revoked.json` (hashes and reasons) that the designer fetches when browsing. Revoked designs are hidden, and if already downloaded, flagged.
- **Rollback protection**: add a monotonically increasing `sequence` to the store index manifest. The designer refuses an index older than the last one it saw.
- **The signing key** lives offline or in the CI secret store, behind a protected environment with required reviewers. It never sits in the designer, on the upload endpoint, or on a developer laptop that also browses the web.
- **Files from outside the store** (Discord, forums) bypass all of this. The designer should run the same validator when opening any `.suiDoc` that didn't come from the store, and show "This file was not checked by the sUIte store" for code-bearing files. Recommended as the first designer integration.

---

## 7. Hosting: a minimal setup for later

The upload endpoint must authenticate, rate-limit and accept files, which a static host can't do. The smallest sensible setup, all with free tiers to start:

1. **Upload endpoint**: a Cloudflare Worker (or a 5 €/month VPS). It verifies the account session and the signed request, applies rate limits (KV or Durable Objects), writes the raw upload to a **private R2 bucket** (quarantine) and triggers validation with GitHub `repository_dispatch`.
   - Workers free tier: about 100k requests a day.
   - R2: about 10 GB free storage and no egress fees.
2. **Validation runner**: **GitHub Actions on a private repository** holding this validator.
   - The job builds `suivalidate` on Linux, fetches the upload from quarantine with a short-lived token, and runs it plus ClamAV in a container with no network.
   - On accept, it signs the manifest with the release key from a *protected environment* secret and publishes.
   - Cost: private repositories get a monthly quota of free minutes (2,000 on the Free plan, more on Pro or Team). Beyond that, Linux minutes cost well under a cent each. At about 1 minute per upload that is roughly 2,000 uploads a month free. Around 100k uploads a month the cost is in the hundreds of dollars, which is the point to move to a self-hosted runner on a small VPS.
   - Queue latency is typically 10 to 60 s.
   - **Check GitHub's current pricing before relying on these numbers; it has changed several times.**
3. **Distribution**: a public R2 bucket behind a custom domain (free egress), or GitHub Releases and Pages in a public `sUIte-store` repository. Pages has a 1 GB site limit and a soft 100 GB/month bandwidth limit, fine for an index, not for heavy downloads. Releases host files up to 2 GB each.
4. **Accounts**: no custom password storage. Use e-mail magic links or OAuth (GitHub or Discord) through the Worker, and keep accounts, install keys, strikes and the hash denylist in Cloudflare D1 (SQLite, free tier) or a small Postgres.
5. **Audit log**: append to R2 with object lock (or retention), plus a daily signed digest.

### Implementation order

1. *(Done)* Validator, canonicaliser, policy generator, Lua scan, zip and PNG, Ed25519, manifests, identity stub, tests.
2. Build and run `suitest` (section 8). Add the validator to a Linux CI job with sanitizers and a libFuzzer/AFL++ harness.
3. **Designer integration**:
   - Share runs the validator locally and shows the reasons;
   - opening a `.suiDoc` from outside the store runs it too;
   - the designer verifies signed manifests before opening downloads.
4. Release key ceremony: an offline key, two pinned public keys in the designer, `suisign` in CI.
5. Static distribution (read-only store index plus signed manifests), first with presets made by the sUIte team only. No uploads yet.
6. Accounts, install-key registration, and the upload endpoint with rate limits and quarantine.
7. The CI validation runner (container, no network, ClamAV), the review queue, and the audit log.
8. Enforcement: strikes, suspension and ban tooling, appeals. Then revocation and re-validation on policy change.
9. Security testing (section 8), then open uploads to a small group, then to everyone.

---

## 8. Testing (Phase 5) and release criteria (Phase 6)

### What exists

`suitest` covers:

- the crypto: SHA-512 FIPS examples including one million `a`s, and the four RFC 8032 Ed25519 vectors;
- signature rejection cases: changed R, changed S, changed message, and S + L (malleability);
- the corpus from `make_corpus.py`: about 100 cases, each expecting a specific reason code;
- the four store UIs, alone and as packs: they must be accepted and idempotent;
- the release round trip: sign, verify, wrong key, changed file, extra file, edited manifest;
- the install identity: create, reload, sign and verify a request, tampering;
- a random-mutation fuzz loop (default 20,000 mutants), in which no exception may escape and every accepted mutant must be idempotent.

`make_corpus.py` also proves that its `.suiDoc` writer reproduces every store UI byte for byte, so the test documents are built exactly the way the designer writes them.

**Building**: the project's `AGENT.md` forbids agents from compiling or creating build scripts, so these commands are for a person or for CI (outside the repo's build folder). From `sUIteDesigner\upload` in a "x64 Native Tools" prompt:

```
cl /nologo /std:c++17 /EHsc /O2 /W4 /utf-8 src\lib\*.cpp src\suivalidate.cpp /Fe:<outdir>\suivalidate.exe bcrypt.lib crypt32.lib
cl /nologo /std:c++17 /EHsc /O2 /W4 /utf-8 src\lib\*.cpp src\suisign.cpp     /Fe:<outdir>\suisign.exe     bcrypt.lib crypt32.lib
cl /nologo /std:c++17 /EHsc /O2 /W4 /utf-8 src\lib\*.cpp tests\suitest.cpp   /Fe:<outdir>\suitest.exe     bcrypt.lib crypt32.lib
```

Linux CI (with sanitizers for the test build):

```
g++ -std=c++17 -O1 -g -fsanitize=address,undefined src/lib/*.cpp tests/suitest.cpp -o suitest
```

Zig or MinGW needs `-municode` (the tools use `wmain` on Windows for UTF-8 paths) and `-lbcrypt -lcrypt32`.

**Running**:

```
python -I policy/make_policy.py                 (after props or catalogues change; --check in CI)
python -I tests/make_corpus.py --out <dir>\corpus
suitest --policy policy/suidoc_policy.json --corpus <dir>\corpus --store ..\presets\store --out <dir> --fuzz 20000
suisign selftest
```

### Still to do before launch

- **Coverage-guided fuzzing**: AFL++ or libFuzzer on `ValidateUpload`, with ASan and UBSan, for at least 24 CPU-hours with no findings. Also fuzz the designer's own `.suiDoc` loader and the exporter's `SuiDoc.cpp`, because users will open files that never went through the store.
- **Semgrep** (C++ rules, plus secrets scanning) on every pull request.
- **ClamAV** in the runner, with fresh signatures.
- **OWASP ASVS 4.0 Level 2** for the upload endpoint and accounts (authentication, sessions, access control, file upload V12, logging V7).
- **The OWASP WSTG** test cases for the API.
- **An external penetration test** of the endpoint, the runner isolation and the designer's download path before opening uploads to the public.

### Release criteria

- Every check above passes in CI on every change.
- Fuzzing has run for its full budget with no crash.
- The pen test has no open high or critical findings.
- The signing key ceremony is done, with two pinned keys and a written rotation procedure.
- Revocation is tested end to end.
- Re-validation on policy change is tested.
- Rate limits and the review queue are live.
- Enforcement actions are logged and appealable.
- The designer verifies manifests and validates non-store files before opening them.

---

## 9. Reason codes

Severity: **F** = format, **P** = policy, **M** = malicious.

| Code | Sev | Meaning |
|---|---|---|
| `INPUT_EMPTY`, `INPUT_TOO_LARGE` | F / P | Empty upload; above `max_upload_bytes`. |
| `TYPE_UNKNOWN`, `TYPE_UNSUPPORTED`, `TYPE_FORBIDDEN` | F / P / M | Not a `.suiDoc` or zip by magic bytes. Forbidden: executables, scripts, Lua bytecode. |
| `SUIDOC_MAGIC`, `SUIDOC_VERSION`, `SUIDOC_TRUNCATED`, `SUIDOC_STRUCTURE`, `SUIDOC_ID`, `SUIDOC_TREE_REF` | F | Not readable as a supported `.suiDoc`. |
| `SUIDOC_TOO_LARGE`, `SUIDOC_LIMIT`, `SUIDOC_STRING_TOO_LONG`, `SUIDOC_NUMBER`, `SUIDOC_FLAG`, `SUIDOC_VALUE`, `SUIDOC_TREE_KIND`, `SUIDOC_TREE_DEPTH`, `SUIDOC_OBJECT_DATA` | P | Outside the limits or the format's value sets. |
| `SUIDOC_TYPE_UNKNOWN`, `SUIDOC_PROP_UNKNOWN`, `SUIDOC_PROP_SCOPE`, `SUIDOC_PROP_VALUE`, `SUIDOC_TEXT_TOKEN` | P | Outside the allowlist (frame types, props, values, text sources). |
| `SUIDOC_STRING_CHARS`, `SUIDOC_STRING_ENCODING` | P | Control or direction characters; broken UTF-16. |
| `SUIDOC_STRING_ESCAPE` | M | WoW escape sequences (links, textures) in user text. |
| `SUIDOC_TRAILING_DATA`, `SUIDOC_PROP_DUPLICATE`, `SUIDOC_TREE_CYCLE` | M | Things the designer never writes. |
| `CODE_NOT_ALLOWED`, `CODE_TOO_LONG`, `CODE_TOO_DEEP`, `CODE_LONG_BRACKET`, `CODE_STRING_TOO_LONG`, `CODE_UNKNOWN_GLOBAL`, `CODE_DENIED_TEXT`, `CODE_ENDLESS_LOOP` | P | Custom code outside the policy. |
| `CODE_SYNTAX` | F | Code that doesn't lex or balance. |
| `CODE_BYTECODE`, `CODE_CONTROL_CHAR`, `CODE_DENIED_NAME`, `CODE_DENIED_FIELD`, `CODE_DENIED_NAME_IN_STRING` | M | Sandbox-escape names, bytecode, hidden bytes. |
| `ZIP_STRUCTURE`, `ZIP_CORRUPT`, `ZIP_CRC`, `PACK_MISSING_DESIGN` | F | A broken zip or pack. |
| `ZIP_UNSUPPORTED`, `ZIP_ENCRYPTED`, `ZIP_COMMENT`, `ZIP_TOO_MANY_ENTRIES`, `ZIP_ENTRY_TOO_LARGE`, `ZIP_TOO_LARGE`, `ZIP_NESTED_ARCHIVE`, `ZIP_ENTRY_NOT_ALLOWED` | P | Outside the pack policy (`ZIP_ENTRY_NOT_ALLOWED` is M for executables). |
| `ZIP_PATH_TRAVERSAL`, `ZIP_PATH_ABSOLUTE`, `ZIP_PATH_INVALID`, `ZIP_SYMLINK`, `ZIP_DUPLICATE_NAME`, `ZIP_HEADER_MISMATCH`, `ZIP_GAP`, `ZIP_OVERLAP`, `ZIP_TRAILING_DATA`, `ZIP_RATIO`, `ZIP_SIZE_MISMATCH`, `ZIP_ENTRY_TYPE_MISMATCH` | M | Classic archive attacks. |
| `PNG_STRUCTURE`, `PNG_CRC`, `PNG_DATA` / `PNG_LIMIT`, `PNG_UNSUPPORTED` / `PNG_TRAILING_DATA` | F / P / M | A broken, oversized or polyglot thumbnail. |
| `INFO_KEY`, `INFO_TOO_LARGE`, `INFO_ENCODING` | P / F | `info.txt` outside its format. |
| `RELEASE_*` | M / F | A release folder failing signature or hash verification (`suisign verify`). |

---

## 10. The policy file

`upload/policy/suidoc_policy.json` is generated; never edit it by hand. `make_policy.py` reads:

- `objects/ui/panels/options/*.sui` (`prop`, `kind`, `options`, `catalog`, `min`/`max`/`scale`, `scope`);
- `objects/data/*.txt` (frame types including `Group`, bar and text sources, setting keys, settings sections);
- `AddOns/sUIte/Sandbox.lua` (`SAFE_GLOBALS`, `env.*`, `BLOCKED_NAMES`, `BLOCKED_METHODS`, `BLOCKED_TEXT`);
- every `.suiDoc` under `presets/`, to learn scopes and enum values that the trusted presets use. It prints them, so a person sees what was learned.

A small `HAND` table holds what no data file says: keys without an option row, value shapes such as `L,T,R,B`, and the 0.6 props `pack.kind`, `bar.color` and `collapse`, until their rows exist.

New props that come with an option row need nothing but a re-run. `--check` fails CI when the committed policy is out of date. The policy version is a hash of its content, and each audit line records it.

Switch custom code off for uploads with `"custom_code": {"allowed": false}`. The test corpus has such a case.

---

## 11. Open decisions for the project owner

1. **Hosting**: Cloudflare (Worker + R2 + D1) with GitHub Actions as the runner (recommended), or one small VPS for everything.
2. **Account system**: e-mail magic links, GitHub or Discord OAuth, or Battle.net OAuth (it proves a WoW player, but Blizzard's terms for third-party use need checking). And whether to require a verified e-mail before the first upload.
3. **Custom code in shared designs**:
   - allow it with review for new accounts (recommended);
   - allow it only from verified creators;
   - or not at all at launch (one policy switch).
4. Whether downloaded designs run custom code only after the user says yes, per design (recommended).
5. The review capacity: who reviews code-bearing uploads, and the target time.
6. Retention: quarantined rejects (30 days suggested; malicious ones kept longer for evidence) and audit logs (indefinitely, hash-chained).
7. Whether to buy a code-signing certificate for `sUIteDesigner.exe`. It is separate from the release key, and it reduces antivirus false positives and SmartScreen warnings for downloaders.
