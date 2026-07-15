# GitOps K8s Stack

A production-ready GitOps deployment stack demonstrating Kubernetes best practices with ArgoCD, Helm, Kustomize, Sealed Secrets, zero-trust networking, and observability.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                         Git Repository                              │
│  ┌──────────────┐  ┌──────────────────┐  ┌───────────────────────┐  │
│  │  Helm Chart   │  │  Kustomize       │  │  ArgoCD Manifests     │  │
│  │  (charts/)    │  │  (kustomize/)    │  │  (argocd/)            │  │
│  │              │  │                  │  │                       │  │
│  │  values.yaml │  │  base/           │  │  project.yaml         │  │
│  │  values-*.yaml│  │  overlays/dev/   │  │  applications.yaml    │  │
│  │              │  │  overlays/staging/│  │  applicationset.yaml  │  │
│  │              │  │  overlays/prod/   │  │                       │  │
│  └──────┬───────┘  └────────┬─────────┘  └───────────┬───────────┘  │
│         │                   │                        │              │
│  ┌──────┴───────┐  ┌───────┴──────────┐  ┌───────────┴───────────┐  │
│  │  Security    │  │  Monitoring      │  │  CI/CD Pipeline       │  │
│  │  (security/) │  │  (monitoring/)   │  │  (GitHub Actions)     │  │
│  └──────────────┘  └──────────────────┘  └───────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌─────────────────────────────────────────────────────────────────────┐
│                     Kubernetes Cluster                              │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │                    ArgoCD (argocd namespace)                   │  │
│  │         Syncs Git → Cluster (auto for dev/staging,            │  │
│  │          manual approval for prod)                             │  │
│  └───────────────────────┬───────────────────────────────────────┘  │
│                          │                                          │
│  ┌───────────────────────┴───────────────────────────────────────┐  │
│  │               Webapp Namespace (per env)                      │  │
│  │                                                               │  │
│  │  ┌─────────────┐   ┌─────────────┐   ┌─────────────────┐    │  │
│  │  │  Frontend    │──▶│  API Server │──▶│  Worker         │    │  │
│  │  │  (Nginx SPA)│   │  (Go/Node)  │   │  (Background)   │    │  │
│  │  │  Port: 8080  │   │  Port: 8080 │   │  Port: 9090     │    │  │
│  │  └──────┬───────┘   └─────────────┘   └─────────────────┘    │  │
│  │         │                                                     │  │
│  │  ┌──────┴───────┐  ┌─────────────┐  ┌────────────────────┐  │  │
│  │  │  Ingress     │  │  HPA        │  │  PDB               │  │  │
│  │  │  (nginx)     │  │  (auto-scale│  │  (disruption       │  │  │
│  │  └──────────────┘  └─────────────┘  │   protection)      │  │  │
│  │                                       └────────────────────┘  │  │
│  │  ┌──────────────────────────────────────────────────────────┐ │  │
│  │  │  NetworkPolicies (zero-trust)  │  ServiceMonitor        │ │  │
│  │  │  - Default deny all            │  (Prometheus scrape)   │ │  │
│  │  │  - Allow ingress → frontend    │                        │ │  │
│  │  │  - Allow frontend → api        │                        │ │  │
│  │  │  - Allow DNS egress            │                        │ │  │
│  │  └──────────────────────────────────────────────────────────┘ │  │
│  └───────────────────────────────────────────────────────────────┘  │
│                                                                     │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │  Monitoring (monitoring namespace)                            │  │
│  │  PrometheusRules  │  Grafana Dashboard  │  ServiceMonitors    │  │
│  └───────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
```

## What's Inside

### Helm Chart (`charts/webapp/`)

A three-tier web application with:

| Component | Description | Port | Default Replicas |
|-----------|-------------|------|-----------------|
| **Frontend** | Nginx static SPA | 8080 | 2 |
| **API** | Backend service | 8080 | 2 |
| **Worker** | Background processor | 9090 (metrics) | 2 |

Each component includes:
- **Deployment** with security context (non-root, read-only FS, dropped capabilities, seccomp)
- **Service** (ClusterIP)
- **HPA** (CPU + memory targets)
- **PDB** (minAvailable)
- **NetworkPolicy** (component-level east-west rules)
- **ServiceMonitor** (Prometheus scraping)
- Liveness / readiness / startup probes

### Environment Overrides

| File | Environment | HPA | Replicas | Sync |
|------|-------------|-----|----------|------|
| `values-dev.yaml` | Development | Disabled | 1 | Auto |
| `values-staging.yaml` | Staging | Enabled (2-8) | 2 | Auto |
| `values-prod.yaml` | Production | Enabled (3-25) | 3 | Manual |

### ArgoCD (`argocd/`)

- **AppProject** — scoped to the webapp repo + namespaces, with CI role for pipelines
- **Applications** — per-environment ArgoCD Apps with:
  - Automated sync (dev/staging), manual approval (prod)
  - Self-heal, prune, retry with exponential backoff
  - `ServerSideApply` for CRD resources
- **ApplicationSet** — templated generator for DRY multi-env definitions

### Kustomize (`kustomize/`)

Pure-Kustomize rendering path (alternative to Helm):
- **`base/`** — raw Kubernetes manifests (Deployments, Services, Ingress, HPA, PDB, NetworkPolicy, ServiceMonitor)
- **`overlays/dev/`** — reduced replicas, debug logging, dev hostnames
- **`overlays/staging/`** — moderate scaling, staging hostnames
- **`overlays/prod/`** — aggressive scaling, prod hardening, PDB minAvailable: 2

### Security (`security/`)

#### Sealed Secrets
- Template manifests for encrypting secrets with `kubeseal`
- Never stores plaintext — encrypted data only
- Covers app secrets and TLS certificates

#### Network Policies (Zero-Trust)
- **`default-deny.yaml`** — denies all ingress/egress in the namespace
- **`allow-ingress.yaml`** — ingress controller → frontend (port 8080)
- **`allow-internal.yaml`** — frontend → API (port 8080), DNS egress for all
- **`allow-worker-egress.yaml`** — worker → DB/Redis (restricted CIDRs)
- **`allow-prometheus.yaml`** — monitoring namespace → metrics ports

#### RBAC (Least-Privilege)
- **ServiceAccount** — `automountServiceAccountToken: false`
- **Role** — read-only ConfigMap/Secret access (webapp-scoped resources)
- **ClusterRole** — read-only node access (topology-aware routing)
- **RoleBinding / ClusterRoleBinding** — scoped to webapp namespace

### Monitoring (`monitoring/`)

#### PrometheusRule Alerts
| Alert | Severity | Trigger |
|-------|----------|---------|
| `WebappHighErrorRate` | Critical | >5% 5xx for 5m |
| `WebappHighLatency` | Warning | p99 >2s for 5m |
| `WebappPodCrashLooping` | Critical | >0.1 restarts/15m |
| `WebappReplicasMismatch` | Warning | Unready replicas for 10m |
| `WebappHPAMaxedOut` | Warning | At max for 15m |

#### Grafana Dashboard
- Request rate (RPS) per component
- Error rate (%) with threshold coloring
- Latency percentiles (p50/p95/p99)
- CPU and memory usage
- Replica count and pod restarts

## Quick Start

### Prerequisites

- Kubernetes cluster (1.25+)
- Helm 3.x
- kustomize (standalone or via kubectl)
- ArgoCD (for GitOps sync)
- kubeseal (for secret encryption)
- kubeconform (optional, for validation)

### 1. Validate the Stack

```bash
# Lint all charts
make lint

# Full validation (lint + template + kubeconform + kustomize build)
make validate

# Render a specific environment
make template ENV=dev
```

### 2. Deploy via ArgoCD

```bash
# Create the project
kubectl apply -f argocd/project.yaml

# Deploy all environments
kubectl apply -f argocd/applications.yaml

# Or use ApplicationSet for templated deployment
kubectl apply -f argocd/applicationset.yaml
```

### 3. Deploy via Helm (manual)

```bash
# Dev
helm upgrade --install webapp charts/webapp \
  -f charts/webapp/values-dev.yaml \
  -n webapp-dev --create-namespace

# Production
helm upgrade --install webapp charts/webapp \
  -f charts/webapp/values-prod.yaml \
  -n webapp-prod --create-namespace
```

### 4. Deploy via Kustomize

```bash
# Dev
kubectl apply -k kustomize/overlays/dev

# Production
kubectl apply -k kustomize/overlays/prod
```

### 5. Manage Secrets

```bash
# Create a secret, seal it, and commit the sealed version
kubectl create secret generic webapp-secrets \
  --from-literal=DB_PASSWORD=changeme \
  -n webapp --dry-run=client -o yaml | \
  kubeseal --format yaml -n webapp > security/sealed-secrets/sealed-secret-app.yaml

git add security/sealed-secrets/
git commit -m "Update sealed secrets"
```

## GitOps Workflow

```
Developer pushes to feature branch
        │
        ▼
┌─────────────────┐
│  CI Pipeline     │  (GitHub Actions)
│  ┌─────────────┐ │
│  │  lint       │ │  helm lint, yamllint
│  │  validate   │ │  kubeconform, kustomize build
│  │  test       │ │  unit tests
│  └──────┬──────┘ │
│         ▼        │
│  Build & Push    │  Docker images (pinned tags)
│  Container Image │  ghcr.io/example/webapp-*:sha-xxx
└────────┬────────┘
         │
         ▼
   Merge to develop  ──────▶  ArgoCD syncs dev automatically
         │
         ▼
   Merge to main     ──────▶  ArgoCD syncs staging automatically
         │
         ▼
   Manual approval   ──────▶  ArgoCD syncs prod (no auto-sync)
   in ArgoCD UI
```

### Branch Strategy

| Branch | Environment | Sync Policy | Image Tags |
|--------|-------------|-------------|------------|
| `develop` | Dev | Auto + self-heal | `latest-dev` or SHA |
| `main` | Staging | Auto + self-heal | Semver (1.27.0) |
| `main` (promoted) | Prod | Manual approval | Semver (1.27.0) |

### Why Two Rendering Paths?

- **Helm** — parameterized, supports complex templating, used by ArgoCD's native Helm support
- **Kustomize** — declarative overlays, no templating language, used by ArgoCD's Kustomize support

Both produce identical resources. The choice depends on team preference. ArgoCD supports both natively.

## Project Structure

```
gitops-k8s-stack/
├── charts/webapp/              # Helm chart
│   ├── Chart.yaml
│   ├── values.yaml             # Base values
│   ├── values-dev.yaml         # Dev overrides
│   ├── values-staging.yaml     # Staging overrides
│   ├── values-prod.yaml        # Production overrides
│   └── templates/
│       ├── _helpers.tpl        # Template helpers
│       ├── deployment-frontend.yaml
│       ├── deployment-api.yaml
│       ├── deployment-worker.yaml
│       ├── services.yaml
│       ├── ingress.yaml
│       ├── hpa.yaml
│       ├── pdb.yaml
│       ├── networkpolicy.yaml
│       ├── servicemonitor.yaml
│       ├── serviceaccount.yaml
│       └── configmap.yaml
├── argocd/                     # ArgoCD manifests
│   ├── project.yaml            # AppProject definition
│   ├── applications.yaml       # Per-env Application CRs
│   └── applicationset.yaml     # Templated ApplicationSet
├── kustomize/                  # Kustomize overlays
│   ├── base/                   # Base manifests
│   └── overlays/
│       ├── dev/
│       ├── staging/
│       └── prod/
├── security/
│   ├── sealed-secrets/         # SealedSecret templates
│   ├── network-policies/       # Zero-trust NetworkPolicies
│   └── rbac/                   # Least-privilege RBAC
├── monitoring/                 # Prometheus alerts + Grafana dashboard
├── scripts/
│   └── validate.sh             # CI validation script
├── Makefile                    # Dev workflow targets
└── README.md                   # This file
```

## Security Checklist

- [ ] All containers run as non-root (UID 1000)
- [ ] ReadOnlyRootFilesystem enabled
- [ ] All capabilities dropped (`drop: ALL`)
- [ ] Seccomp profile set to RuntimeDefault
- [ ] ServiceAccount token auto-mount disabled
- [ ] NetworkPolicy: deny-by-default, explicit allows only
- [ ] RBAC: least-privilege, resource-scoped
- [ ] Sealed Secrets for Git-safe secret management
- [ ] Image tags pinned (no `latest` in staging/prod)
- [ ] PDBs ensure minimum availability during disruptions
- [ ] Production sync requires manual approval

## License

MIT
