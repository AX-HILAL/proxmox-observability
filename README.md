# proxmox-observability

Prometheus rules, alerts and a Grafana dashboard for **Proxmox VE** that answer the
capacity questions standard monitoring does not:

- How overcommitted is each node, and the cluster as a whole (vCPU : pCPU)?
- **If the biggest node fails, will every running guest fit on the rest (N+1)?**
- Which running guests are not protected by HA or by any backup job?

Built on [prometheus-pve-exporter](https://github.com/prometheus-pve/prometheus-pve-exporter),
installed as a native systemd service next to Prometheus (no Docker needed).

![CI](https://github.com/AX-HILAL/proxmox-observability/actions/workflows/ci.yml/badge.svg)

---

## What you get

| Path | Contents |
|---|---|
| `scripts/create-pve-api-token.sh` | Creates a read-only `PVEAuditor` user and API token on the cluster |
| `scripts/install-pve-exporter.sh` | Installs the exporter in a venv with a hardened systemd unit |
| `prometheus/scrape-config.yml` | Scrape jobs that avoid storing cluster data once per node |
| `prometheus/rules/proxmox-recording.rules.yml` | 16 recording rules: overcommit, N+1 CPU and memory, HA coverage |
| `prometheus/rules/proxmox-alerts.rules.yml` | 12 alerts: availability, capacity, hygiene |
| `grafana/proxmox-capacity-dashboard.json` | Capacity and overcommit dashboard with a cluster selector |
| `tests/proxmox-rules.test.yml` | `promtool` unit tests against a synthetic cluster |

## Architecture

```
 ┌──────────────────────┐   HTTPS (API token, read-only)   ┌──────────────┐
 │ Prometheus host      │ ───────────────────────────────▶ │ PVE node 1   │
 │  ├ prometheus        │                                  │ PVE node 2   │
 │  ├ pve-exporter:9221 │  /pve?target=<node>&cluster=1    │ PVE node ... │
 │  └ grafana           │                                  └──────────────┘
 └──────────────────────┘
```

The exporter listens on `127.0.0.1` only, so the token never leaves the Prometheus host.

## Quick start

**1. Create a read-only API token** (on any Proxmox node, as root):

```bash
./scripts/create-pve-api-token.sh            # prometheus@pve!monitoring
```

**2. Install the exporter** (on the Prometheus host):

```bash
sudo ./scripts/install-pve-exporter.sh
sudo nano /etc/prometheus/pve.yml            # paste the token value
sudo systemctl start prometheus-pve-exporter
curl -s "http://127.0.0.1:9221/pve?target=pve1.example.com&cluster=1&node=0" | grep pve_up
```

**3. Add scrape jobs and rules** to `prometheus.yml`:

```yaml
rule_files:
  - /etc/prometheus/rules/proxmox-*.rules.yml

scrape_configs:
  # copy the two jobs from prometheus/scrape-config.yml
```

```bash
sudo cp prometheus/rules/*.yml /etc/prometheus/rules/
promtool check config /etc/prometheus/prometheus.yml
sudo systemctl reload prometheus
```

**4. Import the dashboard** in Grafana: *Dashboards → New → Import →* upload
`grafana/proxmox-capacity-dashboard.json` and pick your Prometheus data source.

## How the capacity math works

See [docs/capacity-model.md](docs/capacity-model.md). In short:

| Metric | Formula |
|---|---|
| Node overcommit | running guest vCPUs on node ÷ node logical CPUs |
| Cluster overcommit at N+1 | all running vCPUs ÷ (all logical CPUs − largest node's) |
| Memory headroom at N+1 | (all node memory − largest node's) − memory of running guests |

CPU can be overcommitted safely up to a point; memory cannot. That is why the only
**critical** capacity alert is `PveClusterNotNPlus1Memory`: it fires when a single node
failure would leave HA unable to restart every guest.

## Alerts

| Alert | Severity | Fires when |
|---|---|---|
| `PveExporterDown` | critical | Prometheus cannot scrape the exporter for 5m |
| `PveNodeDown` | critical | A node reports offline for 2m |
| `PveHaResourceError` | critical | An HA resource is in `error` or `fence` |
| `PveClusterNotNPlus1Memory` | critical | Running guests would not fit after losing the largest node |
| `PveClusterCpuOvercommitHighNPlus1` | warning | vCPU:pCPU would exceed 4:1 at N+1 |
| `PveNodeCpuOvercommitHigh` | warning | A node exceeds 5:1 vCPU:pCPU |
| `PveNodeCpuBusy` / `PveNodeMemoryHigh` | warning | Sustained CPU > 85% / memory > 90% |
| `PveStorageUsageHigh` | warning | A storage is more than 85% full |
| `PveGuestLockedTooLong` | warning | A guest has held a lock (backup, snapshot…) for 6h |
| `PveGuestNotBackedUp` | info | A guest is not in any backup job |
| `PveRunningGuestsWithoutHa` | info | Running guests are not HA-managed |

Thresholds are starting points. Tune them to your workload.

## Testing

```bash
promtool check rules prometheus/rules/*.yml
promtool test rules tests/proxmox-rules.test.yml
```

The tests model a 3-node cluster with running, stopped, template and non-HA guests,
plus a second "tight" cluster that must trigger the N+1 memory alert.
CI runs them on every push.

## Security notes

- The token uses the built-in **PVEAuditor** role: read-only, no console, no config changes.
- `/etc/prometheus/pve.yml` is `0640 root:pve-exporter`, and `.gitignore` blocks `pve.yml`.
- TLS verification is on by default. Fix certificates rather than disabling it.
- The systemd unit runs as an unprivileged user with a restricted sandbox.

## License

MIT
