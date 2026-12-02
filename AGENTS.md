# security_compliance

POSIX hardening for CUI systems. Target: **Rocky Linux 9** (RHEL 9 is not supported until a RHEL host proves it; ODP-REVIEW I3).

The tool is `nist_sp_800_171r3/rl9-171/`. Work from there unless you are
deliberately reading history.

## Trees

| Path | Status | Treat as |
| --- | --- | --- |
| `nist_sp_800_171r3/rl9-171/` | **the tool** | Catalog extracted from the publication PDF, two Ansible roles (`nist_800_171` over `cui_hosts`, `nist_log_collector` over `log_hosts`), independent assessor, reference VM build, and `tools/inventory.py`, which owns `inventory/hosts.yml`. |

Superseded trees (`r3/`, `os/`, `stig/`) were removed once their reconciliation
had served its purpose, and the orphaned `web/` nginx snippet went the same way
(DEFECTS.md 4.5). They remain in git history if ever needed.

## Source of truth

- **Requirements**: `rl9-171/catalog/requirements.json` — *generated*, never
  hand-edited. `./nist make catalog` re-extracts it from
  `rl9-171/NIST.SP.800-171r3.pdf`; `./nist make catalog-check` proves it still
  reproduces byte for byte. `./nist make validate` reads the tracked copy and never
  rebuilds it.
- **Mapping and policy**: `rl9-171/catalog/overlay-rocky9.yml` — what Rocky 9
  enforces for each requirement, what it cannot, and the ODP values. This is
  the file to edit.
- ODPs live in two blocks of the overlay and nowhere else.
  `odp:` (32) are values the host enforces: the role applies them and the checks
  assert them via `{odp.name}`, so they cannot drift. Never hardcode one in a
  task or a check; `./nist make validate` fails on a machine ODP no check asserts.
  `odp_organizational:` (62, across 49 requirements) are the assignments no host
  setting can satisfy. Nothing substitutes them and no check asserts them; they
  render into `/etc/nist-800-171/organizational-requirements.md`. Each is keyed
  to the requirement that asks for the parameter. Every value was reviewed and
  accepted by the owner on 2026-09-18 (`rl9-171/docs/ODP-REVIEW.md`).
- `./nist make validate` must pass: it confirms the catalog, the overlay and the
  checks all agree. Run it after editing any of the three.

## Hard rules

- Do not invent NIST requirements. IDs, titles and statements come from
  SP 800-171r3 (May 2024) via the extractor. If the wording is in doubt, the
  PDF settles it and the answer goes into the extractor, not into a task file.
- A requirement classed `partial` must never report PASS — only MANUAL. A
  green report must not imply the system is authorized. 28 requirements are
  purely organizational; the assessor reports them `NOT_APPLICABLE(host)`.
  A `technical` entry may not carry a `residual` and every machine ODP must
  be asserted by a check; `./nist make validate` enforces both.
- Verification reads **effective** state, not the file the role wrote:
  `sshd -T` over `sshd_config`, `sysctl -n` over `/etc/sysctl.d/`,
  `auditctl -l` over `rules.d`, `systemctl is-enabled` over unit files. Every
  check declares exactly one assertion and reports expected next to observed.
- `./nist apply` changes the target. Only run it against a host you intend to
  harden or a throwaway Rocky 9 VM. Never against the machine you write on.
  `./nist apply --check --diff` is the dry run; `./nist verify` is read-only.
- Never commit key material (`.secrets/`), live inventories, ISOs, qcow2
  images, or generated reports. The repo's history is clean of all of these —
  keep it that way.
- Git author is the repository owner's GitHub identity,
  `Jason Willson <jason.willson@gmail.com>`, on every commit. Do not invent
  `@users.noreply.github.com` addresses or use any other address.
- `roles/nist_800_171/tasks/main.yml` uses `import_tasks`, never
  `include_tasks`. An include is resolved at run time, so the tag filter sees
  only the family tag on the include statement and `--tags 03.05.07` silently
  runs nothing at all. An import is resolved at parse time, so each task's own
  requirement tag is selectable.
- A role that opens a listening port declares it in
  `{{ nist_conf_dir }}/authorized-ports.d/<NN>-<role>`. The port checks read
  that directory rather than hardcoding a port, so 6514 is authorized on a
  collector and still a finding on a plain CUI host, and a port nothing
  declares is closed on apply. A line `PORT` authorizes it on any address;
  `PORT loopback` only on 127.0.0.1 and ::1, and never in the firewall (a
  service no other host can reach, such as Wazuh's on a standalone host,
  TASKS W1). Widening a check to go green is the wrong fix.
- Python 3, stdlib first. Ansible tasks use FQCN (`ansible.builtin.*`,
  `ansible.posix.*`, `community.general.*`) and carry their requirement ID as
  a tag.

