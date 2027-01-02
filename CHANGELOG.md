# Changelog

## Unreleased

- Document beta coverage across 16 Linux images, recovery after an interrupted
  create and the limits of extended cache credit under sustained reads.
- Exercise rejected creates and lost replies in the smoke suite. Provider
  runtime behavior is unchanged.

## 0.1.0.beta.1

- Promote the pre.4 provider to a Linux lab beta with the same runtime behavior.
- Document the two-worker upgrade procedure and the exact local gem installation required by the prerelease version ordering.
- Keep extended cache credit opt-in. Destroy still retains guest disks.

## 0.1.0.pre.4

- Add opt-in extended cache credit for quiet VM groups, with pressure checks and an additional reserve.

- Select a Talos host per machine with `node`. Existing projects can keep using `TALOS_NODE`.

## 0.1.0.pre.3

- Add file provisioners and explicit one-way rsync folders over pinned SSH. Refresh folders with `vagrant talos-rsync`.

## 0.1.0.pre.2

- Run Vagrant shell provisioners on owned Linux guests using the pinned SSH identity and private per-script uploads.
- Accept the initial active Talos 1.15 configuration after a STATE boot. Reject conflicting records and unverified later revisions.

- Support guest memory in MiB and report free memory and bounded cache credit on capacity failures. Check configured RAM against the VM cgroup limit before creating or restarting guests.

- Add single-file upload via the Talos communicator and graceful reload for owned guests. Check static capacity limits and storage before stopping a running guest.

## 0.1.0.pre.1

- Accept the escaped serial carriage return emitted by talosctl when reading the SSH host key.

- Add guarded create, restart, SSH, graceful stop and disk-preserving retirement.

- Register a Talos provider and add status and single-guest planning.

- Add the initial read-only Talos inventory driver and Vagrant command.
