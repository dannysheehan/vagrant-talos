# Roadmap

The first milestone is safe management of one native VM on one Talos host.

1. [x] Read VM status and distinguish absence from errors.
2. [x] Validate a requested VM against available memory, storage and image identity.
3. [x] Preview a single VirtualMachineConfig addition before applying it.
4. [ ] Add explicit creation, ownership checks, graceful power operations, first-boot settings and verified SSH access.
5. [ ] Retire a stopped machine while preserving its volumes. Require a separate
   explicit operation for permanent disk deletion.

Test lifecycle operations on disposable hardware before advertising support.
No Kubernetes controller or Corral service is required by this design.
