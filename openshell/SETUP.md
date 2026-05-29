# OpenShell Installation on OpenShift

One-time setup for running agents inside NVIDIA OpenShell sandboxes.

## Prerequisites

- OpenShift 4.14+ (tested on OKD 4.20)
- `helm` CLI installed
- `oc` CLI authenticated with cluster-admin
- Kernel with Landlock support (5.13+, verified on 5.14)

## Steps

### 1. Install Agent Sandbox CRDs

```bash
SANDBOX_VERSION=v0.4.6
oc apply -f https://github.com/kubernetes-sigs/agent-sandbox/releases/download/${SANDBOX_VERSION}/install.yaml
```

Verify the controller is running:

```bash
oc get pods -n agent-sandbox-system
```

### 2. Create OpenShell namespace and grant SCCs

```bash
oc new-project openshell

# Grant privileged SCC to all OpenShell service accounts
for sa in openshell-server openshell-workspace-controller openshell-pki-init; do
  oc adm policy add-scc-to-user privileged -z $sa -n openshell
done
```

### 3. Install OpenShell via Helm

```bash
helm repo add openshell https://nvidia.github.io/openshell
helm repo update

helm install openshell openshell/openshell \
  -n openshell \
  -f openshell/values.yaml
```

### 4. Verify installation

```bash
oc get pods -n openshell
oc logs deployment/openshell-server -n openshell | grep "compute driver"
```

You should see: `Using compute driver driver=kubernetes`

## Troubleshooting

- **PKI init job fails**: Check that the `privileged` SCC is granted to the `openshell-pki-init` service account.
- **Workspace pods stuck in Pending**: Verify that the namespace has sufficient resource quota.
- **Network policy blocking egress**: Ensure the `policy.yaml` egress rules match your provider's API endpoints.
