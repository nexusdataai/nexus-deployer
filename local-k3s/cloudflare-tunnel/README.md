# Cloudflare Tunnel (local K3s)

Exposes product UIs on **local-cluster** via in-cluster `cloudflared`. TLS and DNS are at Cloudflare; origins are frontend ClusterIP services (nginx proxies `/api` to backends).

## Public hostnames

Same layout as **prod-tunnel** on `yourbrain.live`, but this cluster uses **nexus-stage-hostinger** and the **`yourbrain.tech`** zone:

| Prod (`yourbrain.live`) | Stage (this K3s cluster) | Origin (HTTP) |
|---------------------------|--------------------------|---------------|
| `ontology.yourbrain.live` | `ontology.yourbrain.tech` | `http://ontology-local-frontend-svc.ontology-local.svc.cluster.local:8080` |
| `simulator.yourbrain.live` | `simulator.yourbrain.tech` | `http://simulator-local-frontend-svc.simulator-local.svc.cluster.local:8080` |
| `ai-engine.yourbrain.live` | `ai-engine.yourbrain.tech` | `http://ai-engine-local-frontend-svc.ai-engine-local.svc.cluster.local:8080` |
| `sre.yourbrain.live` | `sre.yourbrain.tech` | `http://nexus-sre-local-frontend-svc.nexus-sre-local.svc.cluster.local:8080` |
| (Revup / Revenue App) | `revup.yourbrain.tech` | `http://telco-revup-local-frontend-svc.telco-revup-local.svc.cluster.local:8080` |

In Zero Trust → **Routes** (or Public Hostnames), add all five rows for **Published application** or plain HTTP hostname routing. Each DNS name must be a **proxied CNAME** to `<tunnel-id>.cfargotunnel.com` (not a bare A record).

Bulk DNS + ingress (API token required):

```bash
export CLOUDFLARE_API_TOKEN='...'
./ensure-all-tunnel-hostnames.sh
```

Legacy single-host helper: `./ensure-tunnel-hostname.sh ontology`
| `https://fde-training.yourbrain.live` | `http://nexus-training-api.training-local.svc.cluster.local:8000` (`nexus-training/deploy/k8s/`) |
| `https://fde.yourbrain.live` | S3/CloudFront UI (`nexus-training-website-root`; see `nexus-training/deploy/deploy-ui-s3.sh`) |

Configure these as **Public Hostnames** on your tunnel in Cloudflare Zero Trust (HTTP to origin, no TLS verify needed for internal HTTP).

Prefer **Tunnel → Public Hostname** (plain HTTP origin). If routes show **Published application**, Cloudflare Access may block browsers until you add an allow policy (or remove the app and use hostname-only routing).

### Troubleshooting **Error 502** (DNS fixed, route correct)

`cloudflared` may resolve `*.svc.cluster.local` via **public** DNS and dial `127.0.0.1:8080` (see `kubectl logs -n cloudflare deploy/cloudflared`).

After deploying capabilities, run:

```bash
./patch-cloudflared-hostaliases.sh
```

That pins each tunnel origin hostname to its Kubernetes **ClusterIP** via pod `hostAliases`. Re-run if you recreate frontend Services.

### Troubleshooting **Error 1033** / **530** (tunnel route looks correct)

The in-cluster origin is usually fine; the public error means Cloudflare is not routing the hostname to your active tunnel connector.

1. **Tunnel ID** — `kubectl logs -n cloudflare deploy/cloudflared | grep tunnelID=` must match the tunnel where you added the route (e.g. `nexus-stage-hostinger`).
2. **DNS (most common)** — In **DNS** for `yourbrain.tech`, `ontology` must be a **proxied CNAME** to  
   `<tunnel-id>.cfargotunnel.com`, **not** a standalone **A** record to `104.21.x.x` / `172.67.x.x`.  
   A records alone produce **Error 1033** even when the tunnel ingress URL is correct.
3. **Automated fix** — with a Cloudflare **API** token (not the cloudflared run token):

   ```bash
   export CLOUDFLARE_API_TOKEN='...'
   ./ensure-tunnel-hostname.sh ontology
   ```

4. **In-cluster check** (should be HTTP 200):

   ```bash
   kubectl run curl-test --rm -i --restart=Never --image=curlimages/curl -- \
     curl -sS -o /dev/null -w '%{http_code}\n' \
     http://ontology-local-frontend-svc.ontology-local.svc.cluster.local:8080/
   ```

### Troubleshooting “site loads but API/UI is blank”

Frontends must forward `X-Forwarded-Proto: https` to backends (use `CF-Connecting-IP` on the origin hop) and rewrite backend redirects with `proxy_redirect http:// https://`. Without that, APIs redirect to `http://…` and the browser blocks mixed content. Redeploy frontends after updating nginx configs, or patch the frontend ConfigMaps and `kubectl rollout restart` the frontend Deployments.

## If public sites show Cloudflare 502

Product Deployments are often scaled to **0** when idle. Wake them:

```bash
./local-k3s/wake-local-products.sh
```

Then confirm `cloudflared` logs stop reporting `Unable to reach the origin service`.

## Deploy

```bash
export KUBECONFIG=/opt/mycode/nexus/nexus-deployer/aws-login/.kube/config
kubectl config use-context local-cluster

kubectl apply -f namespace.yaml

kubectl create secret generic cloudflared-token \
  -n cloudflare \
  --from-literal=TUNNEL_TOKEN='<token-from-zero-trust>' \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f deployment.yaml
kubectl rollout status deployment/cloudflared -n cloudflare
kubectl logs -n cloudflare deploy/cloudflared --tail=30
```

## Ontology simulator link

```bash
kubectl set env deployment/ontology-local-backend -n ontology-local \
  SIMULATOR_UI_URL=https://simulator.yourbrain.tech
```

## Security

- Do not commit tunnel tokens. Use `secret.example.yaml` as documentation only.
- Do not route `nexus-local` infra (MinIO, Redis, Postgres) through the tunnel.
- Use Cloudflare Access on each public hostname for dev/staging.

## Rotate token

Update the secret and restart:

```bash
kubectl delete secret cloudflared-token -n cloudflare
kubectl create secret generic cloudflared-token -n cloudflare --from-literal=TUNNEL_TOKEN='<new-token>'
kubectl rollout restart deployment/cloudflared -n cloudflare
```