## Doctrine

Set by the owner on 2026-09-25. Both exist so that nothing the project knows
lives only in one session's scrollback or one agent's memory.

- **Script everything run against a host.** Building or changing a lab guest,
  a probe that gathers evidence for a finding, a comparison between two
  versions of the assessor: each is a committed script (lab builds in
  `rl9-171/vm/`, installing a machine - the kickstart, its renderer, the
  bare-metal ISO - in `rl9-171/install/`, probes and comparisons in
  `rl9-171/tools/`), run from the repo. An exploratory one-off is allowed only as the first draft of the
  script it becomes. Secrets never go in a script; it reads them from the
  environment or the lab directory. Re-running it must reproduce the result.
- **Keep documentation fresh, in the repo.** A fact learned while working —
  how the lab is built, why a check was changed, what a host showed — goes
  into the file that owns it (README, RUNBOOK, TASKS, DEFECTS, a script's
  header) in the same change that relies on it. Memory and chat are not
  documentation; a doc that disagrees with the code is a defect.

Operator procedure, including recovery paths, is
`nist_sp_800_171r3/rl9-171/docs/RUNBOOK.md`.

`TASKS.md` at the repo root holds only open work. The closed phases and the
defect record are `rl9-171/docs/DEFECTS.md`, cited by phase number (1b.4,
2b.8, 3.2, 4.4); the ODP decisions are `rl9-171/docs/ODP-REVIEW.md`. When a
comment or rationale cites a phase number, it cites the file that still holds
it — do not point those back at `TASKS.md`.

## First commands

```bash
cd nist_sp_800_171r3/rl9-171
./nist make validate                    # catalog <-> overlay <-> checks agree
./nist make test                        # unit tests: assessor and validator
./nist make catalog-check               # catalog still reproduces from the PDF
./nist make help                        # the whole pipeline

./nist apply --check --diff        # dry run against inventory/hosts.yml
./nist verify --failed-only        # assess, show deviations only
```

The tool runs only in its control-plane container: every entry point enters
it by itself (`lib/container.sh`), and the host needs podman or docker and,
for the lab, the hypervisor - nothing else (owner decision 2026-10-07, TASKS
C). Never add a host-side tool or a `sudo` to a workstation script; libvirt
is reached through its socket. Three commands ask for sudo, each the owner's
decision: `sudo ./nist diagnose`, `sudo ./nist vm-logs NAME` (read-only), and
`sudo vm/host-swtpm.sh fix`, which makes the TPM emulator's CA directory
follow the user libvirt runs it as (2026-11-17).

Hardening an existing host needs neither the VM targets nor `.secrets/`. Its
secrets - the admin password, the GRUB password (03.10.07), the LUKS
passphrase (03.08.09) - live in the inventory's ansible-vault file
(`tools/vault.sh`), asked for without echo; never tell an operator to export
a password. An unset LUKS passphrase skips the control with a warning and a
reported deviation; the run does not abort. `./nist apply --check --diff` completes on a host that has
never been applied: a task that needs a package or unit an earlier task
provides is skipped in check mode only while that prerequisite is outstanding
(the idiom is explained at the top of `roles/nist_800_171/tasks/main.yml`).

```bash
./nist inventory add HOST --ip ADDRESS --user ADMIN --connection byo \
    --host-key SHA256:...    # at its console: ssh-keygen -lf /etc/ssh/ssh_host_rsa_key.pub
./nist vault                                     # its secrets, encrypted
./nist apply --check --diff && ./nist apply && ./nist verify
```

One inventory per lab, chosen by the lab's own tools: `make` and
`vm/build-vm.sh` use `inventory/kickstart.yml`; `./nist apply`, `./nist verify`
and the BYO lab use `inventory/hosts.yml`; `NIST_INVENTORY` overrides. Do not
make the operator export it. `lib/inventory-env.sh` refuses an inventory that
mixes kickstart-lab hosts (`.secrets/` key) with hosts you brought — each needs
its own second SSH factor, and the wrong one is a faillock strike
(`rl9-171/docs/LAB.md`, *Two labs on one workstation*).

On a hypervisor that carries other people's guests the lab is given a
namespace - `namespace = sc` in an untracked `lab.conf` beside `./nist` - and
then everything it has in libvirt carries it (`sc-rl9-cui-01`, the network
`sc-lab`, the pool `sc`) and its tools touch nothing else
(`rl9-171/docs/LAB.md`, *A shared hypervisor*). A lab script never names a
network, a pool or a guest prefix itself: it takes `LAB_NET`, `LAB_POOL` and
`LAB_PREFIX` from `lib/lab-env.sh`.

`site.yml` has two plays: the overlay over `cui_hosts`, then
`nist_log_collector` over `log_hosts`. `./nist inventory show` lists the
hosts and where each forwards its records.
