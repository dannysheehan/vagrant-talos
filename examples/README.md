# Example inventory

With a local build of the plugin installed, set the three environment
variables from the main README and run `vagrant talos-list`.

The following sample uses synthetic guest names.

```text
NAME  POWER  STAGE
web  running  ready
build  stopped  ready
```

Inventory runs without a Vagrantfile. To manage a guest, copy the
[example Vagrantfile](Vagrantfile) into a private project directory and
follow the [setup and planning instructions](../README.md#preview-a-guest).
Keep your edited file outside this checkout.
