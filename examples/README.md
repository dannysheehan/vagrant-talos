# Example inventory

With a local build of the plugin installed, set the three environment
variables from the main README and run `vagrant talos-list`.

Example output with synthetic data:

```text
NAME  POWER  STAGE
web  running  ready
build  stopped  ready
```

A Vagrantfile is unnecessary for this command. A provider configuration
example will follow once the lifecycle interface is implemented.
