# Capacity model

This page explains what the recording rules calculate and why.

## Inputs

prometheus-pve-exporter's cluster collector reads `/cluster/resources` and exposes,
for every node and guest:

| Metric | Node meaning | Guest meaning |
|---|---|---|
| `pve_cpu_usage_limit` | logical CPUs (threads) | configured vCPUs |
| `pve_memory_size_bytes` | physical memory | configured memory |
| `pve_up` | node online | guest running |
| `pve_guest_info` | n/a | placement (`node` label), name, template flag |
| `pve_ha_state` | n/a | one series per HA state; all `0` = not HA-managed |

Guest metrics carry only an `id` label (`qemu/101`). The rules join them to
`pve_guest_info` on `(cluster, id)` to learn which node each guest runs on.

## Overcommit

```
node vCPU:pCPU    = Σ vCPUs of running guests on the node / node logical CPUs
cluster vCPU:pCPU = Σ running vCPUs in the cluster / Σ logical CPUs
```

Logical CPUs include hyper-threads. If you plan on physical cores, halve the denominator
in your head, or adjust the rule.

Typical starting points: up to about 3:1 is comfortable for mixed workloads; above 5:1,
latency-sensitive guests usually start to suffer CPU steal. Measure, then tune the alert.

## N+1

A cluster is N+1 when it can lose any single node and still run every guest.
The rules assume the worst case: the **largest** node fails.

```
pCPU at N+1            = Σ node logical CPUs − max(node logical CPUs)
memory at N+1          = Σ node memory       − max(node memory)
vCPU:pCPU at N+1       = Σ running vCPUs / pCPU at N+1
memory headroom at N+1 = memory at N+1 − Σ memory of running guests
```

**Memory headroom is the number that matters.** CPU overcommit degrades performance
gradually. Memory that does not fit means HA cannot start guests at all, or the OOM
killer picks some for you. That is why `PveClusterNotNPlus1Memory` is the only critical
capacity alert.

The figures use configured guest memory, not current usage. This is deliberate: a guest
restarted by HA will claim its configured memory, whatever it was using before the failure.

## Limitations

- Ballooning and KSM can let a node run more guest memory than it has. The model ignores
  both, which errs on the safe side.
- HA groups and node affinity rules are not modelled. If guests can only restart on some
  nodes, real headroom is lower than shown.
- Storage pools shared between nodes appear once per node in the exporter output.
  The dashboard shows them per node; do not sum them.
