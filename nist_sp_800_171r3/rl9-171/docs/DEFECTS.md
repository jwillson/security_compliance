# Record — what was proven, and the defects found proving it

Split out of `TASKS.md` on 2026-09-22. Every phase below is closed; the text
is the contemporaneous record, unchanged, because the defect narratives are
the evidence that the claims in the README and the RUNBOOK were earned rather
than assumed. Cited from TASKS.md by number (1b.4, 2b.8, 3.2, 4.4 ...).

The live checklist — what is still open — is `../../../TASKS.md`.

---

## Phase 1 — prove the lab end to end

- [x] **1.1 Build the log collector.** `make vm-log`
  *Why:* the single largest unproven piece. The role, the second play, the
  `--role log` path and the inventory rewiring all execute for the first time
  here.
  *Done when:* `./tools/inventory.py show` lists two hosts and the CUI host
  forwards to the collector.

- [x] **1.2 Apply to both and confirm forwarding actually works.**
  `./apply.sh && ./verify.sh --requirement 03.03.05`
  *Why:* 03.03.05c has never been verified, only deferred to MANUAL.
  *Done when:* `au-05-forward-established` and `au-05-collector-receiving`
  both report **PASS**. If either stays MANUAL the wiring is wrong, not the
  host.
  *Check by hand too:* `ls /var/log/nist-remote/*/` on the collector should
  show a directory named for the CUI host.

- [x] **1.3 Confirm the collector is itself hardened.**
  `./verify.sh --host rl9-log-01`
  *Why:* it stores other systems' audit records. If the first play did not
  cover it, it is an unhardened box holding CUI evidence.
  *Done when:* it reports the same 43 / 26 / 0 / 28 as the CUI host.

- [x] **1.4 Build a second CUI host.** `./vm/build-vm.sh --name rl9-cui-02`
      *Done.* Three hosts, one `./verify.sh` run, three report pairs, all
      **43 / 26 / 0 / 28, 327 checks, 0 failed**. `tools/inventory.py` kept
      both existing hosts and wired the new one to the collector by itself.
      Two results the two-host lab could not produce:
      * **Many-to-one forwarding works.** The collector now holds
        `/var/log/nist-remote/rl9-cui-01/` and `.../rl9-cui-02/` side by side.
      * **The build is reproducible.** A host created from scratch reaches the
        same 43/26/0/28 as one hardened over two days, in one apply plus one
        reboot.

- [x] **1.5 Read the generated organizational document on a host.**
  `sudo cat /etc/nist-800-171/organizational-requirements.md`
  *Why:* it has only been rendered in `--check`. Confirm the 43 ODP sections
  are present and the tables are not mangled.

---

---

## Phase 1b — defects Phase 1 uncovered

Found by building a second host. Each was invisible with one VM.

- [x] **1b.1 `--role log` set install memory to 2048.** virt-install silently
      raised it to its 3072 minimum and the install died at firmware: idle
      CPU, zero disk writes, silent serial console, no diagnostic. Both roles
      now install at 4096. *Fixed.*

- [x] **1b.2 `ac-01-nologin-shells` false positive.** It accepted only
      `/sbin/nologin` and `/bin/false`. `clevis` ships `/usr/sbin/nologin`,
      the same binary under the /usr merge, and was reported as a system
      account with an interactive shell. Now accepts both spellings. *Fixed.*

- [x] **1b.3 A collector's own listener was an unauthorized port.** The
      collector opens 514 for 03.03.05c, which `cm-06-no-listening-extras`,
      `sc-06-no-unexpected-ports` and `sc-06-listening-allowlist` correctly
      flagged, because their allowlist was hardcoded to 22. Fixed without
      widening the checks: each host declares its authorized ports in
      `/etc/nist-800-171/authorized-ports.d/`, written by whatever opened
      them, and the checks subtract that declaration. 514 is authorized on a
      collector and still a finding on a plain CUI host. *Fixed.*

- [x] **1b.4 `apply.sh` reported "Reboot required: False" when a reboot was
      required.** *Fixed, and tested in both directions against a
      deliberately staged host.* `augenrules` exits 0 whether it loaded the
      rules or refused them, so its exit code was never evidence. The handler
      now reads stdout: `augenrules --check` prints "Rules have changed and
      should be updated" exactly when what is on disk is not what the kernel
      enforces.
      Tempting and wrong: keying on the "immutable mode" message from
      `--load`. A settled, locked host prints that too, so it would demand a
      reboot after rewriting a file with identical content.
      *Proven:* rules genuinely pending -> `Reboot required: True`; nothing
      pending -> `False`, on the same host minutes apart.

- [x] **1b.5 Answered by 1.4: a from-scratch host genuinely passes.** The
      worry was that `rl9-cui-01` reported `loginuid_immutable 1` from stale
      running-kernel state rather than from configuration. `rl9-cui-02` was
      built, hardened and rebooted once, and passes
      `ia-01-loginuid-immutable` — so the control is real, and the reboot is
      the whole of what it needs. The 1b.4 fix also proved itself unstaged in
      the same run: of the three hosts, only the fresh one reported
      `Reboot required: True`, and the two settled hosts applied at
      `changed=0`.

- [x] **1b.6 The collector is idempotent after all — my earlier reading was
      wrong.** I recorded that `03.14.08 | Tighten permissions on existing log
      files` changed on every run. Isolating it (`--tags 03.14.08`, twice) gave
      `changed=0` both times, and a subsequent full apply of the collector gave
      `changed=0` overall. The task is correctly written: it chmods only files
      whose mode exceeds 600 and reports changed only if it acted, and it is
      `maxdepth 1`, so the `/var/log/nist-remote/` files I blamed are out of
      its scope entirely. The `changed=3` runs were a freshly rebooted host
      settling (journal directory recreated, then its files tightened). No
      defect. *Recorded here because the wrong diagnosis was committed.*

- [x] **1b.7 `--tags <requirement>` ran nothing at all.** README, RUNBOOK and
      `apply.sh`'s own header all promised that `--tags 03.05.07` applies exactly
      that requirement's tasks. `main.yml` used `include_tasks` with only the
      family tag on the include statement, so a requirement tag never reached
      the inner tasks: `--tags 03.05.01` ran **0** tasks while `--tags 03.05`
      ran 26. All 17 includes converted to `import_tasks`, which resolves at
      parse time so each task's own tag is visible to the filter. *Fixed —
      `--tags 03.05.01` now runs exactly those four tasks.* Found only
      because 1b.4 needed to trigger one requirement's tasks in isolation.

---

---

## Phase 2 — prove the portability claim

The stated goal is a single portable tool that can harden *any* Rocky 9 host.
Until Phase 2 nothing had tested that outside the kickstart VMs, and the
claim was false as shipped: eight defects (2b) separated the code from the
result below, and each was invisible on a host the kickstart had built.

- [x] **2.1 Harden a Rocky 9 host this toolkit did not build.** *Done, from
      scratch, twice.* A stock Rocky 9.8 GenericCloud image (`byo-rl9-01`:
      UEFI, one 19 GB root partition, no LVM, FIPS off, firewalld not even
      installed, sudo asks for a password) booted with cloud-init on an Ubuntu
      laptop — a second control workstation with no `.secrets/`, ansible in a
      venv, the key from `~/.ssh`, the become password from the environment.
      Deliberately nothing from `vm/build-vm.sh`.

      * `./apply.sh --check --diff` on the never-applied host: `ok=171
        changed=116 failed=0`.
      * `./apply.sh`: `ok=226 changed=149 failed=0`, `Reboot required: True`.
        The 03.04.06 mount task found none of the five kickstart volumes,
        hardened nothing by device path, wrote `unretrofittable-mounts`
        naming all five, and the play went on — the fix Opus left unverified
        is proven.
      * After the reboot FIPS is on, sshd enforces `publickey,password` and
        the operator's own askpass supplies the second factor.
      * `./verify.sh`: **34 / 30 / 5 / 28, 334 checks, 6 failed** (41 / 23
        before the 4.4 re-dispositions), all six
        the retrofit limits in 2.2.
      * `./apply.sh` after the reboot: `changed=2` - `support-status` now
        names the kernel the security updates installed, and 03.14.08
        tightened the one 0440 service-group log the old rule let through.
        The apply after that: `changed=0`; `--check --diff` on the applied
        host, before and after another reboot: `changed=0`. (Shell tasks
        such as 03.14.08 are skipped in check mode, so a real apply is what
        proves that one.)

      Eight defects stood between the shipped code and that result — see 2b.
      The first two were Opus's; the rest were invisible until the whole path
      ran, and the last two until the host was rebooted and applied again.

- [x] **2.2 Write down which requirements a retrofit cannot satisfy.**
      Exactly five requirements, six checks, on a host with a single root
      filesystem and no volume group. Both causes are install-time and the
      role records them (`unretrofittable-mounts`, and the 03.08.09 warning)
      rather than failing the run:
      * **03.04.06** `cm-06-mount-options`, `cm-06-tmp-separate` — `/home`,
        `/tmp`, `/var/tmp`, `/var/log`, `/var/log/audit` are not separate
        filesystems. A playbook cannot repartition a running system.
      * **03.01.18**, **03.08.03**, **03.08.09**, **03.13.08** — one LUKS check
        each (`ac-18-luks-root-or-data`, `mp-03-luks-present`,
        `mp-09-luks-cipher`, `sc-08-luks-encrypted`). The encrypted CUI and
        backup volumes need free space in `vg_sys`; this host has no volume
        group at all. A host with an LVM root and 3 GB free passes these on
        a retrofit, given `NIST_LUKS_PASSPHRASE`.
      Not on the list, contrary to expectation: FIPS (03.13.11) retrofits
      cleanly with one reboot. Recorded in the README next to the lab numbers.

- [x] **2.3 Confirm the non-lab connection path works.** *Proven by 2.1:* no
      `.secrets/` existed on the control workstation at any point.
      `lib/ssh-env.sh` fell through to `~/.ssh/known_hosts`, the key came from
      `~/.ssh/id_rsa` (RSA-3072, so FIPS accepts it), sudo from
      `NIST_BECOME_PASSWORD`, and after 03.05.03 the second SSH factor from an
      operator-supplied `SSH_ASKPASS`. `apply.sh` re-recorded the host key in
      `~/.ssh/known_hosts` after 03.13.10 rotated it, as designed.

---

---

## Phase 2b — defects Phase 2 uncovered

Each was invisible on a kickstart-built host. Found by running the BYO path
end to end; every fix was proven by reverting the guest to its pristine copy
and running the whole path again.

- [x] **2b.1 `site.yml` wrote into a directory only the kickstart created.**
      (Opus, proven.) The pre_task now creates `/etc/nist-800-171`.

- [x] **2b.2 03.04.06 aborted the play on a host without the LVM volumes.**
      (Opus, now proven.) Stats each device, hardens what exists, records the
      rest.

- [x] **2b.3 `--check` could not complete on a never-applied host.** The
      systemd failure Opus recorded was one of four kinds: enabling a unit
      that check mode had not written or installed; `lineinfile` against a
      package-owned file check mode had not installed (`fapolicyd.conf`,
      `firewalld.conf`, `aide.conf`); `firewall-cmd` against a daemon that was
      neither installed nor running; and a `restart fapolicyd` handler notified
      by a task that reports a change in check mode. Verified locally first:
      `copy` and `template` into a missing directory merely report a change,
      so those needed nothing. The fix is one idiom, explained at the top of
      `tasks/main.yml`: the providing task is registered and the consumer
      carries `when: not (ansible_check_mode and (nist_x | default({})) is
      changed)`, so it is skipped only in check mode and only while the
      prerequisite is outstanding. On an applied host the tasks still run in
      check mode and a disabled timer is still reported as drift — the
      `--check` on the hardened host reports `changed=0`, not "skipped".
      Widening a check or `failed_when: false` was not used.

- [x] **2b.4 The role read the lab's `.secrets/` from inside two tasks**, so a
      real apply on any host without one died at 03.10.07 (`admin_password`
      as the GRUB superuser password) and would have died at 03.08.09 on a
      host with volume-group space (`luks_passphrase`). Neither the README's
      "make secrets is a prerequisite" note nor Opus's 2.1 note knew about the
      first. Both are now role variables: `NIST_GRUB_PASSWORD` /
      `NIST_LUKS_PASSPHRASE` from the environment, `.secrets/` only as the lab
      fallback, and an explicit warning plus a reported deviation when
      neither is present. A BYO host also should not get the lab admin
      password as its bootloader password.

- [x] **2b.5 Two checks failed for reasons that were the toolkit's, not the
      host's.**
      * `cm-01-baseline-manifest` asserted `/etc/nist-800-171/build-info`,
        which only the kickstart's `%post` writes, so no retrofit host could
        ever pass 03.04.01. The role now writes it, create-only, when absent —
        and the record says `kickstart=none (retrofit ...)` rather than
        claiming an install it did not do. The overlay's 03.04.01 text says
        the same.
      * `sc-10-host-key-strength` reported the stock image's ed25519 host key
        as `unapproved:` with an empty type: under the FIPS policy this
        baseline enforces, `ssh-keygen -l` refuses to read it and sshd cannot
        load it. A kickstart host never has one (sshd-keygen skips it under
        FIPS); a host that had FIPS turned on by the role keeps the key it
        generated before. 03.05.04 now removes it and masks its generator
        alongside dsa/ecdsa, and the check's evidence names the cause
        (`unreadable-under-crypto-policy:`) instead of an empty string.

- [x] **2b.6 Not idempotent on a host hardened from stock.** The second apply
      re-set `/etc/ssh/sshd_config.d` and `/etc/fapolicyd/rules.d` to
      `0755 root:root`: the drop-in pre-creation task imposed that mode before
      the owning package was installed or upgraded later in the same run, and
      the package (`0700`, and `root:fapolicyd`) reset it. The task now ensures
      existence only; a package-created directory keeps the package's choice.
      Invisible on the lab because the kickstart installs the packages first.
      A third apply and a `--check` on the applied host both report
      `changed=0`.

- [x] **2b.7 Three more flip-flops, found by rebooting and applying again.**
      The apply straight after a reboot changed five tasks; the next one
      changed none. Each was read from evidence taken after the boot and
      before the apply:
      * `03.06.02` set `/var/log/journal` to 2750; systemd's own tmpfiles
        entry resets it to 2755 at every boot. The task now matches the
        vendor mode - the per-machine directory below is 2750 by the same
        vendor rules and the journal files are 0640, so 2750 on the top
        directory hid only the machine-id name.
      * `03.14.08` chmod-ed `/var/log/firewalld` to 0600; firewalld reopens
        it as 0640 root:root on every start (`os.fchmod` in its logger). The
        rule is now "root and nobody else": 0600, or 0640 with group root.
        The old test, numeric mode greater than 600, also let a 0440 file
        owned by a service group through; it no longer does.
      * `03.01.01` rewrote `/usr/sbin/nologin` to `/sbin/nologin` for an
        account a package created later in the same run (clevis). The task
        accepts both spellings, as the check has since 1b.2.
      * Not defects: `03.16.02 support-status` records the running kernel and
        the first apply installs a newer one, so the apply after that reboot
        changes it once. With the new 03.14.08 rule, the apply after the
        first reboot also tightened `/var/log/fapolicyd-access.log` (0440,
        service group) once; fapolicyd does not reset it, and the apply
        after a further reboot changed nothing.

- [x] **2b.8 The first failed authentication on a hardened host broke sudo
      for good.** `03.01.08` keeps the faillock tally under `/var/log/faillock`
      so a lockout survives a reboot, but the targeted policy labels that path
      `var_log_t` and pam_faillock is confined to `faillog_t`. Nothing fails
      until an unsuccessful authentication creates a tally file there; from
      then on SELinux denies every read of it, pam_faillock fails in sshd and
      sudo alike, and sudo's stack fails before it asks for a password
      (`pam_unix(sudo:auth): conversation failed`). One mistyped sudo
      password on the retrofit host made sudo unusable, with root locked and
      no lockout to wait out - recovered by reverting the guest. The lab
      never saw it because no authentication ever failed there, which is
      exactly what Phase 3.2 exists to try. The role now installs a
      `faillog_t` file context for the directory and relabels it, and a new
      check, `ac-08-faillock-dir-context`, reads the effective label so the
      assessor would have reported it. Proven from scratch: after the fix a
      deliberately wrong sudo password is recorded and the next correct one
      is accepted.

---

---

## Phase 3 — rehearse the recovery procedures

Every procedure in `docs/RUNBOOK.md#when-you-are-locked-out` was standard
practice that had **not** been tested against this baseline. Rehearsed on
the retrofit guest `byo-rl9-01`, whose serial console is driven by a script
so each rehearsal is reproducible, and whose pristine and hardened disk
copies make a failed one cheap.

