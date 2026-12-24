# Stage tunnel routes (mirror prod-tunnel / yourbrain.live)

Tunnel: **nexus-stage-hostinger** (`9fa2dcc0-5e5e-4529-a9be-112e9074d42a`)

Add these in **Zero Trust → Networks → Tunnels → nexus-stage-hostinger → Routes** (same as prod-tunnel on `yourbrain.live`, but zone `yourbrain.tech`):

| Hostname | Service (HTTP) |
|----------|----------------|
| `ontology.yourbrain.tech` | `http://ontology-local-frontend-svc.ontology-local.svc.cluster.local:8080` |
| `simulator.yourbrain.tech` | `http://simulator-local-frontend-svc.simulator-local.svc.cluster.local:8080` |
| `ai-engine.yourbrain.tech` | `http://ai-engine-local-frontend-svc.ai-engine-local.svc.cluster.local:8080` |
| `sre.yourbrain.tech` | `http://nexus-sre-local-frontend-svc.nexus-sre-local.svc.cluster.local:8080` |
| `revup.yourbrain.tech` | `http://telco-revup-local-frontend-svc.telco-revup-local.svc.cluster.local:8080` |

For each hostname, in **DNS** (`yourbrain.tech`): proxied **CNAME** → `9fa2dcc0-5e5e-4529-a9be-112e9074d42a.cfargotunnel.com` (remove conflicting A/AAAA records).

Published applications: add an **Access** allow policy per app, or use hostname-only routing if you want open browser access without login.