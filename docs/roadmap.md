# Roadmap

The first milestone is safe management of one native VM on one Talos host.

1. [x] Read VM status and distinguish absence from errors.
2. [x] Validate a requested VM against available memory, storage and image identity.
3. [x] Preview a single VirtualMachineConfig addition before applying it.
4. [x] Add explicit creation, ownership checks, graceful power operations, first-boot settings and verified SSH access.
5. [x] Retire a stopped machine while preserving its volumes. Require a separate
   explicit operation for permanent disk deletion.

## Hardware validation

A disposable Ubuntu 24.04 cloud guest on a local pool passed the following
checks on Linux with Vagrant 2.4.9 and talosctl 1.15.0.

- Preview and create a guest with 1 vCPU, 1 GiB RAM and a 4 GiB root disk.
- Repeat up and verify the plan reports an unchanged definition.
- Connect with both SSH command paths and verify cloud-init completes.
- Halt gracefully and restart. Verify a new boot ID and the same pinned key.
- Halt again, destroy the definition, verify disk retention and confirm
  planning the same name fails.

The test covered one guest with an unchanged DHCP address. Other images,
network topologies and controller platforms still need validation.
The packaged smoke test exercises these actions against a simulated host.
No Kubernetes controller or Corral service is required by this design.