- [x] **3.1 Snapshot a guest.** `virsh snapshot-create-as` refuses a UEFI
      guest with raw NVRAM ("internal snapshots ... require QCOW2 nvram
      format"). Snapshots are file copies instead: shut down, copy the qcow2
      and the NVRAM file, start; revert is the reverse. The runbook says so
      now.
- [x] **3.2 Trigger a faillock lockout** (3 bad passwords) and recover with
      `faillock --user <name> --reset` from the console. *Rehearsed.* Three
      bad SSH passwords lock the account; the correct password is then
      refused over SSH **and at the console**, because the console login
      runs the same PAM stack. With root locked (03.01.06) and one admin
      account, the runbook's "reset from the console" is impossible during
      the lockout: nobody can log in to run it. What worked was the
      alternative it also listed - the lock expired 15 minutes after the
      last failure (`unlock_time`), SSH came back, and only then could the
      tally be listed and reset from the console. The runbook now leads
      with the wait, and recommends a second, key-only administrative
      account as the break-glass path for a single-admin host.
      *Found on the way (2b.8):* before the SELinux fix, the first bad
      password did not lock anything - it broke sudo permanently.
- [x] **3.3 Back MFA out from the console** and confirm you can log in with a
      key alone, then re-apply to restore it. *Rehearsed, runbook command
      verbatim.* `sshd -T` showed `authenticationmethods publickey`, a
      key-only login succeeded, `./verify.sh --requirement 03.05.03` reported
      `ia-03-sshd-authmethods` failing, `./apply.sh --tags 03.05.03` restored
      it (`changed=2`) and key-only login was refused again. Nothing to
      correct.
- [x] **3.4 Lock yourself out with the firewall** and recover via
      `firewall-cmd --add-source`. *Rehearsed, runbook command verbatim, and
      it found a gap.* Removing ssh from the public zone locked new
      connections out (existing SSH sessions survive, which is why the
      earlier scripted run could still reach the host). The console
      `--add-source=<cidr> --zone=trusted` restored access at once. But that
      source exempts the address from the firewall entirely, it survived
      `./apply.sh --tags 03.13` (`changed=0`), and `./verify.sh --family
      03.13` reported nothing - the runbook's "verify.sh will report it" was
      false for this case. Fixed both ways: 03.13.06 now removes any source
      or interface from the trusted zone on apply, and the new check
      `sc-06-no-trusted-bypass` (334 checks) reports one that remains.
      Proven on the host: a planted permanent trusted source is flagged, the
      tagged re-apply removes it, and the check passes.
- [x] **3.5 Correct anything the runbook got wrong.** *Done.* The faillock
      row led with a console reset that cannot be run during the lockout it
      describes; it now leads with the wait and recommends a second admin
      account. The firewall row now says what the trusted zone does and how
      to undo it. Two things no row mentioned: the serial console is buried
      by `LogDenied=all` within seconds (`sudo dmesg -n 1` first), and
      `virsh snapshot-create-as` refuses UEFI guests with raw NVRAM (copy the
      disk and NVRAM instead).
- [x] **3.6 Update the runbook header.** *Done:* it now says every recovery
      procedure was rehearsed on a retrofit guest, and where the rehearsal
      changed the advice, the step says what happened.

---

---

## Phase 4 — decisions only the system owner can make

No amount of testing substitutes for these. Each is a live commitment.

- [x] **4.1 Review every ODP** in `catalog/overlay-rocky9.yml`. *Done
      2026-09-18: all 25 recommendations in `rl9-171/docs/ODP-REVIEW.md`
      accepted by the owner and applied.* The register now holds 32 machine
      and 62 organizational ODPs against all 80 decision points in the 97
      statements. What changed on the hosts: one idle value (900 s) for
      console and SSH alike; password minimum length 15 (STIG); audit
      retention measured in days (auditd keep_logs, the daily review prunes
      by age, logrotate no longer touches the audit log); the five
      continuous-monitoring schedules are machine ODPs the assessor reads
      back from the timers (five new checks); the two faillock checks assert
      what the ODPs mean. What changed on paper: every register entry that
      contradicted or understated the host now states what the host does,
      a precedence rule for STIG versus CIS versus this overlay, the medium
      patch tier restored, 15 previously unrecorded assignments and both
      nested selections recorded, and the usbguard error corrected.
      *Why:* they are defaults drawn from common DoD CUI practice, not your
      organization's values. `make validate` confirms nothing references a
      parameter that does not exist — it cannot tell you a number is wrong.
      An assessor will ask where each came from.

- [x] **4.1b ODP audit results — 26 of 76 carry a finding, 18 assignments are
      unanswered.** A full audit mapped all 76 ODPs onto the 82
      organization-defined decision points in the 97 active statements.
      Spot-verified: every claim below was confirmed directly.

      *Closed 2026-09-22.* Every finding below was resolved when the owner
      accepted `docs/ODP-REVIEW.md` on 2026-09-18 and it was applied to the
      overlay, the checks and the tasks in the same change. The review's
      sections answer this list one for one: A1/A2 the two contradictions,
      B1–B3 the three understated frequencies, C the baseline precedence and
      `password_min_length` (now 15, the STIG value), D the unrecorded
      assignments (15 added, plus both nested `[Selection:]` choices), E1/E2
      the two assertion-semantics defects, F1 the `usbguard` error, G the
      already-decided items including the removal of `patch_window_days`.
      Verified in the current overlay: `patch_window_days` and `usbguard`
      appear nowhere, `password_min_length: 15`, and the register is 32
      machine + 62 organizational ODPs with `make validate` passing. The
      list below is kept as the audit that drove the review.

      *Contradictions — the register says the opposite of what the host does:*
      * `auth_refresh` says "passwords on recovery **not calendar**" while
        `odp.password_max_age: 60` expires them every 60 days and two checks
        assert it. The SSP would state the opposite of the evidence. Pick one.
      * `session_events` says 900s idle, but SSH sessions actually drop at
        `ssh_client_alive_interval: 600`. It is also in the organizational
        block despite 03.01.11 being `technical` and machine-asserted.

      *Dead and drifting policy:*
      * `odp.patch_window_days: 30` is the **only** machine ODP no check
        references. The dnf timer is hardcoded; changing it changes nothing
        and fails nothing. 03.14.01b is a policy SLA — `patch_sla` is its
        right home.
      * Three registers understate the host: `assess_freq` 12 months /
        `audit_review_freq` 7 days / `inv_review` 30 days, against timers that
        all run **daily**. No check asserts any timer's `OnCalendar`, so the
        schedules are unparameterised, unasserted, and in three cases
        contradicted by the register the SSP cites.
      * Four `host_scope` texts cite "the ODP frequency"/"the ODP names" for
        ODPs that do not exist (03.03.01, 03.11.02, 03.14.02, and see 4.4).

      *Contractual — decided 2026-09-17:*
      * `ir_authorities` names CISA. The intended population is non-DoD CUI,
        so DFARS 252.204-7012 (DoD via DIBNet within 72 hours) does not
        apply; the ODP's rationale now says so, so a DoD contractor adopting
        the overlay knows it is the value to change.

      *Baseline coherence:*
      * `config_settings` names "DISA RHEL 9 STIG + CIS L2 + this overlay"
        with no precedence rule, so 03.04.02a's "most restrictive mode" is
        unresolved. `password_min_length: 14` is the CIS value while every
        neighbouring value is STIG — confirm the STIG minlen for your
        revision and either raise it or document the deviation.
      * `patch_sla` drops the medium tier that `remediate_sla` rates 90 days,
        while claiming "Matches 03.11.02".

      *Assertion semantics:*
      * `ac-08-faillock-unlock` asserts `>= lockout_duration_seconds`, but the
        ODP's own comment offers `0 = until admin release`. Set 0 and the
        check passes anything; leave 900 and the strictest possible host
        setting (never auto-unlock) **fails**. `ac-08-faillock-deny` likewise
        passes `deny = 0`, which disables lockout entirely.
      * `au-03-retention-capacity` asserts `n * s >= 500`, a magic constant
        unrelated to `audit_retention_days`. auditd's `ROTATE` **deletes** the
        oldest log at `num_logs`, so 90-day retention is not guaranteed by the
        settings meant to deliver it.

      *Factual:* `travel_config` and `media_types` name `usbguard`, which this
      toolkit never installs — it blacklists the `usb-storage` module.

      *Unanswered:* 18 assignments across 13 requirements have no ODP at all,
      including `03.03.04a`'s audit-failure alert window on a requirement
      marked `technical`, `03.03.01a`'s event types, and `03.04.06b`'s
      prohibited functions/ports/services list. Both nested `[Selection:]`
      choices (03.01.08b, 03.01.10a) are unrecorded.

- [x] **4.1c Add the two validator guards that would have caught most of
      this.** *Done.* Both are in `tools/validate.py` and both red-lit it
      until their defects were fixed in the same change:
      * every key in `odp:` must be referenced by at least one check.
        `patch_window_days` was the only offender and is gone: the dnf timer
        is daily whatever the value, so the window is policy, which
        `odp_organizational.patch_sla` already records; the two comments that
        cited the dead value now cite that one. 28 machine ODPs remain.
      * no `technical` entry may carry a `residual`. All six in 4.4 were
        re-dispositioned, so the guard passes.
      Longer term: give each ODP an `answers:` field naming the requirement
      *and statement letter* (`03.14.01b`), then assert every assignment is
      answered exactly once.

- [x] **4.2 Decide the ClamAV / EPEL trade-off (03.14.02 vs 03.17.03).**
      *Decided 2026-09-17: ClamAV stays off.* A third-party repository on a
      CUI host is a larger supply-chain exposure (03.17.03) than the
      signature-scanning gap it would close, and the gap is recorded rather
      than hidden: 03.14.02 is partial with EPEL named in its residual, and
      `malicious-code.conf` on the host says signature scanning is not
      installed. Reversible per host with `nist_clamav_enabled` and
      `nist_enable_epel`, which then needs its own 03.17.03 justification.

- [x] **4.3 Profile fapolicyd against a real workload.** *Decided
      2026-09-17: the shipped default stays enforcing.* A baseline that ships
      permissive would report 03.04.08 as satisfied on the strength of a log
      file. Profiling is per workload, not per toolkit: the runbook's "Other
      things that will bite you" already gives the sequence (permissive,
      collect, write rules into `/etc/fapolicyd/rules.d/`, re-enforce). On
      the BYO guest, enforcing mode has blocked nothing the toolkit itself
      runs across four applies, three reboots and the assessments.

- [x] **4.4 Six requirements report PASS while conceding they are not fully
      satisfied.** *Resolved: all six, plus 03.08.02, are `partial`.* The
      overlay now reads 37 technical, 32 partial, 28 organizational. Each
      residual names the statements the host does not cover, checked against
      the publication text, and the three false host_scope claims below are
      struck. Nothing on any host changed; what changed is that the tool no
      longer claims seven PASSes it could not back, so every assessment
      number quoted before this point is seven satisfied fewer and seven
      partial more. The record of the analysis follows.

      `03.01.05`, `03.01.10`, `03.01.12`, `03.05.05`, `03.05.12` and
      `03.07.05` are classified `technical` *and* carry a `residual` field.
      `residual` is the field that names what the organization still owes — it
      is the definition of `partial`. The assessor only downgrades `partial`
      to MANUAL, so all six print **PASS** in the current report next to prose
      conceding non-compliance. That is precisely the overstatement this
      project exists to prevent, and it is live today.

      Three were examined against the publication text, the checks and the
      implementing tasks — two of the six, plus `03.08.02`, which carries no
      `residual` but overstates in the same way. `03.01.10`, `03.01.12` and
      `03.07.05` are not yet examined. All three examined should be `partial`:
      * `03.05.05` — nothing implements statement (c), reuse prevention over a
        time period. `ia-05-no-uid-reuse` tests that no two *current* accounts
        share a UID, which is 03.05.01a restated. Statement (d)'s
        status-characteristic clause has no control either.
      * `03.05.12` — statements (a), (c), (d) uncovered; (e) enforced for
        local passwords only, not for the event triggers, SSH keys or tokens.
      * `03.08.02` — the publication defines system media as including
        **non-digital** media, which is why siblings 03.08.01/.04/.05 are
        already `organizational`. A PASS also transitively claims what
        03.04.11 explicitly disclaims. And `cuiusers`, the operative
        definition of "authorized personnel", is created empty and unmanaged.

      *Two `host_scope` claims are simply false and should be struck whatever
      is decided — both were verified as unimplemented:*
      * `03.05.12`: "the installer's root password is expired at first boot" —
        no such task exists anywhere in the role.
      * `03.05.05`: "UID reuse is blocked by retaining the account record" —
        no such mechanism; the only reuse control is password history.
      * `03.08.02`: "its parent path is not world-traversable" — asserted by
        no check.

- [x] **4.4b Make `validate.py` reject `residual` on a `technical` entry.**
      *Done with 4.1c.*

- [x] **4.5 Decide what happens to `nist_sp_800_171r3/web/`.** *Deleted
      2026-09-17.* The tool hardens hosts, not web tiers; the snippet implied
      coverage the roles and the assessor do not have. It remains in git
      history.

---

---

## Phase 5 — cleanup and housekeeping

- [x] **5.1 Rotate `.secrets/`.** *Done 2026-09-18, and it doubled as the
      kickstart-path proof of everything since Phase 2.* On the lab
      workstation: the three guests destroyed, `.secrets/` rotated, the CUI
      host and the collector rebuilt from the kickstart (21 and 20 minutes),
      `make pki`, apply, reboot, apply again. With the final overlay:
      `rl9-cui-01` **36 / 33 / 0 / 28**, `rl9-log-01` **35 / 34 / 0 / 28**,
      334 checks, 0 failed on both, TLS forwarding passing on both sides,
      `--check` at `changed=0` on both. The collector's extra partial is
      03.13.08: it forwards nowhere, so `sc-08-forward-encrypted` is MANUAL
      there - the single-node case, reported as such. The rebuild also caught
      a broken `make pki` recipe, and the forwarder did exactly what it
      should without certificates: recorded the gap and failed both
      forwarding checks rather than sending in the clear.

- [x] **5.2 Delete the `r3-hardening-middleware` branch.** Already gone: no
      such branch exists locally or on the remote (checked 2026-09-18, after
      the history rewrite that put the owner's GitHub identity on every
      commit).

- [x] **5.3 `archive/` removed.** The reconciliation had served its purpose:
      `r3/`, `os/` and `stig/` are gone, along with `tools/legacy-gap.py` and
      `docs/legacy-gap.md`, which existed only to document them. 618 MB
      reclaimed, almost all of it the gitignored `r3/lab/.state/` qcow2.
      Everything remains in git history. *Done.*

- [x] **5.4 Local build cruft pruned** with 5.3 — the cached cloud image and
      `__pycache__` directories went with the archive. *Done.*

---

---

## Phase 6b — defects found after Phase 5 closed

- [x] **6b.1 A check satisfied by absence passed when its command failed.**
      *Fixed in PR #2 (`8ebaeb3`), written by a cloud session; reviewed and
      proven against the BYO pair on 2026-09-25.* `nist-assess` ignored the
      exit status for every assertion except `expect_rc`, so `expect_empty`
      and `expect_no_match` read a command that could not run as a clean
      result: `sshd -T` refusing a broken config showed no weak ciphers,
      `dnf` unable to reach its repositories listed no advisories, and a
      stopped firewalld exposed no services. Several checks made it worse by
      ending in `grep -v ... || true`, which swallowed the inspected tool's
      status even under `pipefail`. Run against an unhardened non-EL9
      container, the old assessor reported 84 checks and three technical
      requirements PASS. That is the overstatement this project exists to
      prevent, in the assessor itself rather than in the overlay.
      The fix: an absence PASS also needs an exit status the check declares
      normal (`ok_rc`, default `[0]`, declared on the 17 checks whose clean
      result is non-zero); a missing tool (126/127, or "command not found"
      folded into stdout) is ERROR whatever its output; the `|| true`
      filters are `awk`; checks run under `LC_ALL=C` and a fixed PATH; and
      the assessor refuses to run unprivileged or off RHEL 9 unless
      `--allow-unsupported`, which marks the report and exits non-zero.
      `validate.py` now compiles every regex and parses every `expect_int`
      after ODP expansion, rejects unknown check keys, and counts a machine
      ODP as asserted only from the command or assertion of a referenced
      check. `make test` holds 41 unit tests for both.
      *Proven on hosts, which the cloud session could not do:* the risk ran
      the other way, false ERRORs on a hardened host from an absence check
      that exits non-zero when clean and lacked `ok_rc`. A static audit found
      no such check among the other 56 (`find` exits 0 on no match, `A ||
      echo X` is 0 either way, `cm-02` ends in `exit 0`). Then main's
      assessor and the PR's were run back to back against the same state of
      `byo-rl9-01` and `byo-log-01`: **0 of 334 checks and 0 of 97
      requirements differ, 0 ERROR.** Unprivileged on the Ubuntu control
      workstation it refuses with both reasons before running a check.
      *Behaviour change to expect:* `si-01-no-pending-security-updates`
      now has `ok_rc: [0]`, so a host that cannot reach its repositories
      reports ERROR daily rather than a clean zero. That is the correct
      answer, and the RUNBOOK says not to widen `ok_rc` to silence it.

*Moved from TASKS.md on 2026-09-26, when every item below had been proven on
both labs - the BYO pair and the kickstart lab built on the laptop - and the
two rehearsals it needed (GRUB edit, PCR 7 recovery) had passed. Found by the
cloud review of 2026-09-25 (6b.2-6b.6), by cycling the labs (6b.7-6b.10),
and by the first release runs (6b.11-6b.14), which the release run at
`8c332c5` then proved fixed.*

- [x] **6b.2 03.10.07: no GRUB password is ever set, and the check passes.**
      *Fixed 2026-09-25, check first.* `pe-07-grub-password` now reads what
      GRUB boots — a real `grub.pbkdf2.` hash inline in `/boot/grub2/grub.cfg`,
      or `user.cfg` holding one while `grub.cfg` sources it — and the new
      `pe-07-grub-no-staged-secret` fails on a cleartext copy. Both FAILED on
      the hardened `byo-rl9-02` before the role changed. The role now writes
      `GRUB2_PASSWORD=` to `/boot/grub2/user.cfg` as `grub2-setpassword` does,
      the password passed on stdin and never on disk; an existing hash is kept
      only if it verifies (PBKDF2-SHA512 from its own salt, which works under
      FIPS), so a changed `NIST_GRUB_PASSWORD` takes effect; the staged file
      is removed. The `/etc/default/grub` edits (which had never run), the
      separate `10_linux` task (which had run, and is not reverted on a
      host applied before) and the `update grub config` handler are gone: the
      probe shows all four BLS entries already `--unrestricted` and `grub.cfg`
      already sourcing `user.cfg`. *Proven on `byo-rl9-02`:* apply
      `changed=2` then `changed=0`; both checks PASS; a reboot counted down
      and booted by itself in 29 s (serial log). *Proven by behaviour
      2026-09-26* with `tools/rehearse-grub-edit.py`: the console catches the
      one-second menu and presses `e` — GRUB asks for a username; a wrong
      password gets "access denied"; root and the right one open the editor
      (the real `linux ($root)/vmlinuz-…` line); Escape, and the default
      entry boots unattended to a login prompt.
      *The finding as recorded:*
      Stock `grub2-tools` ships `/etc/grub.d/01_users` containing the literal
      template `password_pbkdf2 root ${GRUB2_PASSWORD}`, filled from
      `user.cfg` only when one exists. The role's guard (`pe.yml:36`) greps
      that file for `password_pbkdf2`, so it always prints "already-set" and
      writes nothing; `pe-07-grub-password` greps the same file and passes.
      *Evidence:* on the hardened guest `rpm -V grub2-tools` shows `01_users`
      unmodified and no `user.cfg` exists, so GRUB has **no password at
      all**. The kickstart defers the password to the role (see the comment
      above `bootloader` in `rl9-cui.ks.j2`), so the kickstart lab took the
      same path — inferred; that lab is on the other workstation. Also: the
      password the role meant to set is left in cleartext at
      `/root/.grub-pw` (0400).
      *Fix direction:* leave `01_users` stock and write `/boot/grub2/user.cfg`
      as `grub2-setpassword` does; delete the staged file; the check asserts
      a real `grub.pbkdf2.` hash, never the template. RHEL 9 boots BLS
      entries, which carry `grub_arg --unrestricted`, so the `10_linux` edit
      may be dead code — the test must include a reboot with no console
      input.

- [x] **6b.3 03.01.11 / 03.13.09: the SSH idle setting asserted does nothing.**
      *Closed 2026-09-25:* the owner accepted CountMax **1** (ODP-REVIEW A2a).
      The countmax checks assert `==` and FAILED on 0 first; applied,
      03.01.11 and 03.13.09 PASS with 0 failed.
      *Idle termination fixed 2026-09-25, check first; the CountMax value
      waits on the owner.* **The first fix did not work, and only the
      behaviour test showed it:** with `ChannelTimeout session=900s` set and
      `sshd -T` agreeing, `tools/ssh-idle-test.sh` held an idle session open
      for its full 1,200 s. The suspected cause — ClientAlive probes, which
      sshd sends *on* the open session channel (serverloop.c) — was refuted
      by the source: they do not touch the channel's idle clock
      (`lastused`, reset only by stream reads/writes in channels.c). The
      real cause: when a session starts a shell, a command or sftp, sshd
      relabels its channel `session:shell` / `session:command` /
      `session:subsystem:*` and looks the timeout up again under that name
      with `match_pattern` (`channel_set_xtype`), so a bare `session` never
      applies to a running session — the installed man page's description
      of `session` notwithstanding. The fix is `session*`. New
      `ac-11-ssh-channel-timeout` and
      `sc-09-unused-connection-timeout` read `sshd -T`, are referenced by
      both requirements, and FAILED on `byo-rl9-02` (`none`) — 03.01.11, a
      `technical` requirement, had been reporting a plain PASS. The role sets
      `ChannelTimeout session*=` and `UnusedConnectionTimeout` from the
      accepted `session_timeout_seconds` (900 s), gated on OpenSSH >= 9.2
      with a warning and a recorded gap below it; `session` is the only
      channel type a user can open, since every forwarding is disabled. The
      sshd template now also carries the 03.01.11 tag (`--tags 03.01.11`
      never deployed it — 1b.7 again), `ma.yml`'s posture record names the
      real mechanism, and both `host_scope` texts, which claimed
      ClientAlive 0 "terminates idle network sessions", are corrected.
      *Proven on `byo-rl9-02`:* `sshd -T` shows `channeltimeout
      session*=900s`, `unusedconnectiontimeout 900`; 03.01.11 and 03.13.09
      PASS with 0 checks failed; and by behaviour — `tools/ssh-idle-test.sh`,
      a session running a silent `sleep 1200`, closed by sshd at **900 s**
      (with bare `session`: never).
      *Owner decision, since taken —* `ssh_client_alive_count_max`. 0 disables
      ClientAlive termination, so dead peers are never reaped. Proposed: **1**,
      the RHEL 9 STIG value (ODP-REVIEW's precedence puts STIG first): a
      silent peer is dropped one interval after the first unanswered probe.
      The two countmax checks then assert `== {odp}` rather than `<=`, which
      today passes the 0 that disables it. Accept, or name another value.
      *The finding as recorded:*
      `odp.ssh_client_alive_count_max: 0`, and the installed OpenSSH 9.9 man
      page: "Setting a zero ClientAliveCountMax disables connection
      termination." `ac-11-` and `sc-09-clientalive-countmax` assert
      `<= ODP`, so they pass it. Raising the value to 1 is not the fix
      either: a live idle client answers the keepalive probes, so ClientAlive
      only reaps dead clients — and `<= 1` would still pass 0.
      *What actually enforces idle today:* `TMOUT=900`, readonly, for bash
      prompts (`ac.yml:509`). Uncovered: SSH sessions not at a prompt — a
      foreground program, sftp, forwards. `sshd -T` shows `channeltimeout
      none`, `unusedconnectiontimeout none`.
      *Fix direction:* `ChannelTimeout session=` and `UnusedConnectionTimeout`
      from `session_timeout_seconds`, asserted from `sshd -T`; a nonzero
      CountMax to reap dead clients, asserted as a range that excludes 0.
      Needs OpenSSH ≥ 9.2; earlier Rocky 9 minors shipped 8.7p1, so gate on
      the version and record the gap rather than fail the apply. Correct
      `ma.yml:48` and the 03.01.11 text, which name ClientAliveInterval as
      the mechanism.
      *Owner decision:* this changes `ssh_client_alive_count_max`, a value
      accepted in `ODP-REVIEW.md` A2 on a premise that was wrong.

- [x] **6b.4 03.01.01 / 03.05.12: account aging does nothing on a host with
      more than one user.** *Fixed 2026-09-25.* The checks already failed on
      it (shown by `byo-rl9-02`'s first cycle), so the fix is the role's:
      both loops quote each name separately (`map('quote') | join(' ')`),
      and a failing `chage` fails the task naming the account instead of
      vanishing into `&& changed=1`. Found alongside, the 1b.7 failure again:
      the account list was computed only under 03.01.01 / 03.01.05, so
      `--tags 03.05.12` looped over `default([])` — nothing — and reported
      success; the list task now carries 03.05.12 and the default is gone.
      *Proven on `byo-rl9-02`:* `--tags 03.05.12` alone and `--tags
      03.01.01` alone each `changed=1`, together again `changed=0`; the probe
      shows `byoadmin` and `cuiuser1` both at min=1 max=60 warn=7
      inactive=35; 03.01.01 and 03.05.12 from FAIL to PART, 0 checks failed.
      *The finding as recorded:* `ac.yml:36` (inactivity lock) and `ia.yml:368`
      (password lifetime) loop over
      `{{ nist_interactive_accounts.stdout_lines | join(' ') | quote }}`:
      `quote` makes the whole list one word, so with two users the loop runs
      once on `"alice bob"`, `chage` fails on a user that does not exist, and
      the task reports `changed=0`. Invisible on the lab, where every host has
      one interactive account.
      *The checks are right:* `ac-01-inactive-users` and `ia-12-existing-*`
      read every account in `/etc/passwd`, so a multi-user host reports FAIL
      — the one defect of the five the assessment would have shown.
      *Fix direction:* loop over the list, and let a failing `chage` fail
      the task. Test with a second interactive account (5.6).

- [x] **6b.5 03.08.09 / 03.13.08: the LUKS key sits beside the data it
      unlocks.** *Fixed 2026-09-25, owner's choice: bind to the TPM.* Check
      first: `mp-09-luks-tpm-bound` (every LUKS volume has a clevis tpm2
      binding) and `mp-09-luks-no-key-on-disk` (crypttab names no key file,
      `/root/.luks-key` absent), referenced by 03.08.09 and 03.13.08; both
      FAILED on `byo-rl9-02`, taking 03.08.09 from a false PASS to FAIL.
      *Root cause of the silent bind:* the role ran `clevis luks bind -d DEV
      tpm2 CFG -k KEY -y`; clevis parses options with getopts, which stops at
      the first positional, so `-k` and `-y` were never read, clevis
      prompted for the passphrase, failed without a terminal, and
      `failed_when: false` reported `ok`. Reproduced on a throwaway loop
      image (`tools/probes/clevis-bind-experiment.sh`): the role's order
      rc=1, options first rc=0, and `clevis luks unlock` with the TPM alone
      opens it, under FIPS. *The role now* reads each volume's state,
      stages the key only while a volume needs it, binds with options first
      (a failure fails the task), and once both are bound sets crypttab to
      `none`, enables `clevis-luks-askpass.path` and deletes the key; the
      passphrase slot remains the recovery key. Without a TPM the key stays
      (the host must boot), a warning says so, and both checks FAIL.
      A latent idempotence bug went with it: `'bound' in stdout` also
      matched `already-bound`. *Proven on `byo-rl9-02`:* migrated in place
      (bound, crypttab `none`, key removed; re-apply `changed=0`), then a
      reboot unlocked and mounted both volumes from the TPM alone in 41 s
      (`clevis-luks-askpass` → `systemd-cryptsetup@cui_*`); 03.13.08 PASS,
      03.08.09 / 03.01.18 / 03.08.03 PART, 0 checks failed.
      *Recovery rehearsed 2026-09-26* (`tools/rehearse-pcr7-recovery.py`):
      Secure Boot off changed PCR 7; the boot waited for the passphrase; then
      `verify.sh` reported the stale binding, `apply.sh --tags 03.08.09`
      resealed, verify passed and the next boot unlocked alone. That meant
      two more changes first: a binding the TPM refuses is not "bound" — the
      check now asks the TPM (`clevis luks pass`) and the role reseals a
      stale one with `clevis luks regen` (mechanics proven on a PCR 16 loop
      image, `tools/probes/clevis-stale-experiment.sh`). The rehearsal also
      disproved two of my own assumptions: PCR 7 does not differ between the
      first and later boots (event logs identical), and a passphrase prompt
      at boot is shown even when the TPM answers it.
      *Correction (2026-09-26):* an earlier note here said the kickstart lab
      has no TPM. It has had one since the first commit (`vm/build-vm.sh`,
      `--tpm ... model=tpm-crb`, `9009b90`) — so every kickstart host had a
      TPM and the silent bind is the only reason none was ever sealed.
      *Proven 2026-09-26:* the kickstart lab, built on the laptop, seals both
      volumes to the TPM and passes 03.08.09 / 03.13.08 with 0 checks failed.
      *The finding as recorded:* `mp.yml` stages `/root/.luks-key` and `crypttab` points at
      it; the kickstart's `lv_root` is plain xfs. The "key file" is
      `nist_luks_passphrase` itself, in plaintext. Anyone holding the disk
      reads it and opens the CUI and backup volumes, so encryption at rest
      protects against nothing it exists for. The checks (`mp-03-`,
      `sc-08-luks-*`, `mp-09-luks-cipher`, `sc-10-luks-kdf`) count crypt
      devices and read ciphers; nothing asks where the key lives.
      *The intended design was TPM2:* `mp.yml` runs `clevis luks bind ...
      tpm2` (PCR 7), best-effort with `failed_when: false`. But a successful
      bind leaves the key file on disk and `crypttab` still pointing at it,
      and the task's comment — "a host without a TPM keeps the key file,
      which the auditor reports" — is false: no check reports it.
      *And the bind does not work where there is a TPM.* On `byo-rl9-02`
      (TPM 2.0, Secure Boot, first run of the LUKS path on any lab guest)
      both binds exit 1 with no output, first apply and every one after;
      `failed_when: false` reports that as `ok`. The platform is not the
      cause: the clevis packages are installed, PCR 7 reads, and `clevis
      encrypt tpm2` with the role's exact pin seals (`tools/probe.sh
      6b-evidence`). It is `clevis luks bind` itself, which writes the LUKS
      header, so the root cause is left to the fix. Reproduce with
      `./apply.sh --limit byo-rl9-02 --tags 03.13.10 -v`.
      **Owner decision before any code:** clevis + TPM2 (needs a vTPM on the
      guests), clevis + tang (needs a tang server), a passphrase at boot
      (gives up unattended boot), or root encrypted at install. The cloud
      session will write the options up with a recommendation.
      *Testable only with a volume group* — the BYO guests have none (5.6).

- [x] **6b.6 03.03.05c: audit records are never forwarded, and three checks
      pass.** *Fixed 2026-09-25, check first.* `au-05-collector-receiving`
      now requires an auditd record (`type=… msg=audit(`) from another host,
      and the new `au-05-audit-trail-forwarded` requires auditd's syslog
      plugin running on the forwarder; both FAILED before the role changed
      (336 checks). *The route:* rsyslog `imfile` on `audit.log` was tried
      first, to avoid rate limits, and refused — SELinux denies `syslogd_t`
      on `auditd_log_t` under a `dontaudit` rule (rsyslog logs "Permission
      denied", no AVC is recorded), and a policy module widening the
      logger's access to the trail is the wrong trade. So auditd's syslog
      plugin (`audispd-plugins`, `args = LOG_LOCAL6`), with the two rate
      limits on that path lifted — journald's for `auditd.service` only
      (`LogRateLimitIntervalSec=0`), imjournal's in `rsyslog.conf` — and the
      records forwarded once and stopped, so they are not copied into
      `/var/log/messages`. The records' identifier is `audispd` on local6;
      matching `audisp-syslog` (the plugin's status messages) first let
      6,561 through to the local file before the probe caught it.
      *Proven on `byo-rl9-02` → `byo-log-01`:* 0 auditd records at the
      collector all week, then 187 within a minute; over a 60 s window with
      generated events the collector grew 6,972 → 7,454 while local copies
      stayed flat; both checks PASS. 6.2a is unblocked.
      *The finding as recorded:* Nothing routes auditd into rsyslog: no
      `/etc/audit/plugins.d/syslog.conf`, no `imfile` on `audit.log`. The
      forwarder ships syslog, which the collector stores.
      *Evidence:* `byo-rl9-01` holds 111,198 records in
      `/var/log/audit/audit.log`; the collector's
      `/var/log/nist-remote/byo-rl9-01/` holds **0** records written by auditd.
      What does arrive: three status lines from the auditd daemon, and 30
      `kernel: audit: type=NNNN` lines the kernel printed to kmsg only while
      auditd was not running (shutdown, boot). `tools/probe.sh 6b-evidence`
      counts both separately; a bare `grep type=` overcounts, because
      ansible's own module arguments contain `type=`. `au-05-rsyslog-forwarding`
      passes on any forwarding rule, `au-05-forward-established` on any open
      socket, `au-05-collector-receiving` on any remote record.
      *Fix direction:* the audisp syslog plugin (or `imfile`), sized for about
      110k records a week on an idle host; the collector check requires an
      audit record (`type=`) from another host; a forwarder check asserts the
      plugin is active. 6.2a depends on this.

- [x] **6b.7 `--check` failed on a never-applied host that has a volume
      group.** *Found and fixed 2026-09-25 on `byo-rl9-02`, its first run.*
      With room in `vg_sys` and a LUKS passphrase, check mode reports the
      logical volumes as "would be created" and skips the format and open
      shell tasks, so `/dev/mapper/cui_data` never exists and "Create
      filesystems on the encrypted volumes" failed on the missing device
      (`failed=1`, 118 tasks in). AGENTS.md promises the dry run completes on
      a never-applied host; 2b.3 made that true only on the paths the labs
      had exercised — the retrofit guest has no volume group, and the
      kickstart hosts had their volumes before anyone ran `--check`.
      *Fix:* the 2b.3 idiom in `mp.yml` — the LV task registers
      `nist_luks_lvs`, and the filesystem and mount tasks are skipped only in
      check mode while it is outstanding. *Proven:* reverted to `fresh`, the
      dry run then completed, `ok=183 changed=123 failed=0`.
      Moves to DEFECTS.md with the rest of 6b when the series closes.

- [x] **6b.8 `--tags 03.13.10` failed: "'nist_can_encrypt' is undefined".**
      *Found and fixed 2026-09-25, reproducing 6b.5.* The TPM bind carries
      the 03.13.10 tag, but the two tasks that compute `nist_vg_free` and
      `nist_can_encrypt`, which its block depends on, were tagged only
      03.08.09 / 03.13.08, so selecting 03.13.10 alone evaluated the block's
      `when` against an undefined fact and failed the play — the promise of
      1b.7 (a requirement tag selects that requirement's tasks) broken for
      this one. *Fix:* both tasks also carry 03.13.10. `| default(false)`
      would have been wrong: the bind would then silently run nothing, 1b.7's
      original failure. *Proven:* `--tags 03.13.10` reaches the bind task,
      `failed=0`.

- [x] **6b.9 The collector restarted rsyslog on every run once it had two
      forwarders.** *Found 2026-09-26 cycling `byo-log-01`* (dry run after
      settling: `changed=2`). `nist_col_peers` was `cui_hosts | difference(
      [inventory_hostname])`, and `difference` keeps no order: the
      PermittedPeer list came out either way round, the template changed and
      the handler restarted the collector — invisible with one forwarder.
      *Fix:* `| sort`. *Proven:* apply `changed=3` (rewritten sorted, one
      restart), then `changed=0`.

- [x] **6b.10 apply.sh said "Reboot required: False" on a host that owed
      one.** *Found 2026-09-26 cycling `byo-rl9-01`:* dnf-automatic had
      installed kernel 687.50.1 while 687.48.1 ran, `sa-02-kernel-current`
      failed and `si-01` counted 8 advisories that apply to the running
      kernel — and the cycle did not reboot, because the handlers only flag
      reboots the role itself causes. (`needs-restarting -r` alone is not the
      test either: it compares install time with boot time, and missed it
      after an unrelated restart.) *Fix:* `site.yml`'s closing tasks ask the
      host — the running kernel against the newest installed, as `sa-02`
      does, and `needs-restarting -r` for libraries and services — and the
      report gives the reason. *Proven:* `tools/stage-pending-kernel.sh`
      boots the older kernel of `byo-rl9-02` with the newest as default, as
      dnf leaves it; apply then reports "Reboot required: True (kernel
      5.14.0-687.50.1 is installed, 5.14.0-687.10.1 is running)", the cycle
      reboots on it, and the host ends at 35/33/1/28 with `sa-02` and `si-01`
      passing, then `changed=0`.

*Found by the first release run (TASKS R3), 2026-09-26, which starts every
host from a clean state — something no cycle before it had done for the
collector or for the retrofit reference.*

- [x] **6b.11 The dry run failed on a collector that had never been applied.**
      `./apply.sh --check` on the freshly built `byo-log-01` stopped at the
      collector role's `ansible.posix.firewalld` task: "Failed to import the
      required Python library (firewall)". firewalld and its python library
      come from the overlay's 03.13.01 install in the play before, which
      check mode does not perform. "The dry run completes on a host never
      applied" had been proven on CUI hosts only; the old `byo-log-01` had
      been applied long before the claim was made, and a kickstart collector
      ships with firewalld. *Fix:* the task carries the overlay's check-mode
      guard (`not (ansible_check_mode and nist_firewalld_pkg is changed)`).
      *Proven* by the release run at `8c332c5`: the dry run on the
      never-applied, freshly rebuilt `byo-log-01` completed with `failed=0`.

- [x] **6b.12 `byo-rl9-01`'s `fresh` snapshot could not be logged into.** The
      release run reverted it and sudo refused the become password: the
      snapshot was taken by hand on 2026-09-17 and `byoadmin`'s password was
      rotated on the 18th. Nothing had reverted to it since, so nothing
      noticed. A state only a hand build produced is the doctrine's failure
      case. *Fix:* the guest is destroyed and rebuilt by `vm/byo-guest.sh`
      like the others, and `tools/release-run.sh byo --rebuild` rebuilds every
      BYO guest from the stock image, so the release proof depends on no
      older build. *Proven:* `release-run.sh byo --rebuild` at `8c332c5` rebuilt all three
      guests from the stock image and cycled each to a pass.

- [x] **6b.13 Every BYO guest had a TPM, asked for or not.** `byo-guest.sh`
      passed `--tpm` only with `--tpm`, but virt-install 5.1 gives any UEFI
      guest an emulated TPM unless told `--tpm none` (virtinst `guest.py`,
      `_add_default_tpm`); the rebuilt `byo-log-01` came up with one. Harmless
      there, but `byo-rl9-01` is the no-TPM retrofit reference, and rebuilt
      this way it would have silently stopped being one. *Fix:* `--tpm none`
      unless `--tpm` is given. *Proven:* `byo-guest.sh check` on the rebuilt
      `byo-rl9-01` and `byo-log-01` reads `tpm none`; `byo-rl9-02`, built with
      `--tpm`, has one and seals its LUKS keys to it.

- [x] **6b.14 `byo-guest.sh build` exited 1 after every successful build.**
      `cmd_check` removes its temporary probe with `trap ... RETURN`, and a
      RETURN trap outlives the function that sets it: it fired again when
      `cmd_build` returned, where `$probe` is undefined, and `set -u` ended
      the script — after the guest, its inventory entry, its certificate and
      its `fresh` snapshot were all in place. It went unseen because the
      builds before the release run were read from their output, not their
      status; `release-run.sh` reads the status, and stopped. *Fix:* the trap
      clears itself (`trap - RETURN`). *Proven:* all three rebuilds in the release run
      at `8c332c5` exited 0.

---

## Phase 6 — closed items

*Moved from TASKS.md on 2026-09-26.*

- [x] **6.2a Prove TLS forwarding to a receiver that is not our own rsyslog.**
      *Proven 2026-09-26* with `tools/prove-foreign-receiver.sh` on
      `byo-rl9-02` and `byo-rl9-01`. The receiver is syslog-ng 4.12.0 in a
      rootful podman container (`vm/siem-container.sh`, image pinned by
      digest) at `192.168.171.50:6514` on a macvlan child of `virbr17`,
      requiring a client certificate from the lab CA, with its own
      certificate for `siem.nist-lab` — a name no inventory host has. The
      host is pointed at it for the run only, by extra vars; the inventory is
      never touched and the host is pointed back at its own collector at the
      end. On each host: `au-05-forward-established`,
      `au-05-audit-trail-forwarded` and `sc-08-forward-encrypted` PASS (read
      from the report JSON, so a check that did not run cannot pass); the
      receiver gained over 11,000 auditd records per run and a `type=SYSCALL`
      record is legible there; a client with no certificate is refused
      ("peer did not return a certificate"); and when the host is told to
      expect `not-the-siem.nist-lab`, nothing reaches the receiver — rsyslog:
      "peer name not authorized, not permitted to talk to name:
      /CN=siem.nist-lab".
      *A false alarm on the way, recorded because it will recur:* the first
      negative test counted 6,148 records "sent to the wrong peer". The
      baseline had been taken before the apply, and until the handler
      restarts rsyslog the old session keeps forwarding — including the
      apply's own audit records. `tools/probes/permitted-peers-experiment.sh`
      settled it away from the live forwarding (a throwaway rsyslogd per
      case, a marker each): the right name and `*.nist-lab` delivered, the
      wrong name delivered nothing. A test of a forwarding change must take
      its baseline after rsyslog restarts.
      *What it does not prove:* a certificate we did not mint, or a SIEM's
      parser — that is 6.2b.

- [x] **6.6 Both generators destroyed authored content.** *Fixed and proven
      2026-09-26.* Worse than first recorded: the role ran `nist-generate-ssp`
      on **every apply**, rewriting the whole file, so any authored section was
      lost at the next apply; and `nist-generate-poam` wrote a fresh dated CSV
      each run, so the owner's columns never carried forward and a resolved
      item simply vanished. Its check, `ca-02-poam-output`, only tested that
      the report directory existed and could not fail.
      *Now:* the owner's SSP sections live in `/etc/nist-800-171/ssp.d/` (or
      come from `NIST_SSP_DIR` on the workstation) and are spliced in on every
      regeneration, with a table of which are written. The POA&M is a
      register, `/etc/nist-800-171/poam.csv`, merged by `nist_poam.py`
      (stdlib, 15 unit tests): owner columns carried forward, resolved
      deviations closed with their date and kept, residuals closed by the
      owner, an assessment older than 24 h refused. Both plans regenerate after
      every scheduled assessment (`ExecStartPost`, with `SuccessExitStatus=1`
      because nist-assess exits 1 on deviations). `ca-02-poam-register`
      replaces the directory check: every failing requirement must be tracked;
      it FAILED on a host with no register before the change.
      *Proven* with `tools/rehearse-authored-plans.sh` on `byo-rl9-01`:
      authored sections and an owner's entry survived the scheduled
      assessment service and a second apply; the rehearsal text was removed.
      fapolicyd (enforcing) runs the module as root without a denial.

- [x] **6.7 The POA&M omitted the obligations that are not FAILs.** *Resolved
      2026-09-26 with 6.6.* Not a decision after all: the overlay's 03.12.02
      host_scope already promised "every failed or partially implemented
      requirement", and the generator emitted only FAILs. Every partial
      requirement is now a `residual` item carrying the overlay's residual
      text (`byo-rl9-01`: 5 deviations, 32 residuals). The 28 purely
      organizational requirements are not items — they have no host part — and
      the SSP's section 8 names `organizational-requirements.md` as their
      register.

- [x] **5.5 `vm/nist-lab-network.xml` claims a ufw rule this host lacks.** The
      comment says the host's ufw policy "already permits nist-lab qemu
      guests". On this laptop `ufw status` shows rules for `virbr0` and
      `virbr-k8s` and none for `virbr17`, with default incoming deny. Guest to
      guest traffic crosses the bridge and never the host INPUT chain, so the
      lab works and nothing is broken — but the comment describes the other
      workstation, and it will mislead whoever first tries to make the host
      itself a receiver. Correct the comment, or add the rule it describes.
      *Fixed 2026-09-26:* the comment now says what is true on both
      workstations — no host rule is needed for the lab, only for making the
      workstation itself a receiver.

- [x] **5.6 Make every open defect testable on the laptop lab.** *Done
      2026-09-26:* the laptop runs both labs — the BYO guests (`vm/byo-guest.sh`,
      including `byo-rl9-02` with a volume group, a TPM and two accounts) and
      the kickstart lab (`make vm`, `make vm-log`), each in its own inventory
      (docs/LAB.md, *Two labs on one workstation*). Every 6b defect was
      reproduced and its fix proven here, and 6.2a's syslog-ng receiver runs here.

---

## Phase 7 — the review after 1.0.0 (release 1.0.1)

*A cloud review on 2026-09-26 filed GitHub issues #3-#15 and pushed fixes for
#3-#7 to a branch. Verified against `main` on 2026-10-01 (TASKS.md, *Release
1.0.1*): most findings hold. Each item below cites its issue; the branch was a
source, and nothing from it is taken without its own proof here. The branch
(`claude/dazzling-archimedes-kus9kd`, commits `6b7d6ca` and `911431b`) was
deleted on 2026-10-02, after 1.0.1, at the owner's request: what it had of
use was taken and re-proven, and its TASKS.md said the repository had gone
public when it had not.*

- [x] **7.1 A failed TPM bind reported success, then the key was deleted
      (#3).** The bind script had `set -o pipefail` and no `set -e`: a failed
      `clevis luks bind` fell through to `echo "bound"`, the task succeeded,
      `nist_luks_tpm_ok` went true, the staged key was removed and crypttab
      set to `none`, and the next boot waited at the console with no SSH. The
      6b.5 comment above it — "a failed bind now fails the task" — was not
      true. *Shown on a host first:* `tools/probes/bind-script-experiment.sh`
      on `byo-rl9-02`, a loop device bound with the wrong key: main's script
      exits 0 and prints `bound`; with `set -euo pipefail` and the TPM asked
      for the key before the result is trusted (the branch's version), it
      exits 1. The same probe shows the fix binds a volume never bound
      (`clevis luks list` exits 0 there, so `set -e` does not break first
      binds) and re-runs as `already-bound`.

- [x] **7.2 The volumes could be sealed with Secure Boot off (#4).** PCR 7
      measures the Secure Boot policy; with it off the measurement is the
      same for any boot medium, so a seal made then opens for a live image on
      the same machine. The RUNBOOK's recovery resealed in exactly that
      state, and the PCR 7 rehearsal called it a pass. *Owner decision*
      (ODP-REVIEW I1): refuse, and keep going. *Check first:*
      `mp-09-luks-tpm-bound` now examines LUKS on partitions and disks as
      well as logical volumes, requires PCR 7 in the sha256 bank, and fails
      a host with no LUKS device — on `byo-rl9-01` it went from a vacuous
      PASS to "no LUKS device found", while `byo-rl9-02` still passes; new
      `mp-09-secure-boot` reads the SecureBoot EFI variable (03.08.09,
      03.13.08). *Fix:* the role reads the Secure Boot state; with it off a
      TPM host is treated as one without a TPM — nothing bound or resealed,
      the key on disk so it boots, a warning, the play carries on (the
      branch's version stopped the play). *Proven* by
      `tools/rehearse-pcr7-recovery.py byo-rl9-02`, all eight steps: the
      boot with Secure Boot off waits for the passphrase; verify reports the
      stale binding and Secure Boot off; apply completes without resealing
      and puts the key back; with the hardened variable store restored the
      host boots by itself; the re-apply finds the original seal valid and
      removes the key; the next boot unlocks from the TPM alone. The TPM
      event logs show why the original seal holds: with Secure Boot back on,
      PCR 7 returns to the value it was sealed to (identical across the last
      two boots).

- [x] **7.3 03.01.11 passed on settings that end nothing (#9).** Three
      checks asserted `ClientAliveInterval <= ODP`, which 0 — ClientAlive
      off — passes; three read `TMOUT` as the smallest value in any profile
      file, so a stray `TMOUT=0` passed, and none read the effective value;
      and a terminal session printing output with nobody typing was never
      ended, while the overlay said sshd ended a session "whatever runs in
      it" — ChannelTimeout counts output as activity. *Check first:*
      `tests/test_assessor.py` (`RealChecks`) runs the shipped checks with
      only the host read replaced: all six failed on the defect values
      before the change. The interval checks now assert equality, the
      `TMOUT` checks read a login shell (`env -i bash --login`), 0 or unset
      failing as absent, and `ac-10-tmout-readonly` reads `readonly -p`. New
      `ac-11-logind-idle-session` reads logind's `StopIdleSessionUSec` over
      D-Bus; it failed on `byo-rl9-01` ("infinity"). *Fix:* the role sets
      `StopIdleSessionSec` to the ODP (the RHEL 9 STIG's control); logind
      judges a terminal session by its last input. The two tasks that can
      run longer than the limit in one silent session — the security
      updates and the first `aide --init` — are polled (`async`), since
      either timeout would end them (#9's second point). *Proven by
      behaviour* with `tools/ssh-idle-test.sh byo-rl9-01`: a terminal
      session printing every 10 s with no input was ended by logind at
      **901 s**, and a silent session by sshd at **900 s**. The async
      security-update task ran, polled, and settled at `changed=0` on
      `byo-rl9-02`.

- [x] **7.4 Aging would lock the automation account out (#12).** Every
      interactive account got a 60-day maximum and a 35-day inactivity lock,
      the automation account included — and it signs in with key **and**
      password (03.05.03), so on day 60 the run that hardens the host could
      no longer sign in. *Owner decision* (ODP-REVIEW I2): exempt it, rotate
      by hand. Also: `ac-01-inactive-users` accepted any non-empty
      inactivity period, 99999 included; `ia-12-no-never-expire` resolved
      users with `id -u`, whose failure read as uid 0, so an account it
      could not resolve was never reported; the last-change loop swallowed a
      failing `chage`; and `--skip-tags 03.01.01` removed the account list
      from under `ia.yml`. *Check first:* `AgingChecks` in
      `tests/test_assessor.py`, against a fake passwd and shadow, failed on
      99999 and on an undeclared exemption before the change. *Fix:* the
      role declares the exempt accounts (default `ansible_user`) in
      `/etc/nist-800-171/aging-exempt`, lifts their maximum age and
      inactivity lock and keeps their minimum age and warning; the checks
      skip exactly the declared names; new `ia-12-exempt-rotated` reports an
      exempt password older than `password_max_age`, so the rotation is
      still evidenced (RUNBOOK, *Rotating the automation account's
      password*; `auth_refresh` records it). The account list is `always`
      tagged; the loop fails on a failed `chage`. *Proven* on `byo-rl9-02`
      (two accounts): `byoadmin` lost maximum age and inactivity and kept
      minimum and warning, `cuiuser1` kept 60/35, the second apply reported
      `changed=0`, `--skip-tags 03.01.01 --check` completed, and 03.01.01
      and 03.05.12 verify with nothing failed.

- [x] **7.5 Forwarding: records filed under the sender's word, and an
      outage that could take a host to single-user (#10).** The collector
      named each host's directory from `%HOSTNAME%`, which the sender writes:
      root on any permitted peer could file records as another host. The
      forwarding disk queue had no limit, so a long collector outage could
      fill a filesystem shared with `/var/log/audit` and auditd's
      `admin_space_left_action = SINGLE` would follow. And
      `au-05-collector-receiving` passed on an audit-shaped line in any
      file, of any age, under any directory name. *Check first:*
      `CollectorReceiving` in `tests/test_assessor.py` (a fake collector
      tree) failed on a line in another file, a stale trail, and an
      `unknown-` sender before the change. *Fix:* the collector names the
      directory after the inventory peer whose address the connection came
      from (under mutual TLS, an address the CA vouched for), `unknown-<ip>`
      otherwise; the check counts only a recent `audispd.log` in a known
      peer's directory; the forwarder's queue is capped at
      `nist_fwd_queue_max_mb` (512) — past it forwarded copies are dropped,
      and `audit.log` keeps every record — and new
      `au-05-forward-queue-bounded` reads that. *Narrower than filed:* a
      `logger` line tagged `audispd` controls where a line is filed, not
      whether it reaches the collector — every other line is forwarded
      anyway. *Proven* on the BYO lab: `tools/prove-collector-attribution.sh
      byo-rl9-02 byo-rl9-01 byo-log-01` — a record sent with
      `byo-rl9-02`'s certificate claiming to be `byo-rl9-01` was filed under
      `byo-rl9-02`; 03.03.05 verifies with nothing failed on all three hosts.
      *Not changed:* `vm/siem-container.sh` still files by the claimed host
      (`keep-hostname(yes)`); it is a lab stand-in that 6.2a's proof counts
      by name.

- [x] **7.6 GRUB: no pre-flight before the password, and a check that read
      the wrong file (#8).** The role wrote the superuser password without
      confirming the boot entries were `--unrestricted`: an entry without it
      would stop the next unattended boot at a password prompt.
      `pe-07-grub-password`'s inline-hash test matched a commented line and
      never asked for a superuser, and it read `/boot/grub2/grub.cfg` even
      when the EFI `grub.cfg` - what firmware's GRUB reads first - was a full
      configuration rather than the stock stub. *Check first:* `GrubChecks`
      in `tests/test_assessor.py` (a fake `/boot`) failed on a commented
      hash, a hash without superusers, an unprotected full EFI
      configuration, and an entry without `--unrestricted` before the change.
      *Fix:* `pe-07-grub-password` judges every EFI `grub.cfg` that is not a
      `configfile` stub as well as `/boot/grub2/grub.cfg`, requiring `set
      superusers=` and an uncommented hash; new
      `pe-07-boot-entries-unrestricted`; the role lists any entry without
      `--unrestricted` and then sets nothing, with a warning naming it.
      *Narrower than filed:* the full-EFI-config case needs a hand edit -
      the stock EFI files on the lab are three-line stubs. *Proven:*
      `tools/rehearse-grub-preflight.sh byo-rl9-01` - with a test entry
      lacking the flag and the password moved aside, the role declined and
      said why, `user.cfg` stayed empty, the check failed, and after the
      restore 03.10.07 verifies with nothing failed.

- [x] **7.7 The LUKS key went to disk, and three checks passed on hosts with
      no LUKS (#11).** The role staged the passphrase with `copy` - through a
      temporary file in the remote user's home - at `/root/.luks-key`, and
      afterwards only unlinked it, so it could survive in freed blocks.
      `mp-09-luks-no-key-on-disk` never looked at
      `/etc/cryptsetup-keys.d/<volume>.key`, which systemd-cryptsetup loads
      when crypttab says `none`. `mp-09-luks-cipher` and `sc-08-luks-cipher`
      visited logical volumes only, and `mp-09-luks-cipher` judged only the
      lexically first cipher (`aes-xts` beside `serpent` passed). *Check
      first:* `KeyOnDisk` in `tests/test_assessor.py` failed on a key in
      `cryptsetup-keys.d`. *Fix:* the key is written from stdin (carried in
      memory by pipelining), to RAM (`/run/nist-luks-key`) whenever the TPM
      will hold the keys, and to disk only when crypttab must name it at boot
      (no TPM, or Secure Boot off), which the checks report; a disk copy left
      by an earlier version is `shred`-ed before it is removed (best effort on
      copy-on-write or SSD storage - the reason it no longer goes there). The
      key-on-disk check reads `cryptsetup-keys.d`; the cipher checks judge
      every LUKS device on a volume, partition or disk and fail a host with
      none; `sc-10-luks-kdf` is widened the same way but stays vacuously true
      without LUKS, since 03.13.10 does not require a volume. *Proven:*
      `tools/rehearse-luks-staging.sh byo-rl9-02` - from the stock image, an
      apply of 03.08.09 formatted, bound and mounted both volumes with the key
      seen only in `/run`, `/root/.luks-key` never present, nothing left
      after, and 03.08.09 verifying with nothing failed. *Found on the way:*
      `--tags 03.08.09` failed on a fresh host because the CUI group was
      created only under 03.08.02 (the 1b.7 failure); the group task now
      carries 03.08.09. *Still open* (TASKS P2): passphrase rotation, and the
      recorded decision on boot behaviour when the TPM refuses (`nofail`).

- [x] **7.8 The lab tools would act on any libvirt domain (#6).**
      `byo-guest.sh destroy NAME` undefined any domain and removed its disks,
      NVRAM and TPM state as root; `byo-snapshot.sh save` shut any domain
      down; `build-vm.sh --name NAME --destroy` removed any domain with all
      its storage; `rehearse-authored-plans.sh` overwrote and then deleted
      the authored SSP sections of whatever host it was given. *Fix:* each
      refuses a name that is not a lab guest - `byo-guest.sh` a guest it
      built (lab directory, or the lab MAC prefix: the branch's guard),
      `byo-snapshot.sh` and `build-vm.sh` any domain attached to `nist-lab`
      (so kickstart guests still pass, which the branch's MAC test would have
      refused for `harden-cycle.sh --snapshot`); snapshot labels are plain
      words; the authored-plans rehearsal refuses a host that already has a
      section - with `|| true`, without which the branch's guard refused
      every host (a failed ad-hoc command echoes its own command line).
      `rehearse-pcr7-recovery.py` checks the lab MAC and a `hardened`
      snapshot before it touches NVRAM (7.2). *Narrower than filed:*
      `revert` needed an existing snapshot already, and a `../` name reached
      only suffix-matched files. *Proven* by `tools/test-lab-guards.sh`: a
      decoy domain on no network is refused by all four destructive entry
      points and left intact, a BYO and a kickstart guest pass the guards,
      and the authored-plans rehearsal refuses a host with a stand-in
      section and leaves it; the full rehearsal then passes on `byo-rl9-01`.

- [x] **7.9 Log rotation failed every day on every hardened host (found
      2026-10-02, not in the review).** The role's `/etc/logrotate.d/nist-syslog`
      named `/var/log/messages` and `/var/log/secure` a second time;
      logrotate answers a duplicate entry by skipping the whole stock
      `rsyslog` stanza and exiting 1, so from the first run `logrotate.service`
      failed daily and the system logs were never rotated - left long enough,
      the same full disk 7.5 guards against. And the stock `btmp` and `wtmp`
      stanzas recreate those files 0660 and 0664 at the monthly rotation,
      undoing the role's tmpfiles mode until the next boot: the first
      rotation, on 2026-10-01, made `ir-02-logs-perms` and `si-08-log-perms`
      fail on `byo-rl9-01`. No check had looked at rotation itself. *Check
      first:* new `si-08-logrotate-clean` (`logrotate --debug`, error count)
      failed with 5 on `byo-rl9-01`. *Fix:* the role writes the retention
      policy into `/etc/logrotate.d/rsyslog` itself (a package update's
      version lands as `.rpmnew`, which logrotate ignores) and removes
      `nist-syslog`; `btmp` and `wtmp` are recreated 0600;
      `si-08-logrotate-retention` reads the `rsyslog` stanza. *Proven:*
      `tools/rehearse-log-rotation.sh byo-rl9-01` failed four ways before the
      fix and passes after it - no configuration error, the service
      succeeding, btmp, wtmp and messages recreated 0600 after a forced
      rotation, 03.14.08 verifying with nothing failed. *Corrected after:*
      the 1.0.1 release run failed `si-08-logrotate-clean` on all five
      freshly built hosts - not the configuration, but `--debug` reporting
      the state file that logrotate creates on its first nightly run as
      missing; `byo-rl9-01` had passed only because it had run for days.
      The check now passes `--state /dev/null`; on a fresh host the real
      configuration shows no error and one with a duplicate entry still
      shows two. The hosts were re-assessed at the corrected commit with
      `release-run.sh --reverify`, since nothing that hardens a host changed.

- [x] **7.10 Six checks could not fail (#13, part).** `ac-12-sshd-crypto-policy`
      asserted `>= 0`; `ir-02-journald-retention` counted the stock commented
      line; `mp-02-umask-profile` took the lexically highest value in any
      file; `pe-07-single-user-auth` read the vendor unit, not drop-ins; the
      SSH MAC deny lists missed `hmac-sha1-etm` (and one `umac-64@`); the
      repository allow-list was anchored only at the start. Also
      `sc-01-zone-target` and `sc-06-zone-target-drop` read the permanent
      firewall configuration, not the running one. *Check first:* `RealChecks`
      tests for the MACs, the repositories and the journal retention failed
      on the old checks. *Fix:* each reads effective state - no uncommented
      `CRYPTO_POLICY=`, `systemd-analyze cat-config` at the
      `audit_retention_days` ODP, an ordinary user's login-shell umask,
      `systemctl show rescue.service`, `firewall-cmd --info-zone` - and the
      deny list and allow-list are exact. *Proven:* all pass on the hardened
      `byo-rl9-01` on the values they now read.

- [x] **7.11 A refused assessment looked like a successful one (#13, the
      rest).** The assessor's refusals - unsupported host, no PyYAML, no
      requirement selected - used `sys.exit("message")`, which exits 1, the
      status for "deviations found" that the assessment service accepts
      (`SuccessExitStatus=1`): the POA&M and the SSP were then regenerated
      from the last good assessment as if it were new. The two generators
      were separate `ExecStartPost` lines, so a failed POA&M merge skipped
      the SSP. `ca-02-poam-register` read a crash in its own Python as
      MANUAL and trusted an assessment of any age. The SSP listed FAIL but
      not ERROR, and its temporary file existed at 0644 before the chmod.
      And the documents disagreed on whether `NIST_SSP_DIR` overwrites the
      host's sections. *Check first:* the refusal test (exit status) and
      `PoamRegisterCheck` (an unreadable assessment, a 72-hour-old one)
      failed before the change. *Fix:* refusals exit 2; one `ExecStartPost`
      runs both generators and fails if either does; the check reports an
      unreadable file or an assessment over 48 hours old as a deviation,
      and reads the register as `utf-8-sig`; the SSP lists ERROR, marked,
      under `umask 077`; the RUNBOOK and the SSP placeholder say an apply
      with `NIST_SSP_DIR` replaces the host's copies. *Proven* on
      `byo-rl9-01`: the service, started, ran to `Result=success` with exit
      status 1 (deviations), regenerating both plans 0600 in the run; a
      refusal exits 2.
      *Not changed:* `tools/assessor-parity.sh` still compares statuses only
      (P3).

- [x] **7.12 The POA&M register did not survive a spreadsheet, and closed what
      it had not looked at (#5).** A register re-saved as "CSV UTF-8" gained
      a byte-order mark, the first column read as "﻿POAM ID", and every
      ID was written back empty; a column the owner added was dropped; a file
      with another delimiter lost every column; an unknown Status or two
      active items for one requirement were silently mishandled. And an
      active item outside the assessment's scope was closed as passing, and
      a residual the generator had closed was never reopened. *Narrower than
      filed:* only `nist-assessment.service` writes `assessment-latest.json`,
      always unscoped, so a scoped close needed a merge by hand. *Taken from
      the cloud branch*, reviewed: `nist_poam.py` refuses a scoped or
      unsupported assessment (its keys checked against `nist-assess`:
      `scope` is "all requirements" on a full run), closes only what was
      examined, marks its own closures `auto:` and reopens only those, reads
      `utf-8-sig`, keeps extra columns, refuses an unknown status or a
      duplicate active item, and writes under a lock with `poam.csv.bak`.
      Its 14 new tests: 13 fail on the old module (the branch said all 14).
      *Proven:* `tools/rehearse-poam-spreadsheet.sh byo-rl9-01` - the real
      41-item register re-saved with a byte-order mark merged with every ID
      kept and a backup written, and an assessment scoped to one requirement
      refused; the scheduled service still succeeds.

- [x] **7.13 Nothing kept the playbook off the workstation, and the documents
      claimed RHEL (#7).** AGENTS.md forbids applying to the machine you
      write on, but no task enforced it: an inventory naming `localhost`, a
      loopback address, a local connection or the workstation's own address
      would have hardened the operator's machine. And the READMEs,
      CHANGELOG, SECURITY.md and AGENTS.md said "Rocky Linux 9 / RHEL 9"
      while `site.yml` refused RHEL. *Owner decision* (ODP-REVIEW I3): Rocky
      Linux 9 only until a RHEL host proves it - the branch's RHEL admission
      is not taken. *Fix:* `guard-target.yml`, imported at the start of both
      plays (the branch guarded only the first, so a host listed only in
      `log_hosts` was never checked), refuses a local connection, a loopback
      name or address, or the controller's own machine-id, and then asserts
      Rocky 9 - the workstation test first, since on a workstation that is
      itself Rocky 9 it is the only one that refuses. The documents say
      Rocky Linux 9. *Proven:* `tools/test-workstation-guard.sh` - an
      inventory naming this machine in both groups is refused by both plays
      with no role task reached, and `byo-rl9-01` passes the guard.

- [x] **7.14 The LUKS passphrase could not be rotated (#11, the rest).** The
      role set the passphrase once; nothing changed it after, and the
      environment variable gave every host the same one. *Fix:*
      `rotate-luks-passphrase.yml` changes each volume's passphrase keyslot
      with `luksChangeKey` (PBKDF2), proves the new passphrase opens it and
      the old one does not, rewrites the on-disk key of a host without a
      usable TPM, stages both passphrases in RAM and removes them whatever
      happens, and reports no change on a second run; the RUNBOOK has the
      procedure, and per-host passphrases are an inventory variable. The
      other open half of #11, boot behaviour on a TPM refusal, is decided:
      wait for the passphrase (ODP-REVIEW I4). *Proven:*
      `tools/rehearse-luks-rotation.sh byo-rl9-02` - rotated to a random
      passphrase and back, the second run unchanged, the TPM still unlocking
      both volumes, 03.08.09 verifying with nothing failed, nothing left in
      `/run`.

- [x] **7.15 CI checked less than it said, and the tooling's loose ends
      (#14; #13's parity point).** CI's playbook syntax check ran against an
      empty inventory: Ansible's YAML plugin reads only `.yml`/`.yaml`/`.json`
      names, so `hosts.yml.example` fell through to the INI parser, failed,
      and the step passed on a warning - R6 claimed more than it proved. The
      installs were unpinned; CI tested only Python 3.12 while the assessor,
      the POA&M merge and the check commands run on Rocky 9's Python 3.9
      (3.9.25 on the lab); there was no timeout and no shellcheck. Three
      scripts `cd`-ed without checking; `byo-guest.sh` and the Makefile put
      passwords in `openssl passwd`'s argv; `ensure_base` left a RETURN trap
      set (6b.14's shape); `verify.sh` without Ansible on PATH showed a
      traceback and "no hosts in group cui_hosts"; `assessor-parity.sh`
      compared statuses only. *Wrong as filed:* "apply.sh exits silently" -
      it fails visibly. *Fix:* CI parses a `.yml` copy of the example with
      `ANSIBLE_INVENTORY_UNPARSED_FAILED`, syntax-checks both playbooks,
      pins `ansible-core` 2.21.4, PyYAML 6.0.3 and the collections
      (`ansible.posix` 2.2.2, `community.general` 13.4.0, what the labs
      run), adds a Python 3.9 job for the host-side code and tests, a
      timeout, and `shellcheck -S error`; `|| exit 2` on each `cd`;
      `openssl passwd -stdin`; the trap clears itself; `inventory-env.sh`
      says when `ansible-inventory` is missing; the parity tool lists every
      check whose assertion changed under an unchanged status and counts
      evidence changes. *Proven:* the 3.9 job's commands pass locally under
      Python 3.9.21; `assessor-parity.sh v1.0.0 HEAD --host byo-rl9-01`
      lists the ten assertions this release changed while their status held.
      *Not changed:* the v1.0.0 tag is annotated but not signed.

- [x] **7.16 The public documents had gaps a newcomer would hit (#15).**
      SECURITY.md named one reporting channel, GitHub's private vulnerability
      reporting, which is not available while the repository is private and
      may not be offered to every reporter; LAB.md relied on six files in
      the lab directory - `tools.sh`, `env.sh`, `askpass.sh`, `wrongpass.sh`,
      `grub_password`, `luks_passphrase` - that no script created; the
      CHANGELOG's "every host passed" sat beside rows with failed checks; a
      DEFECTS 6b.2 sentence read as if the old `10_linux` task had never run
      (it had). The kickstart comment and the RUNBOOK's silence on the GRUB
      user are 7.6. *Fix:* SECURITY.md has a fallback - a public issue that
      asks for a private channel and says nothing else; new
      `vm/byo-lab-init.sh` creates the whole lab directory, only what is
      missing; the CHANGELOG says what "passed" means; the 6b.2 sentence is
      exact. *Proven:* `vm/byo-lab-init.sh` with `NIST_BYO_LAB` set to an
      empty directory built a working lab directory - secrets 0600,
      ansible-core 2.21.4 with `ansible.posix` 2.2.2 and
      `community.general` 13.4.0, the four scripts - and a second run
      created nothing; the live lab was not touched.
      *Not changed:* "the laptop" in several documents - it names the
      owner's workstation the labs ran on, which is accurate.

*Found when the owner ran `make all` on a new host, 2026-10-05.*

- [x] **7.17 On a new host the lab network did not exist, and an install that
      could not proceed waited forever.** `nist-lab` had been defined by hand
      once, on the laptop, and no script or document created it, so
      `make all` elsewhere failed at it. The owner's branch `jason`
      (`db38e85`) found the gap; its fix defined the network in the user's
      `qemu:///session`, where `virt-install` (system) never looks, stopped on
      a second build under `set -e`, removed the shared network when any one
      VM was destroyed, and enabled libvirt's per-driver daemons on every
      build, which conflicts with a host running the single `libvirtd` - so it
      was not merged as it stood. And `build-vm.sh` installed with
      `--noautoconsole --wait -1`: an installer stopped at a prompt - a mirror
      it could not reach, most often - waited unseen; on the owner's host, 48
      hours before it was killed. *Fix:* `vm/lab-network.sh ensure` creates,
      starts and autostarts `nist-lab` in `qemu:///system` only if missing,
      called by both builders, and warns about forwarding and Docker's
      `FORWARD DROP`; `destroy` refuses while a guest uses it and
      `destroy-if-unused` keeps it then (`make destroy` uses the latter).
      `build-vm.sh` logs the installer's serial console and watches it: no
      new output for 20 minutes, or two hours in all, stops the build with
      the console's last lines and the likely causes, the VM left to
      inspect; `NIST_ROCKY_MIRROR` replaces the mirror. *Proven:*
      `tools/test-lab-network.sh` on a throwaway copy of the network
      (created, idempotent, removed; the real one refused while in use), and
      the hang reproduced with an unreachable mirror (`192.0.2.1`) and a
      four-minute threshold: the build stopped in 5 minutes, the console
      showing the installer's initqueue waiting on the network repository.

- [x] **7.18 Destroying left things behind, and nothing could remove a whole
      lab.** `build-vm.sh --destroy` undefined without `--tpm` and left the
      guest's libvirt logs; `byo-guest.sh destroy` left the logs too; neither
      the network nor the staged ISO nor the BYO base image was ever removed.
      *Fix:* each destroy removes the guest's disk, UEFI variables, TPM state,
      logs, host key and inventory entry; `vm/lab-teardown.sh` (`make
      teardown`) removes both labs, the stand-in SIEM, the network, the
      staged ISO and the base image, keeping only the inputs a rebuild needs
      (`.secrets/`, `iso/`, the BYO lab's secrets), and fails unless
      `tools/lab-residue.sh` then finds nothing. `make clean` no longer
      deletes the live inventory. *Proven:* the teardown of 2026-10-05
      removed five guests and the network, and `lab-residue.sh` found
      nothing; the owner's other libvirt networks were untouched.

- [x] **7.19 The labs assumed this laptop.** `byo-guest.sh` named Ubuntu's
      firmware files (`/usr/share/OVMF/OVMF_CODE_4M.ms.fd`), and so did the
      PCR 7 rehearsal, so no other distribution could build a BYO guest;
      `make all` assumed an Ansible already on `PATH` and ended with
      `sa-02-kernel-current` failing, since the first apply installs a kernel
      it does not boot; nothing said what a host needs. *Fix:* the BYO
      firmware is asked for by feature (Secure Boot, enrolled keys) and
      libvirt picks it from the host's firmware descriptors; the rehearsal
      finds its no-keys variable store the same way; `vm/host-check.sh`
      (`make host-check`, run by `make vm` and BYO builds) checks KVM,
      memory, the tools, the firmware and libvirt and prints the `apt`/`dnf`
      command; `make tools` builds the pinned Ansible, which every `make`
      target puts on `PATH`; `apply.sh --reboot` reboots the hosts that report
      a reboot owed and applies again, and `make apply` uses it. The first
      from-scratch run stopped at the host check for want of `uv`, which its
      installer puts in `~/.local/bin`, not on a plain shell's `PATH`; both
      scripts now look there. *Tested on Ubuntu 26.04 only*: the other
      distributions' paths come from libvirt's own descriptors and the
      package names from their repositories, not from a run.

- [x] **7.20 Getting into a hardened guest was a recipe, not a tool.** The
      RUNBOOK gave a `bash -c '. lib/ssh-env.sh; ssh -i .secrets/id_rsa ...'`
      line that fit the kickstart lab only. *Fix:* `tools/lab-ssh.sh HOST
      [COMMAND]` reads the address, user, key and `known_hosts` from the
      inventory and supplies the second factor; `tools/lab-console.sh HOST`
      attaches the serial console, naming the account and password file.
      *Proven:* both labs - `byo-rl9-02` and `rl9-cui-01` - answered a
      command through `lab-ssh.sh` with nothing typed.

- [x] **7.22 An install that cannot reach its mirror had no way to say why.**
      The owner's host hung; whether DNS, NAT, a firewall or the mirror was
      to blame could only be guessed. `~/ktistes` had found the
      systemd-resolved stub (`127.0.0.53`) breaking anything that copies
      `resolv.conf` into its own network - qemu user-mode networking,
      containers. The lab's guests use a libvirt NAT network instead, whose
      `dnsmasq` runs on the host, where the stub works; but `dnsmasq` itself
      is optional on Arch, and nothing checked it. *Fix:*
      `tools/diagnose-lab-net.sh` tests each layer on its own - the host's
      resolver, libvirt's `dnsmasq` for `nist-lab`, a DNS query sent to the
      guests' server (stdlib, no `dig`), NAT and Docker, the mirror, DNS
      inside a podman container - and names the failing one; the install
      watcher points at it; `host-check.sh` requires `dnsmasq` and prints
      `pacman` commands on Arch. *Proven* on the laptop: all six layers pass,
      the stub resolver included.

- [x] **7.23 Hardening a host needed a workstation full of tools.** Ansible,
      its collections, Python packages, poppler, uv - each installed on the
      host. *Owner decision 2026-10-05:* the control side in a container, on
      Ubuntu 26.04. *Fix:* `container/Containerfile` (Ubuntu 26.04 pinned by
      digest, `container/pin-base.sh` renews it; ansible-core 2.21.4 and the
      pinned collections) and `./nist`, which runs any command inside it as
      the operator, on the host network, with the repository, `~/.ssh` and
      the BYO lab directory mounted at their own paths - SELinux labelling
      off for the container, since relabelling `~/.ssh` would stop the
      host's sshd reading `authorized_keys`. CI builds the image and runs
      validate, the tests, catalog-check and the syntax checks inside it.
      *Proven* by `tools/test-container.sh`: the image builds, carries
      ansible-core 2.21.4, and passes validate, the 95 tests, catalog-check
      (poppler 26.01 reproduces the catalog) and both playbooks' syntax
      checks; CI green. The lab VMs still need the host's virtualisation
      (the hybrid is the next step, TASKS).
      *Then against a lab host, three defects:* (a) ssh inside took its home
      from the passwd entry, not `$HOME` - the image's uid 1000 is `ubuntu`,
      `/home/ubuntu` - so it never saw the mounted `known_hosts`, took every
      host key for unknown, and asked through `SSH_ASKPASS`; the askpass
      answers with the password, not "yes", and OpenSSH 10 asked again
      without end (a million times in four hours; ansible's 62 s become
      timeout was the only sign). `./nist` now mounts a passwd file with
      the operator's own entry and home, for any uid and either runtime, and
      `ansible.cfg` sets `StrictHostKeyChecking=yes` - every tool records the
      key before connecting, so an unknown one is refused at once, natively
      too. (b) The aborted connections earned sshd's `PerSourcePenalties`
      (OpenSSH 9.8+, on by default in the guests' 9.9): the host then reset
      every connection from the workstation, natively as well, for up to 10
      minutes ("Not allowed at this time" in `ssh -v`; RUNBOOK, *When you
      are locked out*). (c) `verify.sh` sent its setup steps to /dev/null
      under `set -e`, so a failure ended the run with no word; it now shows
      ansible's message. And the test's own apply check accepted an
      unreachable host (`failed=0` alone); it now needs `unreachable=0`, and
      an ad-hoc `ansible -b` check, with a `-vvvv` trace kept on failure, was
      added. *Proven:* `tools/test-container.sh byo-rl9-02` - SSH with both
      factors, sudo, `verify.sh` and `apply.sh --check` from inside: PASS;
      native `verify.sh` unchanged.

- [x] **7.24 A kickstart guest on a reused address could not be reached.**
      Kickstart guests take their address from DHCP, which hands addresses out
      again; the kickstart lab's `known_hosts` kept the key of an earlier guest
      at the same address. The from-scratch run's collector came up on `.137`,
      and the first apply stopped at "REMOTE HOST IDENTIFICATION HAS CHANGED".
      `build-vm.sh`'s wait for SSH insisted on a known key without recording
      the new one, so it failed for five silent minutes and then carried on
      as if SSH were up. `byo-guest.sh` had cleared the entry all along.
      *Fix:* the entry for the new guest's address is removed, the new key
      recorded once its sshd answers (a guest created moments ago on the
      isolated lab network), and the build stops with the console command if
      SSH never comes up. *Proven* by the from-scratch run that follows.

- [x] **7.25 A BYO rebuild could not start from an empty inventory.** After
      `make teardown` the inventory holds no host, and `release-run.sh byo`
      refused it as "not a BYO inventory" - so `release-run.sh byo
      --rebuild`, the step that fills it, could never run from nothing. The
      from-scratch run reached it and stopped. *Fix:* an empty inventory is
      accepted where the run builds the guests (BYO with `--rebuild`,
      kickstart always). `lab-from-scratch.sh --from STEP` resumes at a step
      after a fix, so what passed is not rebuilt. *Proven* by resuming the run
      at `byo-init`.

- [x] **7.26 `make tools` required uv.** The owner's second machine stopped at
      it. uv was a faster way to make the Ansible venv, and it brought its
      own Python - which is what ansible-core 2.21 needs on a control host
      whose `python3` is older than 3.12 (RHEL 9's is 3.9). *Fix:*
      `byo-lab-init.sh --tools-only` builds the venv with any Python >= 3.12
      that has `venv` (`python3`, `python3.14`, `python3.13`, `python3.12`),
      and with uv only where there is none; the host check asks for one or
      the other and names the package (`python3-venv`, `python3.12`).
      *Proven:* into an empty directory, without uv, Python 3.14's venv
      built ansible-core 2.21.4 with `ansible.posix` 2.2.2 and
      `community.general` 13.4.0.

- [x] **7.27 A host that could not reach the mirror could not say why.** The
      owner's Rocky 9 machine got curl timeouts for `dl.rockylinux.org`.
      `make iso` named that mirror outright and had no connect timeout; the
      diagnosis tested the mirror once, letting curl pick the address family.
      A CDN mirror answers over IPv6 too, and a host with an IPv6 route that
      carries nothing tries IPv6 first and times out. *Fix:*
      `diagnose-lab-net.sh` tests the mirror over IPv4 and IPv6 separately,
      reports a proxy setting, and names the broken-IPv6 case; `make iso`
      takes the mirror from `NIST_ROCKY_MIRROR` like the installer, fails
      after 20 seconds without a connection, and passes `NIST_CURL_OPTS`
      (`-4`). *Proven* on the laptop, IPv4 only: reported as the address
      family in use, not a failure.

- [x] **7.28 The diagnosis tested the host's path, not the guests'.** On the
      owner's Rocky 9 machine the host's own curl reached the mirror while
      the timeouts came from inside the lab. A guest goes out through the lab
      bridge and NAT, where firewalld, Docker or a VPN's MTU can stop it
      while the host is unaffected - and every layer but DNS was tested from
      the host. *Fix:* layer 7 of `diagnose-lab-net.sh` puts a throwaway
      network namespace on the lab bridge, at an address DHCP never hands
      out, and from there resolves the mirror through the guests' DNS
      server, fetches a small file, then 8 MB (a path MTU problem passes the
      first and stalls the second); it is removed afterwards, and a failure
      to set it up is reported as such rather than blamed on the network.
      *Proven* on the laptop: all three pass, nothing left behind.

- [x] **7.29 A host with no nameserver in resolv.conf left the guests no DNS.**
      On the owner's Rocky 9 machine `/etc/resolv.conf` (NetworkManager's,
      `/run/NetworkManager/resolv.conf`) listed no nameserver while the host
      resolved by another way. libvirt's dnsmasq forwards to resolv.conf's
      nameservers and to nothing else, so it answered every guest query
      REFUSED (rcode 5) and the install waited for a mirror it could not
      name. The same family as the faults found in the ktistes builder - a
      resolver that serves the host but not what reads its configuration -
      and the same host showed ktistes's other signature, an IPv6 path that
      resolves first and carries nothing (layer 5; the guests are IPv4 only).
      Layer 7 then also blamed the NAT, though its fetch had only failed to
      resolve. *Fix:* `vm/lab-network.sh ensure`, when resolv.conf lists no
      nameserver, gives the network a forwarder this host answers from - the
      first of systemd-resolved's stub, 127.0.0.1, ::1, then the servers
      resolvectl and NetworkManager know (IPv6 and an RA-advertised
      link-local included, the latter as a dnsmasq `server=` since libvirt's
      `<forwarder>` refuses a scoped address), each asked by the new
      stdlib `lib/dnsq.py`; `NIST_LAB_DNS` chooses instead. A changed
      forwarder is applied at once if no guest is on the network, else at its
      next start. `diagnose-lab-net.sh` layer 1 shows how the host does
      resolve and whether the network has its forwarder, and layer 7 retries
      the fetch with the address given, so DNS and the NAT are judged apart.
      *Proven* by `tools/test-lab-network.sh` on a throwaway network: an
      empty resolv.conf gets the stub as forwarder and the network's dnsmasq
      resolves the mirror through it; a scoped link-local and a plain address
      both define, and a second run changes nothing; with the real
      resolv.conf back the forwarders go. On the owner's Rocky 9 machine, 2026-10-06: a fresh `make all`
      installed, hardened and verified `rl9-cui-01` - 35 satisfied, 34
      partial, 0 not satisfied, 28 organizational; 351 checks, 0 failed, the
      same as the laptop's from-scratch run.

- [x] **7.30 An installer that gave up was reported as a stalled network.**
      With DNS fixed (7.29) the owner's Rocky 9 host got further: the
      installer stopped after two minutes and halted - `reboot: System
      halted`, its in-memory root remounted read-only. qemu stays up after a
      halt, so the watcher saw only silence, waited the 20 minutes, printed
      the last 25 lines (all systemd shutdown) and suggested network causes.
      The kickstart ends with `reboot`; a halt or power-off means anaconda
      gave up, and its reason is earlier in the console. *Fix:*
      `vm/build-vm.sh` stops as soon as the console shows a halt or
      power-off, and on any stop prints `tools/install-log.sh`, new: it cuts
      the console log where the shutdown began and shows the lines before
      it that name a fault (anaconda's and dracut's errors, a refused
      kickstart, a traceback, a repository or a name not reached), then the
      last lines before the shutdown. It takes a guest's name or any log, so
      it reads a log already left behind. *Proven* on a synthetic halted log
      and on a real log on the laptop; on the owner's host it named the
      cause, the truncated `install.img` of 7.32.

- [x] **7.31 A finished install was thrown away by an inventory refusal.** On
      the owner's Rocky 9 host the install completed (7.29 held) and the
      guest booted, then registration refused it: `inventory/hosts.yml`
      held hosts brought by the operator, and one inventory serves one lab.
      The check came only at registration, twenty minutes in, and a rerun
      refused because the domain existed - so the only way on was
      `--destroy` and a second install. *Fix:* `tools/inventory.py check
      NAME` answers the question without writing, and `vm/build-vm.sh` asks
      it in preflight, before anything is installed, naming the kickstart
      lab's own inventory (`NIST_INVENTORY=inventory/kickstart.yml`).
      A `build-vm.sh --resume` to adopt a finished install was added and
      then removed the same day at the owner's word: changes are proven by
      repeating fresh installs, and a resume path is code a fresh install
      never runs; the preflight check is what keeps a late refusal from
      happening (and 7.33 makes the right inventory the default). *Proven:*
      `check` refuses a kickstart host against the laptop's BYO inventory
      and accepts it for `inventory/kickstart.yml`.

- [x] **7.32 The installer's runtime image came from the mirror in one
      unretried transfer.** `tools/install-log.sh` named the halt of 7.30:
      dracut fetches `install.img` (about 1 GB) from the repository URL,
      and on the owner's Rocky 9 host the mirror closed the transfer early -
      `curl: (18) transfer closed with 741179392 bytes remaining to read`,
      then `Failed to find a root filesystem in .../install.img` and a
      halt. The next attempt fetched it whole, so the fault is intermittent
      and outside this host; dracut never retries it. *Fix:* the boot ISO,
      verified by `make iso` and attached by virt-install as a CD-ROM,
      already carries that image: `build-vm.sh` passes
      `inst.stage2=hd:LABEL=<the ISO's volume label>`, so the runtime image
      is read from the ISO and kernel, initrd and runtime come from one
      release; packages still come from the mirror, which dnf retries per
      package. Without a label it falls back to the mirror and says so.
      *Proven* on the laptop with a fresh install (`rl9-cui-09`, thrown
      away after): the kernel line carried
      `inst.stage2=hd:LABEL=Rocky-9-8-x86_64-dvd`, the runtime image was
      read from `sr0` (no `curl_fetch` in the console), and the install went
      on to fetch and configure its packages from the mirror. On the owner's Rocky 9 machine, 2026-10-06: a fresh `make all`
      installed, hardened and verified `rl9-cui-01` - 35 satisfied, 34
      partial, 0 not satisfied, 28 organizational; 351 checks, 0 failed, the
      same as the laptop's from-scratch run.

- [x] **7.33 The operator had to choose the inventory by hand.** The
      kickstart lab's hosts belong in `inventory/kickstart.yml`, but every
      tool defaulted to `inventory/hosts.yml`, so the operator had to export
      `NIST_INVENTORY` - and on the owner's Rocky 9 host, without it, a
      finished install was refused at registration (7.31). *Owner:* a
      setting every run needs belongs in the code. *Fix:* each lab's tools
      choose its inventory: the Makefile (the kickstart pipeline) and
      `vm/build-vm.sh` use `inventory/kickstart.yml`; `./apply.sh`,
      `./verify.sh` and the BYO lab's `env.sh` (`byo-lab-init.sh` adds the
      line to an existing one) use `inventory/hosts.yml`;
      `tools/release-run.sh` picks by the lab it is given;
      `tools/lab-ssh.sh` and `tools/lab-console.sh` take the inventory that
      lists the host named (`NIST_FOR_HOST`, `lib/inventory-env.sh`);
      `./apply.sh` and `./verify.sh` with no `hosts.yml` but a kickstart
      inventory point at `make apply` / `make verify`. `NIST_INVENTORY`
      remains an override, not a step. *Proven* on the laptop with nothing
      exported: the fresh `rl9-cui-09` install (7.32) registered in
      `inventory/kickstart.yml` and `build-vm.sh --destroy` found it there,
      leaving no orphan; `byo-lab-init.sh` added the line to the existing
      BYO `env.sh`, whose shell then resolves `inventory/hosts.yml` (kind
      byo); `tools/lab-ssh.sh rl9-cui-01` reached the hardened kickstart
      host with both factors; `make` resolves `inventory/kickstart.yml`.

- [x] **7.34 The lab needed the project's tools on the hypervisor host.** The
      lab scripts drove libvirt with `sudo virsh` and host files (the ISO
      staged by `sudo cp`, the serial log in `/var/log/libvirt/qemu`), so a
      lab host needed virt-install, Python and the rest - the host-tool
      defects of 7.21 and 7.26 among them. *Owner decision 2026-10-06:* the
      lab in the container too, the host only the hypervisor. A spike proves
      it can be: `tools/spike-container-libvirt.sh` drives the host's libvirt
      from the control-plane container through its socket alone - `./nist`
      mounts `/run/libvirt` and carries the operator's groups in (podman's
      keep-groups, docker's by number), and the image gains virt-install,
      libvirt-clients and cpio, its venv now last on PATH since virt-install
      runs `/usr/bin/env python3` and needs the system Python's gi. Three
      unknowns, each a check, PASS in one fresh run: (1) virsh inside
      reaches qemu:///system as the operator, no sudo; (2) the boot ISO
      uploaded into the default pool (`vol-upload`) and the repo's copy shown
      inside at the pool's path, virt-install reads kernel and initrd from
      it, injects the kickstart and uploads them itself, and the host's qemu
      boots the same path as the CD-ROM - the real kickstart installs, the
      runtime image from the CD-ROM, SSH on the installed guest; (3) the
      console is recorded through the socket across the installer's reboot -
      the host's serial log cannot: libvirt truncates it at every start.
      The recorder is `tools/console-record.sh`: existing tools, `virsh
      console` under util-linux `script`; its test,
      `tools/test-console-record.sh`, boots a diskless guest from the ISO and
      restarts it twice, in minutes. Four defects found on the way, each from
      the test's evidence: a console asked for before the guest's terminal
      exists fails ("PTY device is not yet assigned") and was not retried;
      `pkill -f` matched the shell that ran it; `script` with a pipe for
      input waits for that to end, not for its child, so a failed session
      sat recording nothing; and the `sleep` feeding that pipe is `script`'s
      child too, so "no child left" never held. Sessions are now watched by
      their own pid - a live child other than that `sleep` - and ended with
      their whole process tree when the domain id changes. A first
      recorder, in Python with a non-blocking stream and no event loop,
      attached and never read: the serial buffer filled and the guest's
      kernel froze half a second into boot. `./nist` also runs under
      `--init`: as PID 1 a command ignored SIGTERM and outlived its caller;
      and as root (the owner's Rocky 9 shell) it maps no user - podman's
      keep-id is for rootless runs only and is refused otherwise - proven by
      `sudo ./nist` reaching qemu:///system with the full toolset. Seen and
      left open: the direct-kernel boot prints OVMF's "Secure boot image
      verification failed" yet boots with Secure Boot enabled; a native
      install's installer boot is to be compared, recorded by
      `tools/console-record.sh` - the host's log cannot show it, truncated
      at the restart. *Next:* the lab
      scripts move onto the socket (TASKS).

- [x] **7.35 Nothing installed a bare-metal host.** The goal is an operator
      hardening their own bare-metal hosts; the kickstart reached only lab
      VMs (virt-install injected it; the disk was hard-wired to `vda`), and a
      host without a TPM kept its LUKS key on the disk beside the data.
      *Owner decisions 2026-10-06:* new installs first; a spare machine
      (UEFI, no TPM, BMC virtual media, DHCP) for proof; without a TPM, the
      passphrase at the console at every boot (ODP-REVIEW I5). *Fix:*
      `install/` - how Rocky 9 gets onto a machine, lab guest or bare metal:
      the kickstart moved there from `vm/`; `install/render-kickstart.sh`,
      the one renderer (it renders what `build-vm.sh` rendered inline, byte
      for byte), takes the disk the install may wipe; `install/iso.sh`
      writes it into the Rocky 9 boot ISO for one machine, wholly in the
      control-plane image (it re-enters itself through `./nist`) with
      existing tools - ksvalidator (pykickstart, now in the image),
      `openssl passwd -6` for the admin password's hash, xorriso to add the
      kickstart and rebuild with the BIOS, UEFI and GPT boot setup replayed,
      mtools to edit the UEFI boot image in place, implantisomd5. Lorax's
      mkksiso does the same, but Rocky 9's needs a loop device - root - and
      Ubuntu does not package it. The disk is a `/dev/disk/by-id/` path, so
      on another machine the install finds none and stops; the default boot
      entry is "Install", not a media check; `--console` picks where the
      installer and later passphrase prompts appear (the installer carries
      its `console=` settings into the installed system, and the last one is
      where systemd asks). `tools/probes/hardware.sh` reports a machine's
      firmware, Secure Boot, TPM and disks by id beforehand. The role, with
      no TPM, stages the key in RAM only and writes `none` to crypttab, so
      boot asks; `mp-09-luks-tpm-bound` there requires every LUKS volume
      open with a generated unlock unit that names no key - the effective
      state boot will use. *Proven* by `tools/rehearse-baremetal.sh`, fresh:
      a guest booted from the ISO alone (UEFI with Secure Boot, no TPM, disk
      by id) installed itself, took SSH with the run's key, was applied
      through `./nist` (259 ok, 154 changed, 0 failed), stopped at its next
      boot for the passphrase until the console typed it (once - systemd
      reuses it for the second volume), and assessed 35/34/0/28, 351 checks,
      0 failed, both mp-09 checks passing; nothing left behind. And
      `vm/build-vm.sh` through the moved renderer: a fresh install
      (`rl9-cui-09`, 163-line kickstart, validated) to SSH, registered in
      `inventory/kickstart.yml`, destroyed with no orphan. On the spare
      machine: pending (TASKS B1, B2).

- [x] **7.36 One-off proofs and snapshots retired.** *Owner decision
      2026-10-07:* the tool runs only in its container, and host-bound tools
      that only proved closed defects are retired rather than ported. Gone
      from the tree, each last held by commit `1195ace` (rerun from there:
      `git worktree add /tmp/at-1195ace 1195ace`): the PCR 7 recovery, GRUB
      edit and GRUB pre-flight, LUKS rotation and LUKS staging, log rotation,
      POA&M spreadsheet and authored-plans rehearsals; the pending-kernel
      stager; the SSH idle-session test; the foreign-receiver and
      collector-attribution proofs with the stand-in SIEM
      (`vm/siem-container.sh`, which nothing else used); the workstation and
      lab guard tests; assessor parity; the probe experiments (`tools/probes/`
      keeps `6b-evidence`, which every hardening cycle runs, and `hardware`).
      Their DEFECTS entries stand as the record of what they proved.
      `vm/byo-snapshot.sh` goes too: a snapshot revert is a shortcut a fresh
      build does not need, and it alone needed host file access the
      container cannot have (libvirt has no API for vTPM state). The release
      run now rebuilds every BYO guest from the stock image (no `--rebuild`
      flag: always), `byo-guest.sh` saves no `fresh` snapshot, and
      `harden-cycle.sh` loses `--snapshot`. The rest of the container-only
      work is TASKS C2-C6.

- [x] **7.37 The tool ran on the host.** *Owner decision 2026-10-07:* the tool
      runs only in its container; the host needs podman or docker and, for
      the lab, the hypervisor - nothing else (TASKS C2-C5). Every workstation
      entry point enters the control-plane image by itself: one line,
      `lib/container.sh` (and the same for the Python tools; the Makefile
      re-runs any target through `./nist` - only `make report`, which opens a
      file in the host's browser, stays outside). *Secrets (C3):* an
      ansible-vault file per inventory, `inventory/NAME.vault.yml`, written by
      `tools/vault.sh` (asked without echo, or `--from DIR` for automation)
      and read as a second inventory source; the vault password asked once
      per run and kept in the container's own `/dev/shm`, or named by
      `NIST_VAULT_PASSWORD_FILE`. Ansible answers sudo and the SSH password
      factor itself (`ansible_password`, handed to ssh through shared
      memory); the askpass scripts and every exported password are gone, and
      `tools/inventory.py tidy` migrates inventories that carried the old
      environment lookups. *Host tooling retired (C4):* the lab venv, uv,
      `make tools`, `tools.sh`, `env.sh`'s secrets (it now names paths only);
      `vm/host-check.sh` asks libvirt (KVM, Secure Boot firmware, swtpm, the
      pool, memory) and names the host's packages. *The lab onto the socket
      (C5):* no `sudo` in a workstation script - ISOs, base images, seeds and
      disks are pool volumes (`vol-upload`, backing volumes, `vol-clone`),
      consoles are recorded by `tools/console-record.sh`, residue and
      teardown work through the API (a directory volume - the retired
      snapshot tool's TPM state - is emptied by making it a temporary pool).
      `vm/build-vm.sh` now installs a guest from its own install ISO,
      `install/iso.sh`'s, booted as a CD-ROM: the media a bare-metal machine
      gets, ejected and deleted after (it holds the password hash). The one
      privileged tool is `sudo tools/diagnose-lab-net.sh` (`NIST_PRIVILEGED`,
      a privileged container for network namespaces and NAT rules). Found on
      the way: an `awk` that exits at its first match, reading a virsh
      listing under `pipefail`, let virsh die of SIGPIPE writing the listing's
      last line, and `set -e` ended `build-vm.sh` without a word - the guest
      installed, never registered; every such awk now reads to the end. And
      `./nist` mounts the host's own resolv.conf, os-release and resolver
      files under `/host`, since the container's are podman's. libvirt's own
      per-domain logs in `/var/log/libvirt/qemu` are out of the container's
      reach and stay with libvirt, which rotates them. *Proven:* host-check,
      the lab-network test (12) and the console-recording test in the
      container; a fresh `vm/build-vm.sh` install through the socket to SSH,
      its ISO deleted; `tools/lab-from-scratch.sh`: teardown left nothing,
      `make all` built and hardened the kickstart CUI host (35/34/0/28, 0 of
      351 failed) and the collector (36/33/0/28, 0 of 351), and
      `byo-lab-init.sh` migrated the BYO lab directory (vault created; venv,
      collections, tools.sh and askpass removed). Then, from `b2e6259`: the
      BYO release run - three guests rebuilt from the stock image, cycled
      with every secret from the vault - PASS, the results identical to the
      last native run (byo-log-01 and byo-rl9-01 34/30/5/28, 9 failed, the
      stock layout's known limits; byo-rl9-02 35/33/1/28, 2), and
      lab-from-scratch ended with no orphan; the bare-metal rehearsal through
      the vault - the ISO's admin password from it, ansible answering every
      factor, the no-TPM reboot stopping for the passphrase - PASS,
      35/34/0/28, 0 of 351 failed; `tools/test-container.sh byo-rl9-02` PASS
      (10/10), its ad-hoc check now through `lib/ssh-env.sh` as every tool
      runs ansible: a bare `./nist ansible` has no vault, offered no
      password for the second factor, and was refused (one faillock strike,
      aged out). On the owner's Rocky 9 machine, the first RHEL-family run
      of the container-only tool (2026-10-12): `./nist make all` built,
      hardened and verified rl9-cui-01 - 35/34/0/28, 0 of 351 failed - with
      only the hypervisor and podman on the host.

- [x] **7.38 The boundary was invisible, and `python3` and `make` were still
      host tools.** Each script entered the container by itself, so
      `./apply.sh` looked like a host script, and `tools/inventory.py` needed
      the host's `python3` to read the lines that hand it over (`make`, the
      host's `make`). The owner asked why they still ran outside. *Fix:*
      `./nist` is the one command run on the host, with subcommands - `apply`,
      `verify`, `inventory`, `vault`, `iso`, `lab-ssh`, `lab-console`,
      `build-vm`, `host-check`, `teardown`, `residue`, `sudo ./nist diagnose`
      and the rest (`./nist help`); `./nist make TARGET` and any program in
      the image (`./nist ssh-keygen`) as before. The docs and every hint a
      script prints use these forms; the scripts keep their own entry line
      as a safety net only. A missing command is named plainly (catatonit,
      the init, said "failed to exec pid1"); `~/.ssh` is made if missing,
      since a key generated into an unmounted one went with the container.
      *Existing keys (the owner's question):* a host's key is any file under
      `~/.ssh` (`--key ~/.ssh/NAME`) or one the operator's SSH agent holds
      (`--key agent`: `./nist` hands the agent's socket to the container,
      so a private key kept elsewhere or on a hardware token never enters
      it). `./nist inventory add` and `./nist iso` refuse a key the role's
      FIPS policy will reject - anything but RSA >= 3072 and ECDSA P-256/384
      - instead of letting it lock the admin out at the first apply.
      *Proven:* `./nist help`; `./nist inventory show`, `./nist host-check`,
      `./nist verify --host byo-rl9-02` (PASS) from the host; with a
      throwaway agent: its keys seen inside, an ed25519-only agent and an
      ed25519 key file refused, an RSA-3072 agent key accepted (no key file
      written to the inventory), `./nist iso --key agent` built.

- [x] **7.39 In the container, the lab network could lose a DNS forwarder it
      had.** On the owner's Rocky 9 host the forwarder for `nist-lab` (7.29)
      was found natively; in the container there is no nmcli or resolvectl,
      only the resolver files, and if none of them names a server that
      answers, `lab-network.sh ensure` stopped - though the network already
      forwarded somewhere that worked. *Fix:* it keeps the forwarder the
      network has, and says so; it stops only when there is none.
      `NIST_LAB_DNS=IP` still chooses. *Proven* by `./nist test-lab-network`
      (13/13): a mirror name nothing resolves stands in for a host whose
      resolver the container cannot see, and the forwarder stays.
- [x] **7.40 A reinstalled machine was refused for its new host key.** After a
      fresh install the host has new SSH host keys; the one recorded for its
      address made StrictHostKeyChecking refuse it ("REMOTE HOST
      IDENTIFICATION HAS CHANGED"), and the operator had to run `ssh-keygen
      -R` by hand. *Fix:* `./nist inventory add` - the moment a host is
      trusted - forgets the key recorded for the address in the file its
      connection uses (`.secrets/known_hosts`, or `~/.ssh/known_hosts`), and
      ssh-keygen's `.old` copy holding it, and says so; the next connection
      records the current key. *Proven* on a TEST-NET address with a planted
      entry: forgotten, no `.old` left.
- [x] **7.41 The reference run left 03.03.05c to the operator.** `make all`
      built, hardened and assessed the CUI host alone; its collector was a
      second step (`make vm-log`, `make pki`, `make apply`, `make verify`)
      that only `tools/lab-from-scratch.sh` took. An operator who ran the
      reference build as documented - as the owner did on a Rocky 9 host on
      2026-10-12 - got a lab with nowhere to forward audit records, so
      cross-repository correlation (03.03.05c) could only be MANUAL, and the
      forwarding path (TLS, both ends authenticated, the collector's
      listener) went unexercised. The reference run exists to show
      everything a host can. *Fix:* `make all` is host-check, catalog,
      secrets, ISO, the CUI VM, the collector, the lab PKI, apply, verify;
      lab-from-scratch drops its separate collector step, and the docs say
      what the reference lab is. *Proven* 2026-10-12 on the Ubuntu laptop by
      `./nist make destroy && ./nist make all`, all in the container: both
      guests built, applied (failed=0, then settled at changed=1 and 2), and
      verified 0 of 351 failed each - rl9-cui-01 36/33/0/28 with
      `au-05-forward-established` and `au-05-audit-trail-forwarded` passing,
      rl9-log-01 35/34/0/28 with `au-05-collector-receiving` passing.
- [x] **7.42 A new lab guest's firmware hangs on its first boot, and qemu
      then crashed.** Three of seven builds on 2026-10-12 on the Ubuntu
      laptop stopped a minute in: the firmware printed nothing past its
      screen setup, and virt-install, which reports any stop as the end of
      the install, made build-vm say "install finished" and wait five
      minutes for an address. *Evidence:* `sudo ./nist vm-logs NAME` (new;
      libvirt's and swtpm's logs, mounted read-only) showed `shutting down,
      reason=crashed`; systemd-coredump held a qemu SIGSEGV for each, all in
      its SATA ATAPI emulation (`ide_atapi_cmd_reply_end` ->
      `ide_transfer_start_norecurse`), qemu 1:10.2.1+ds-1ubuntu3.2. The swtpm
      log was clean; the host kernel logged nothing from KVM. The segfault
      was the end of a hang: `./nist test-cdrom-boot` (new) boots fresh
      guests from the Rocky boot ISO and counts those that never reach GRUB.
      With an emulated TPM, about half of first boots hang, printing nothing,
      on SATA and virtio-scsi alike (7/10, 7/10; tpm-tis 6/8; no NIC 3/6;
      still hung after 300 s), and none without a TPM (0/6). Fresh firmware
      variables with the TPM state kept hang (3/6); a fresh TPM state with
      the variables kept does not (0/6); a guest's later boots after a hung
      first one do not (7/7). Booting a stripped guest first to initialize
      the variables ("priming") cut it to 1/10 but did not end it, and was
      dropped. OVMF 2025.11-3ubuntu7.3, swtpm 0.10.1. *Fix:* build-vm
      requires `anaconda` on the console before it calls an install
      finished; the install ISO is a virtio-scsi CD-ROM, out of the ATAPI
      code qemu crashed in; and when the console shows no `BdsDxe` 45 s into
      an attempt, it stops the guest, removes its definition keeping its
      firmware variables, deletes its empty disk and runs virt-install again
      under the same name - libvirt reuses the variable store - at most three
      attempts, each a fresh install. Open upstream: the firmware hang
      itself. *Proven* 2026-10-13 by `./nist make destroy && ./nist make
      all`: both guests installed from the virtio-scsi CD-ROM, applied
      (failed=0, settled at changed=1) and verified 0 of 352 failed. The
      retry itself the same day: rl9-log-01's firmware hung on its first
      boot, build-vm said so and booted it again, and attempt 2 installed.
      Not seen on the owner's Rocky 9 machine: its builds of 2026-10-06,
      10-12 and 10-13 each booted the firmware on the first attempt (the
      10-13 ones by `grep -c 'Starting install'` in each build's
      virt-install.log, which an attempt appends to: 1 and 1) - so far, the
      laptop's Ubuntu qemu, OVMF and swtpm alone. Every component differs:

      | | Ubuntu laptop (hangs) | Rocky 9 machine (does not) |
      |---|---|---|
      | qemu | 1:10.2.1+ds-1ubuntu3.2 | qemu-kvm 10.1.0-17.el9_8.5 |
      | OVMF | 2025.11-3ubuntu7.3 | edk2-ovmf 20241117-8.el9 |
      | swtpm | 0.10.1+ds-1ubuntu3 | 0.8.0-2.el9_4 |
      | libvirt | 12.0.0-1ubuntu5.5 | 11.10.0-12.7.el9_8 |

      Isolated further on the laptop, 2026-10-14, 8 fresh guests each with a
      TPM (`./nist test-cdrom-boot scsi 8 ...`): Rocky 9's own OVMF
      (edk2-ovmf 20241117, from its mirror, `--firmware rocky`) hung 6/8, so
      the firmware version is not it; swtpm's `null` profile in place of
      0.10's default-v1 (`--tpm-profile null`) hung 5/8, so the profile is
      not it; the host's OVMF without Secure Boot (`--firmware nosb`) hung
      1/8, against 5-7 of 8 for every Secure Boot build. The Secure Boot
      builds run their variable store in System Management Mode, which the
      plain one does not use: the suspects left are this host's KVM SMM
      handling (kernel 7.0 here, 5.14 on the Rocky machine), qemu 10.2 and
      the swtpm 0.10 binary - none of which the lab can swap without
      changing the host. The build retry stands.

      The cause, 2026-11-17, found on a third host. The owner's server is
      Ubuntu 26.04 as the laptop is, with the same packages (qemu
      1:10.2.1+ds-1ubuntu3.3, OVMF 2025.11-3ubuntu7.3, swtpm
      0.10.1+ds-1ubuntu3, libvirt 12.0.0-1ubuntu5.6), another Intel CPU and
      kernel 7.0.0-34 (the laptop 7.0.0-43), and it hangs more than the
      laptop does. New guests left alone, by `./nist test-cdrom-boot scsi
      8`: 8 of 8 with a TPM and 0 of 6 without; with a TPM, 6 of 6 on the
      host's OVMF without Secure Boot (the laptop 1 of 8) and 7 of 7 on
      Rocky 9's edk2-ovmf 20241117. So it needs neither Secure Boot nor
      this firmware, only the TPM. One guest booted eight times hung on
      boots 1 and 2 and reached GRUB in 6 to 7 s on boots 3 to 8, whether
      its TPM state was kept (`--reuse`) or fresh each time
      (`--fresh-tpm`): the third boot is the first that works, and the
      build made three attempts. In the lab's builds there the first
      attempt hung on 3 of 4 guests and a retry on 2 of 5, and both guests
      of one `make all` installed on their third.

      A hung guest's first CPU runs at 100 %, three quarters of that
      outside the guest, in qemu and the kernel - a polling loop of I/O
      exits; its second CPU has done nothing; swtpm has used a tenth of a
      second in a minute and a half and sits idle; and qemu has no `worker`
      thread. qemu's TPM backend hands each command to its thread pool
      (`backends/tpm/tpm_backend.c`), and the pool has its first worker
      made by qemu's main loop (`util/thread-pool.c`, `spawn_thread`: "ask
      the main thread to create one"). The command is waiting for the main
      loop, and the loop is asleep. Waking it ends the hang. Three hung
      boots whose registers were read through qemu's monitor reached GRUB
      about five seconds after the reading - at 44 s, GRUB at 49 s; at 10 s,
      at 14 s; at 45 s, at 51 s - between boots that hung when left alone.
      `./nist test-cdrom-boot --kick S` does it on purpose and without the
      monitor's taint, asking libvirt for the guest's block statistics
      (`virsh domstats --block`, read-only) every S seconds until GRUB
      shows: new guests on the server, 0 of 8 hung asked every 5 s (GRUB at
      15 to 24 s) and 0 of 8 every 2 s (GRUB at 9 to 12 s), each boot
      taking two to four questions; on the laptop the one boot of ten that
      stalled that evening reached GRUB at 24 s, asked at 20 s.

      Upstream has since fixed two faults of this kind. From 10.2 qemu's
      main loop watches its file descriptors through io_uring ("aio-posix:
      integrate fdmon into glib event loop"; in v10.2.0, not in v10.1.0).
      In that loop, work a CPU thread queued while it emulated a device
      access did not wake it ("aio-posix: notify main loop when SQEs are
      queued"), and a completion that arrived while the loop was
      submitting went unnoticed until its next wake-up ("fdmon-io_uring:
      check CQ ring directly in gsource_check") - "a bit hard to detect, as
      it also relies on the ppoll loop not waking up for other activity",
      the first of them says, and a firmware's first seconds have no other
      activity. Both went into qemu master on 2026-02-23 and are in v10.2.2
      and v11.0.0, not in v10.2.1 (GitHub's compare of the tags). Ubuntu
      26.04 has no qemu with them (Launchpad and the packages' source,
      read 2026-11-18): `qemu` 1:10.2.1+ds-1ubuntu3.3 and `qemu-hwe`
      1:10.2.1+ds-1ubuntu4.4 in its updates carry neither change, in the
      source or in a patch; the uploads waiting in proposed (ubuntu3.4,
      ubuntu4.5) name neither in their changelogs; and its backports hold
      no qemu. Ubuntu 26.10's 1:11.0.3 has both. A search of Ubuntu's
      bugs for qemu, swtpm, edk2 and libvirt found no report of the hang,
      and the owner filed one on 2026-11-23: Launchpad bug 2175639, against
      Ubuntu's qemu (TASKS S2). The Rocky 9 machine's qemu-kvm 10.1.0
      predates the io_uring loop.
      Not shown here: that a qemu with those two commits does not hang -
      that takes another qemu on the host.

      *Fix:* until the console shows BdsDxe, `vm/build-vm.sh` asks libvirt
      for the guest's block statistics every two seconds and logs how long
      the firmware took and how often it was asked; the stop-and-retry
      after 45 s stays as the fallback. *Proven* on the server at
      `024bf8f` by `./nist make destroy && ./nist make all`: both guests'
      firmware reached its boot manager on the first attempt, in 10 and
      11 s, each asked four times - "the firmware reached its boot manager
      within 10 s, after qemu was asked 4 time(s)" - where the two `make
      all` before it had made five retries for their four guests; apply
      `failed=0`,
      the second apply `changed=1`; sc-rl9-cui-01 36/33/0/28 and
      sc-rl9-log-01 35/34/0/28, 0 of 354 checks failed. Open: Ubuntu's
      qemu, and a BYO guest's first boot, which is not asked (TASKS S2).
- [x] **7.43 03.14.02 claimed more than the host does, and the ClamAV opt-in
      could not have worked.** 03.14.02 was classed technical, but statement
      c.1 asks for real-time scanning of files from external sources as they
      are downloaded, opened or executed; fapolicyd acts on execution only and
      ClamAV's timer is a scheduled scan, so a working ClamAV would have
      reported PASS for a requirement the host only partly meets. Its scope
      also claimed on-access scanning nothing configures. The opt-in (4.2's
      reversible path) installed `epel-release`, enabling all of EPEL, under
      `failed_when: false`; the repository checks would then report EPEL as
      unauthorized, since nothing declared it. `si-02-freshclam-enabled` asked
      `rpm -q clamav-update`, a name clamav-freshclam only provides.
      `sr-03-all-packages-signed` asked only whether a package is signed,
      while 03.17.03's scope claimed an authorized key - rpm accepts any
      imported key - and the role's provenance scan read SIGPGP alone, so it
      counted every RSA-signed package unsigned. And in the reference lab,
      opted in, EPEL's ClamAV 1.4.6 could not verify its databases under FIPS:
      `ERROR: Verification: Can't allocate memory` (MD5, refused in FIPS mode;
      ClamAV 1.5 added FIPS-capable signatures), then a day's CDN cool-down
      from freshclam's retries; `si-02-signatures-fresh` failed on both hosts.
      *Fix* (owner decisions ODP-REVIEW I6, 2026-10-12): 03.14.02 is partial,
      real-time scanning on download and open in its residual. EPEL is scoped
      to ClamAV's four packages by a repository file the role writes
      (`includepkgs`, `gpgcheck=1`, the EPEL 9 key shipped in the role and
      imported only at its fingerprint, `nist_epel_baseurl` for an internal
      repository), taken only when the repository offers ClamAV at
      `nist_clamav_min_version` (1.5) or later - asked read-only first;
      below it nothing is added and the apply says why. `authorized-repos.d`
      and `authorized-signers.d` declare the suppliers, as
      `authorized-ports.d` does ports; the repository checks and a new
      `sr-03-signers-authorized` read them. Opted-in failures are failures;
      no clamd. The kickstart lab opts in once EPEL ships 1.5.
      `tools/probes/freshclam.sh` shows what a host's freshclam meets.
      *Proven*: the scoped path on rl9-cui-01 and rl9-log-01 (EPEL limited,
      key pinned, all four supply-chain checks and the repository checks
      passing with EPEL declared); the FIPS failure by the probe; then, on
      2026-10-13, a fresh `make all` with the final change - rl9-cui-01
      36/33/0/28 and rl9-log-01 35/34/0/28, 0 of 352 failed, 03.14.02
      reported partial - and `./nist apply --check` asking for ClamAV, which
      found EPEL's 1.4.6, said why it would not take it and added nothing;
      97 unit tests, including declared and undeclared repositories and
      signers.
- [x] **7.44 `./nist lab-ssh` could not log in from the container.** It wrote
      a one-run askpass script into /dev/shm and pointed SSH_ASKPASS at it,
      but a container's /dev/shm is mounted noexec (podman and docker
      alike): ssh could not run it, offered no password, and the hardened
      host refused the login ("Too many authentication failures"). *Fix:* the
      executable part is `lib/askpass.sh`, from the repository; it prints the
      password from a 0600 file in /dev/shm named by NIST_ASKPASS_FILE, which
      is only read and goes with the container. *Proven*: the file prints the
      lab password (compared offline), then one login to rl9-cui-01.
- [x] **7.45 On a hypervisor the lab shares, its teardown would have deleted
      what is not its own.** The lab took the same names on every host - the
      network `nist-lab`, libvirt's pool `default`, guests `rl9-*` and
      `byo-*` - and `./nist make teardown` and `./nist residue` looked
      through every pool for them. Found before it did harm, when the owner
      decided (2026-11-17) to run the lab on a server that also carries
      another lab's guests: nothing says whose a guest or a volume is, and
      theirs can have the lab's names. *Evidence:* `tests/test_lab_env.py`
      runs the real teardown, residue and destroy scripts against a
      stand-in hypervisor that carries another lab. On the scripts before
      the change, teardown deleted that lab's Rocky boot ISO and
      GenericCloud base image from `default`, the disk of its guest named
      `rl9-cui-01`, and a `byo-*` volume from a third pool. *Fix:* a
      namespace: one line, `namespace = sc`, in an untracked `lab.conf`
      beside `./nist`, read by every lab script through `lib/lab-env.sh` -
      nothing to export, no command changed. With it the guests are
      `sc-rl9-*` and `sc-byo-*`, the network `sc-lab` on `sc-br0` with the
      subnet unchanged, and the volumes in a pool of the lab's own, `sc`,
      which libvirt makes with its directory on the first build. A guest is
      the lab's only by the prefix or by sitting on the lab's network, and a
      volume only by being in the lab's pool, which goes last, once empty;
      a name outside the namespace is refused, and so is the portability
      host, which wants a second network. Without `lab.conf` nothing
      changes. No lab script names a network, a pool or a guest prefix
      itself any more. `./nist residue --others` lists what on the host is
      not the lab's, so a teardown can be shown to have left it alone
      (docs/LAB.md, *A shared hypervisor*). *Proven* on the owner's server,
      2026-11-17, beside the other lab's six guests and with nothing
      changed on the host - no sudo, no package, no daemon restarted:
      `./nist make all` twice (7.47, 7.48), `./nist make destroy` between
      them taking the two guests and the network and leaving the pool; the
      BYO lab (7.49, 7.50); the boot tests of 7.42; then `./nist teardown --yes` with five guests up: "PASS: nothing
      of the labs is left" - no `sc-` guest, network or pool, and the
      pool's directory gone - and `./nist residue --others` the same 14
      lines before and after it: the other lab's six guests, libvirt's
      `default` network, and its pool with its six volumes. What stays is
      in the home of the user who ran it (docs/LAB.md), and 7.53.
      On the laptop, the same day: without a namespace `./nist residue` and
      `./nist host-check` read as on main, and `./nist test-lab-network`
      (13/13) and `./nist test-console-record` pass; in a throwaway
      namespace `t7` residue saw none of the laptop's own lab, the console
      and CD-ROM boot tests made and used the pool `t7`, and `./nist
      teardown` removed it and nothing else - `./nist residue --others`
      the same 35 lines before and after. 23 unit tests. Not yet built:
      the laptop's lab without a namespace (TASKS S1).

      The commits cited for the runs of 2026-11-17 (7.42, 7.48, 7.50,
      7.51; TASKS S3) are the published ones. Before its first push the
      branch was rebuilt once, commit by commit: the server's name taken
      out of one commit message and out of `TASKS.md` as it stood in the
      first sixteen commits, and the stand-in hypervisor of
      `tests/test_lab_env.py` given names of its own. So a run directory
      kept on the server names its commit as it was then: `4cc3905` is
      `e7724c3` here, `cfeefbb` `6d2e083`, `324672c` `1302034` and
      `cf62661` `024bf8f`. Between each of those commits as it ran and
      as it is published, those two files differ and nothing else - no
      script, role, check, playbook or catalog file.
- [x] **7.46 No guest with an emulated TPM could be made on the laptop.** From
      2026-10-16 every such build stopped in swtpm_setup: "Need read/write
      rights on statedir /var/lib/swtpm-localca for user tss". LAB.md called
      it Ubuntu's packaging and prescribed a chown of the directory. It is
      not the packaging. The laptop has no `/etc/libvirt/qemu.conf` - only
      `qemu.conf.dpkg-dist`, identical to the file the installed package
      ships - so libvirt runs swtpm as `tss`, its built-in default, while
      swtpm-tools gives the directory to `swtpm`, the user the packaged
      qemu.conf names. A stock Ubuntu 26.04 agrees with itself: on the
      owner's server every TPM guest the lab made on 2026-11-17 started its
      emulator with nothing changed on the host. And the chown does not
      last: systemd-tmpfiles put the packaged owner back. *Fix:*
      `vm/host-swtpm.sh`. `check` (read-only; exit 1 on a mismatch) compares
      the user qemu.conf names, or `tss` without one, with the directory's
      owner and with the tmpfiles line that will own it at the next boot.
      `sudo vm/host-swtpm.sh fix` writes
      `/etc/tmpfiles.d/swtpm-tmpfiles.conf` naming libvirt's user - under the
      packaged file's name, so it replaces that line - or removes it once
      the two agree without it; it edits no libvirt file and never restarts
      libvirtd. With `./nist diagnose` and `./nist vm-logs` it is the third
      place the toolkit asks for sudo (owner decision 2026-11-17: a change
      to the workstation is a committed script, never made by hand).
      *Proven* on the laptop, 2026-11-17: check failed; fix; check passed,
      and passed again after `systemd-tmpfiles --create`; three TPM guests
      then started where swtpm_setup had refused. Not run: the removal of
      the override, which needs qemu.conf back - whether to restore it is
      the owner's to decide (TASKS S4).
- [x] **7.47 `make iso` failed on a new host once Rocky 9.9 was out, and the
      lab had been on 9.9 since that day.** The first `./nist make all` on
      the owner's server (2026-11-17) ended at the ISO: 404 for
      `9/isos/x86_64/Rocky-9.8-x86_64-boot.iso`. The mirror's `9/` follows
      the newest minor release, so the boot ISO of the one before leaves it
      when the next is published; a workstation that already held the ISO
      never asked. *Fix:* the ISO is fetched from its release's own
      directory beside `9/` (`.../9.9/isos/x86_64`), then from the vault
      (`dl.rockylinux.org/vault/rocky/VERSION`), where old releases stay,
      and is kept only if its SHA-256 is the one in that directory's
      CHECKSUM. The next build showed that only the ISO had been 9.8: the
      installer and every `dnf` after it take their packages from `9/`, and
      the guests installed from the 9.8 ISO reported "Rocky Linux release
      9.9". Owner decision the same day: the lab is 9.9, what a host that
      applies its updates runs. `ISO_VERSION` in the Makefile says so, and
      the four scripts that read the ISO name it (`vm/build-vm.sh`,
      `install/iso.sh`, `tools/test-cdrom-boot.sh`,
      `tools/test-console-record.sh`). `nist_supported_minor_version` in the
      role's defaults says 9.9 too; nothing reads it. `sudo ./nist diagnose`
      asked `9/` for 8 MB of the same 9.8 ISO, from inside the lab network,
      to tell a path MTU problem from a blocked NAT: it got the 404 and
      called a sound network "a path MTU problem (a VPN or tunnel on this
      host)". It asks for the installer's image now
      (`BaseOS/x86_64/os/images/install.img`, `.treeinfo`'s stage2), a name
      every minor release has. *Proven* 2026-11-17: on the owner's server
      9.8 and then 9.9 each fetched from its own directory, checksum OK,
      and the lab built from each; the vault on the laptop, by
      `NIST_ROCKY_MIRROR` set to a directory that does not exist and
      `./nist make iso ISO_VERSION=9.8` - 404, then the vault's copy,
      checksum OK and identical to the one from the release directory; the
      diagnosis on the laptop - that FAIL and exit 1 before, with every
      other layer ok, and "every layer works" after. What 9.9 changed in
      the hosts is 7.48.
- [x] **7.48 On Rocky 9.9 Wazuh's manager did not start: fapolicyd had not
      yet trusted its package.** The first reference lab built on 9.9 (the
      owner's server, 2026-11-17) ended its apply with `failed=2`: "Unable
      to start service wazuh-manager" on both hosts, in the third play; the
      overlay itself had applied. *Evidence:* `./nist probe wazuh` (extended
      for it). The unit's journal: "PermissionError: [Errno 1] Operation not
      permitted: '/var/ossec/framework/python/lib/python3.10/abc.py'", then
      "wazuh-apid: Configuration error. Exiting"; 56 fapolicyd denials for
      the package's own `python3.10`. fapolicyd is 2.0.1 on 9.9 (9.8's
      AppStream has 1.4.5; the trial passed there on 2026-10-13) and sizes
      its trust database itself (`db_max_size = auto`): of the 24 006 files
      the package owns under /var/ossec, 1 594 were in it, 945 of the
      bundled Python's. Eighteen minutes after the failure its journal said
      "autosize: trust DB full at 8 MiB - grew to 10 MiB, retrying rebuild"
      and published a generation of 31 029 entries, 19 680 of them the
      bundled Python; the manager then started by hand. So the role had
      started the manager while most of its package was not in the
      database, and its handler that asks fapolicyd for a rebuild runs only
      at the end of the play. *Fix:* before it starts the manager,
      `nist_wazuh` asks the trust database for one file of the bundled
      Python's library (`abc.py`, the one refused), requests a rebuild
      (`fapolicyd-cli --update`) each time it is not there, and waits - 30
      tries, 10 s apart. *Proven* 2026-11-17 by `./nist make destroy &&
      ./nist make all` there on 9.9 at `e7724c3`: the wait retried once on
      each host and the manager started; apply `failed=0`, the second apply
      `changed=1`; sc-rl9-cui-01 36/33/0/28 and sc-rl9-log-01 35/34/0/28, 0
      of 354 checks failed; `./nist test-wazuh` 5/5, the test file
      quarantined in 2 s. Four hours and twenty minutes after the boot that
      ended that build the test passed again on the CUI host, and on the
      collector the manager was still the one started at that boot: no
      fapolicyd or SELinux denial in the last hour, one trust database
      published since the boot (31 029 entries, ten minutes into it),
      20 171 of the package's files in it. The probe prints fapolicyd's
      record of its database since boot and when the manager started; and
      since 7.51 a manager that is not running is a deviation in every
      assessment, the host's daily one included.
- [x] **7.49 `./nist byo-lab-init` could not make the BYO lab's directory on
      a workstation that never had one.** `./nist` mounts that directory
      into the container only if it exists, and the command that creates it
      runs inside: "install: cannot create directory
      '~/.local/share/nist-byo-lab': Permission denied", with the home
      directory spelled out (the owner's server, 2026-11-17). The laptop's
      directory was made in September, before the tool moved into the
      container (7.37), so it never showed there. *Fix:* `./nist` makes the
      directory, 0700, before that one command. *Proven* on the server: the
      init completed - the vault, its password file, `env.sh`.
- [x] **7.50 A BYO guest just built was refused by the build's own check.**
      `byo-guest build` waits for the guest with `StrictHostKeyChecking=
      accept-new`, which records its host key; then `./nist inventory add`
      forgets the key recorded for that address (7.40, 2026-10-09) - the one
      just recorded - and the check that ends the build runs ansible, which
      checks host keys strictly: "Using a SSH password instead of a key is
      not possible because Host Key checking is enabled". No BYO guest had
      been built since 7.40, which was proven on a planted entry; the last
      builds on the laptop are of 2026-10-07. The first one after it, on the
      owner's server on 2026-11-17, stopped the release run at its first
      guest. *Fix:* the check sources `lib/ssh-env.sh` and records the
      guest's key, as apply and verify do, before it runs ansible. *Proven*
      there: the check on the guest that had failed, then the release run's
      three builds. That run, `./nist release-run byo` at `6d2e083`, the
      first of the BYO lab on Rocky 9.9 and in a namespace (7.45): PASS -
      sc-byo-log-01 and sc-byo-rl9-01 34/30/5/28 with 9 of 354 checks
      failed, sc-byo-rl9-02 35/33/1/28 with 2, each settled at `changed=0`
      and failing only where a retrofit is expected to (2.2); the same
      when assessed again at `1302034` with 7.51's checks
      (`--reverify`).
- [x] **7.51 An installed opt-in that was not working was reported MANUAL,
      not as a deviation.** In the first reference lab on 9.9 (7.48) Wazuh's
      manager had failed to start on both hosts, and the assessment that
      followed counted no check failed:
      `si-02-realtime-detection-running` was MANUAL, "not assessed
      automatically: failed". `manual_if_absent` turns a non-zero exit
      status into MANUAL - it is how a check says its component is not on
      the host - and the check, having found the package with rpm, ended in
      `systemctl is-active wazuh-manager`, which exits 3 for a unit that
      has failed. The one state the check is there to find read as the
      component's absence. Two ClamAV checks had the same shape, on
      `systemctl is-enabled`: `si-02-freshclam-enabled` and
      `si-02-clamav-scan-timer` would have called an installed ClamAV with
      its timer disabled MANUAL. *Fix:* each of the three ends with status
      0 once its package is found (`... 2>&1 || true`), so the unit's state
      is compared with what is expected and a wrong one is FAIL; the header
      of `audit/checks.yml` says what `manual_if_absent` asks of a command.
      `tests/test_assessor.py` (`OptedInComponents`) runs every
      `manual_if_absent` check that asks systemctl about a unit, as shipped:
      installed with the unit failed, inactive, disabled or missing is
      FAIL - MANUAL seven times on the checks before the fix - installed
      and right is PASS, not installed is still MANUAL. `./nist test-wazuh`
      gained a step: it stops the manager, assesses 03.14.02 and wants FAIL,
      starts it and wants PASS. *Proven* on the owner's server, 2026-11-17,
      at `1302034`: `./nist test-wazuh sc-rl9-cui-01 sc-rl9-log-01` 7/7 -
      "with the manager stopped, the assessment reports
      si-02-realtime-detection-running FAIL", "started again, it reports
      PASS" - and both labs assessed again with the corrected checks, as
      they were: the reference hosts 36/33/0/28 and 35/34/0/28 with 0 of
      354 failed (ClamAV, not installed, still MANUAL), the BYO hosts as in
      7.50. 126 unit tests.
- [x] **7.52 The runbook's own example locked an account.** `docs/RUNBOOK.md`
      showed `./nist lab-ssh rl9-cui-01 'sudo systemctl status auditd'`. A
      command given to `lab-ssh` runs without a terminal, where sudo cannot
      ask for its password - "sudo: a terminal is required to read the
      password" - and each such try is a failed authentication to
      pam_faillock. One login with three of them locked the reference CUI
      host's admin out for the fifteen minutes of 03.01.08 while 7.48 was
      being read, and the tools' next connections were refused. *Evidence* (the
      owner's server, 2026-11-17, on a BYO guest about to be removed):
      `./nist lab-ssh sc-byo-rl9-01 "sudo true; sudo true; sudo true"`,
      then the next login - "Permission denied (password)". A single try
      followed by a good login leaves no record: success clears the count.
      *Fix:* the runbook shows a command that needs no sudo, says why, and
      names what does work as root - sudo in the interactive shell, ansible
      with become, a probe; `tools/lab-ssh.sh`'s header says the same.
- [x] **7.53 Every scan of a host key left comment lines in `known_hosts`
      for good.** After the teardown on the owner's server (7.45) the
      `~/.ssh/known_hosts` of the user who ran the lab held 230 lines and no
      key: "# 192.168.171.101:22 SSH-2.0-OpenSSH_9.9" and its like, 75 to
      80 for each of the three BYO addresses. ssh-keyscan prints such a
      line for every key type it asks a host for - five for a host with
      three keys - and the tools appended its output as it came; ssh-keygen
      -R then removes the host's keys and leaves the comments. The laptop's
      `~/.ssh/known_hosts` holds 2 720 lines, 2 430 of them these, and the
      kickstart lab's `.secrets/known_hosts` 530 of 539. ssh ignores them;
      they are litter in a file that is the operator's own, on a real
      deployment's workstation too. *Fix:* `lib/known-hosts.sh`.
      `nist_keyscan` appends a host's keys and nothing else;
      `nist_forget_host` removes a host's keys, ssh-keygen's `.old` copy
      of them, and the comment lines scans of that host left, and touches
      no other line. Every place that scanned or forgot goes through them
      (`lib/ssh-env.sh`, `tools/lab-ssh.sh`, `vm/build-vm.sh`,
      `vm/byo-guest.sh`), and `./nist inventory add` drops the comments
      with the key - so an address's old lines go the next time its key is
      forgotten, and nothing sweeps a file the tool was not asked about.
      Lines for an address no guest takes again stay: most of those in
      `.secrets/known_hosts`, the lab's own file, whose guests had a new
      address from DHCP at each build.
      `tests/test_known_hosts.py`, with the real ssh-keygen: a scan records
      no comment; forgetting takes one host's lines and leaves another
      host's, the operator's own comment and the file's mode; an address
      that begins another is not taken for it; no tool calls ssh-keyscan
      itself. *Proven* against a real sshd (OpenSSH 10.2): the raw scan 5
      comment lines and 3 keys, `nist_keyscan` 3 keys, and after a raw scan
      and `nist_forget_host` an empty file; on the server, the 230 lines
      gone by `nist_forget_host` for the three addresses. 134 unit tests.
      One of them could not run outside the container, found before the
      push by running CI's Python 3.9 job in a container of its own
      (2026-11-18): it loads `tools/inventory.py`, which, loaded outside
      the container, starts itself again through `./nist` in place of the
      process that loaded it - there the test run, which ended at "needs
      podman or docker" with no result. The test now says it is inside
      for the load, and the 134 pass on Python 3.9 outside the container.
      Not run on a lab host: the builders with it - the server's lab was
      already gone - so the laptop's rebuild (TASKS S1) is its first.
- [x] **7.54 The laptop's libvirt was not what Ubuntu ships, and its guests
      were not confined as a stock host confines them.** `qemu.conf` (7.46)
      was one of eight packaged configuration files missing there, and two
      more were changed: `sudo dpkg -V` with the libvirt packages' names
      lists them. `/etc/libvirt` was emptied on the evening libvirt was
      installed - the directories libvirt made again carry that time - and
      dpkg does not put back a configuration file an admin removed, so
      every upgrade since had left them out. One of the two changed is
      AppArmor's template for guests,
      `/etc/apparmor.d/libvirt/TEMPLATE.qemu`: it gave every guest read,
      write and lock on all of `/var/lib/libvirt/images`, where a stock
      host lets a guest reach its own disks. What the lab proved on the
      laptop it proved under that template; the stock one is what the
      owner's server has, where 7.45 to 7.53 ran. Also not the package's:
      none of the 24 network filters a new install defines, a network hook
      and a socket drop-in earlier work had left, and the `default`
      network's address range. *Fix* (owner decision, 2026-11-24: put it
      back): each file from the package that owns it, out of the package
      file in apt's cache and checked against dpkg's record of the
      installed one before it went in; the network filters copied as the
      package's install script copies them; the hook and the drop-in
      removed; the networks and storage pools earlier work had left
      undefined. libvirtd was not restarted - not safe on that host
      (LAB.md) - so the running daemon keeps what it had read until the
      laptop's next boot (TASKS S4). The script that did it names other
      projects' objects, so it stays in the laptop's untracked run
      directory, with the state before and after and a copy of all it
      removed or replaced. *Proven:* `sudo dpkg -V` of the libvirt and
      swtpm packages prints nothing; a network event after the hook was
      gone is no error to the running daemon; and under the packaged
      template `./nist test-cdrom-boot scsi 2 --kick 2` booted two new TPM
      guests to GRUB, 0 of 2 failed, with no TPM state and no storage pool
      left behind. What every guest ever started does leave, on any Ubuntu
      host, is a file `/etc/apparmor.d/libvirt/libvirt-UUID`, root's: the
      laptop held 350 of guests long gone, and the server holds 139 dated
      the two days the lab ran there. `./nist residue` does not see them
      and the tool, without root, cannot remove them (LAB.md).
- [x] **7.55 `vm/host-swtpm.sh` went by `qemu.conf`, not by the daemon
      that had yet to read it.** With the packaged `qemu.conf` back on the
      laptop (7.54) `fix` did as written: the file names `swtpm`, so it
      removed the override and gave the CA directory to `swtpm`, and
      `check` said "ok: a new TPM guest can be made". None could: libvirt
      reads the file when its daemon starts, the daemon had been up since
      the last boot, and it went on running swtpm as `tss`. *Fix:* both
      commands go by the running daemon. When `qemu.conf` is younger than
      the daemon (libvirtd, or virtqemud where libvirt runs modular), the
      user is the owner of libvirt's swtpm log directory, which libvirt
      sets each time it prepares a guest's TPM; `fix` then writes or keeps
      the override for that user, and `check` ends "ok for now", names the
      user the daemon will take once it has restarted, and says to run
      `fix` again then. *Proven* on the laptop, 2026-11-24: `check`
      MISMATCH where it had said ok; `fix`; `check` "ok for now"; then the
      two TPM guests of 7.54. Not run: the second `fix`, after the
      laptop's next boot (TASKS S4), and a host with modular daemons.
- [x] **7.56 The tools trusted whatever answered at a host's address
      first.** Found 2026-11-30, checking this repository for the fault
      another lab's review had found in its own scripts. `lib/ssh-env.sh`
      seeded `known_hosts` with an unchecked `ssh-keyscan` the first time a
      tool met an address - apply, verify, the probes, the release run - and
      `./nist inventory add` forgot the recorded key, so adding a host again
      reset its trust; after every successful apply `apply.sh` forgot the
      key and scanned again. `vm/byo-guest.sh` and
      `tools/rehearse-baremetal.sh` connected with
      `StrictHostKeyChecking=accept-new`, `vm/build-vm.sh` and
      `tools/lab-ssh.sh` scanned unchecked, and `vm/portability-host.sh` and
      `tools/portability-run.sh` turned checking off (`=no`, known_hosts
      `/dev/null`). `StrictHostKeyChecking=yes` held each key to one taken
      from whatever answered first, and the README's "Host key checking
      cannot be disabled" was true in letter only. On a host's first run,
      something answering at its address was sent the admin password - the
      SSH second factor and sudo's - and the role went on to hand it the
      LUKS passphrase (`mp.yml`) and the GRUB password (`pe.yml`). 03.05.02
      asks that a device be authenticated before a connection to it.
      *Fix* (owner's go-ahead, 2026-11-30): `./nist inventory add` requires
      `--host-key`, the fingerprint of the host's RSA host key, read at its
      console, and the inventory keeps it (`nist_host_key_fingerprint`).
      `lib/known-hosts.sh` records a host's RSA key only when its
      fingerprint is that one - RSA because it is the one host key the role
      keeps (03.05.04 removes DSA, ECDSA and ed25519, which FIPS cannot
      load), so the key recorded before the first apply is the host's after
      it and nothing is scanned again - and refuses, saying why, a mismatch
      (naming the RSA fingerprint the address does offer) or the
      fingerprint of a key type hardening removes. A host with neither a
      recorded key nor a fingerprint is not connected to; one recorded
      before this is noted as never checked. The kickstart installs a unit
      that shows the fingerprint at the console's login prompt
      (`/etc/issue.d`), which `vm/build-vm.sh` and the bare-metal rehearsal
      read from the console they record, as an operator reads it;
      `vm/byo-guest.sh` and `vm/portability-host.sh` make the guest's host
      keys and hand them to cloud-init, so its fingerprint is known before
      it boots. `tests/test_known_hosts.py`: the matching RSA key recorded
      and nothing else; a mismatch, a removed key type and a malformed
      fingerprint refused, the last before anything is asked; a silent host
      waited for, a refusal ending the wait; the console read; the
      kickstart's digest equal to ssh-keygen's; `inventory add` keeping the
      fingerprint and refusing to go without one; the seed, in the
      container; and a guard that no script turns host-key checking off
      again. 146 tests, and on Python 3.9 outside the container (the seed's
      three skipped there: they need ansible).
      *Proven* fresh on the owner's server, in the lab namespace
      (2026-11-30), by `./nist from-scratch` at `e6eb4c3`. Each kickstart
      guest's fingerprint was read from the console its build records; the
      inventory held both, and `.secrets/known_hosts` one key for each, the
      RSA key of that fingerprint. The first apply, the reboot and the
      second apply reached both with nothing scanned again after the role
      had removed their other host keys, failed=0 each, and `./nist verify`
      ran 354 checks on each, 0 failed. The BYO release run - its operator
      key named by `NIST_BYO_KEY` (LAB.md, *The lab directory*) - rebuilt
      the three guests, each recorded at its first answer, and passed:
      every host cycled, settled at changed=0 and failed only where
      expected; `~/.ssh/known_hosts` then held one key for each address,
      the RSA key of the inventory's fingerprint. The bare-metal rehearsal
      at `c847d91`, once 7.58 let its guest install: the fingerprint read
      at the console's login prompt, the key of that fingerprint recorded,
      SSH with checking on, apply failed=0, the reboot stopped for the LUKS
      passphrase, and `./verify.sh` 354 checks, 0 failed. On the laptop,
      the portability host (7.57): the three keys it served were the three
      made for it, its `known_hosts` held the RSA one alone, ssh with
      checking on reached it, and the same ssh with another key in that
      file was refused, "REMOTE HOST IDENTIFICATION HAS CHANGED". Not run:
      `tools/portability-run.sh` through, and the Fedora host.
- [x] **7.57 The portability host no longer booted.** Proving 7.56 on the
      laptop (2026-11-30), `vm/portability-host.sh build rocky9` stopped at
      "has no address after 5 minutes". The guest - booted by BIOS, as the
      script had it since 2026-10-05 - never reached its kernel: in fifteen
      minutes, a reset among them, its CPU went between real mode at the
      BIOS's segment and 32-bit flat mode with paging off, GRUB reading the
      disk through the BIOS; 1.48 GB read, under 1 MB written, nothing on
      the serial console and no packet sent. The cloud image is Rocky's
      `latest`, 9.9 since 2026-11-12; the host was last proven with an
      earlier one. *Fix:* the host boots by UEFI, with no TPM (none is
      needed, and one invites 7.42's firmware hang). *Proven* on the laptop:
      the same image, downloaded again, ready within the build's
      five-minute wait. Not determined: why the BIOS path stalls - the
      image's GRUB, or this host's qemu - and the Fedora host, not built.
- [x] **7.58 The bare-metal rehearsal passed an install that never ran.**
      Its first run on the owner's server, proving 7.56 (2026-11-30): the
      guest's firmware printed nothing past its screen setup, one CPU busy
      throughout, and its qemu segfaulted 69 s in (the host's kernel log;
      qemu 1:10.2.1+ds-1ubuntu3.3, as in 7.42). That is 7.42's hang and
      crash, here with no TPM: the rehearsal's install medium is a plain
      SATA CD-ROM, standing in for a BMC's virtual media, which build-vm
      left for virtio-scsi in 7.42, and the server's 0 of 6 without a TPM
      were all on virtio-scsi. virt-install took the stop for the end of
      the install and restarted the guest, which found nothing to boot,
      and `tools/rehearse-baremetal.sh` passed "installed itself from the
      ISO (virt-install rc 0)", then failed every later step, waiting five
      minutes first for an address that could not come. 7.42's guards went
      into build-vm alone: the rehearsal had last run on the laptop on
      2026-10-08 (7.37), before the hang was first seen. *Fix:* until the
      installer shows on the console the rehearsal asks libvirt for the
      guest's block statistics every two seconds, as build-vm does until
      the boot manager (read-only; the guest sees nothing); a firmware that
      shows no BdsDxe in two minutes all the same is stopped; the install
      passes only when anaconda ran, and with nothing installed the address
      is not waited for. Its cleanup forgets the guest's host key through
      `nist_forget_host` (7.53), where `ssh-keygen -R` left a `.old` copy
      of it. *Proven* on the server at `c847d91`: the firmware reached its
      boot manager at 11 s and the installer started at 103 s, qemu asked
      49 times; every step passed (35/34/0/28, 354 checks, 0 failed), and
      nothing of the run was left, `~/.ssh/known_hosts` without its key,
      its scan comments or a `.old` copy. One boot is not a rate: that this
      guest would have hung unasked rests on the run before.
