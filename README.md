# Multi-Control-Plane Kubernetes Cluster on Multipass (Terraform)

Automated Infrastructure-as-Code (IaC) setup that provisions a multi-node Kubernetes cluster locally using **Terraform**, **Canonical Multipass**, **HAProxy**, and **cloud-init**.

---

## Architecture Overview

By default, this configuration provisions **5 Ubuntu 24.04 LTS virtual machines**:

| VM Name | Role | Specs | Software & Purpose |
| :--- | :--- | :--- | :--- |
| **`k8s-lb`** | Load Balancer | 1 vCPU, 1 GB RAM, 5 GB Disk | Runs **HAProxy** on TCP port `6443`, routing API traffic round-robin across all control planes. |
| **`k8s-cp-1`** | Primary Control Plane | 2 vCPU, 2 GB RAM, 10 GB Disk | Bootstraps the cluster via `kubeadm init`, runs `etcd`, API server, scheduler, controller manager, and installs **Calico CNI**. |
| **`k8s-cp-2`** | Secondary Control Plane | 2 vCPU, 2 GB RAM, 10 GB Disk | Joins via `kubeadm join --control-plane` to run a second API server and stacked `etcd` member. |
| **`k8s-worker-1`** | Worker Node | 2 vCPU, 2 GB RAM, 10 GB Disk | Runs `containerd` and `kubelet` for application workloads. |
| **`k8s-worker-2`** | Worker Node | 2 vCPU, 2 GB RAM, 10 GB Disk | Runs `containerd` and `kubelet` for application workloads. |

> **High Availability Note:** Running 2 control planes with stacked `etcd` allows you to practice multi-control-plane bootstrapping, but does not provide true `etcd` quorum failover (if 1 of 2 nodes fails, `etcd` loses majority). Set `control_plane_count = 3` if testing true HA failover.

---

## Prerequisites

Ensure the following tools and resources are available on your host machine:

* **Canonical Multipass** installed and running (`multipass version`)
* **Terraform** `>= 1.6.0` (`terraform -v`)
* **`kubectl`** CLI installed locally to interact with the cluster
* **System Resources:** At least **10 GB of free RAM**, **9 vCPUs**, and **45 GB of disk space**

---

## Project Structure

```text
multipass-k8s/
├── providers.tf               # Configures todoroff/multipass and hashicorp/null providers
├── variables.tf               # Input variables (node counts, VM specs, K8s version, multipass_path)
├── main.tf                    # VM provisioning (for_each), HAProxy setup, and kubeadm bootstrap chain
├── outputs.tf                 # Displays assigned VM IPs and the KUBECONFIG export command
├── templates/
│   ├── haproxy.yaml.tftpl     # cloud-init config that installs HAProxy on k8s-lb
│   └── k8s-node.yaml.tftpl    # cloud-init config that prepares OS, containerd, and kubeadm tools
├── .gitignore                 # Excludes .terraform/, *.tfstate, *.tfvars, and generated kubeconfig
└── README.md                  # Project documentation
```

---

## How It Works (Execution Flow)

Terraform orchestrates the cluster in four sequential phases using `wait_for_cloud_init = true` and explicit `depends_on` chains:

1. **Parallel VM Provisioning (`multipass_instance`):**
   * Launches `k8s-lb`, control planes, and workers simultaneously using `for_each` sets generated in `locals`.
   * Executes `cloud-init` on first boot to disable swap, load `overlay` and `br_netfilter` kernel modules, enable IPv4 forwarding, configure `containerd` (`SystemdCgroup = true`), and install `kubelet`, `kubeadm`, and `kubectl`.
2. **Dynamic Load Balancer Configuration (`null_resource.configure_lb`):**
   * Collects the newly assigned private IPv4 addresses of all control planes.
   * Writes `/etc/haproxy/haproxy.cfg` on `k8s-lb` with health-checked backend entries and restarts HAProxy.
   * Uses `triggers` watching control plane IPs so scaling `control_plane_count` automatically updates HAProxy without recreating the VM.
3. **Primary Control Plane Initialization (`null_resource.init_primary_cp`):**
   * Runs `kubeadm init` on `k8s-cp-1` targeting `--control-plane-endpoint="<LB_IP>:6443"` with `--upload-certs`.
   * Configures local `kubectl` access on `k8s-cp-1` and applies the **Calico CNI** manifest (`192.168.0.0/16`).
4. **Cluster Join & Credential Export (`join_secondary_cp`, `join_workers`, `kubeconfig`):**
   * Generates fresh join tokens and certificate decryption keys on `k8s-cp-1`.
   * Joins secondary control planes (`--control-plane`) and worker nodes in parallel.
   * Downloads `/home/ubuntu/.kube/config` from `k8s-cp-1` to `./kubeconfig` on your host machine.

---

## Usage Guide

### 1. Initialize Terraform
Download the `todoroff/multipass` and `hashicorp/null` providers:
```bash
terraform init
```

### 2. Configure Multipass Binary Path (If Needed)
If `multipass` is installed outside `/usr/bin/multipass` (e.g., `/snap/bin/multipass` on Linux or `/usr/local/bin/multipass` on macOS), create a local `terraform.tfvars` file (ignored by Git):
```hcl
multipass_path = "/snap/bin/multipass"
```

### 3. Preview & Deploy the Cluster
Review the execution plan and spin up the infrastructure:
```bash
terraform plan
terraform apply -auto-approve
```

### 4. Connect with `kubectl`
Run the export command printed in Terraform's outputs:
```bash
export KUBECONFIG=\$(pwd)/kubeconfig
kubectl get nodes -o wide
```

---

## Customization

Override default values in `terraform.tfvars` or via `-var` flags:

| Variable | Description | Default |
| :--- | :--- | :--- |
| `multipass_path` | Custom path to the `multipass` CLI binary | `null` (auto-detect on `PATH`) |
| `k8s_version` | Kubernetes minor version installed from `pkgs.k8s.io` | `"1.32"` |
| `control_plane_count` | Number of control plane VMs (`k8s-cp-1..N`) | `2` |
| `worker_count` | Number of worker VMs (`k8s-worker-1..N`) | `2` |
| `node_specs` | Object defining `cpus`, `memory`, and `disk` per K8s node | `{ cpus = 2, memory = "2G", disk = "10G" }` |

Example `terraform.tfvars` for a 3-control-plane HA cluster:
```hcl
control_plane_count = 3
worker_count        = 3
k8s_version         = "1.32"
```

---

## Teardown & Cleanup

To destroy all Multipass VMs and remove the local cluster:
```bash
terraform destroy -auto-approve
rm -f kubeconfig
```

---

## Troubleshooting

* **`fork/exec /usr/bin/multipass: no such file or directory`:**
  Run `which multipass` on your host and set `multipass_path` in `terraform.tfvars` or add Multipass's folder to your `$PATH`.
* **Nodes stay in `NotReady` state after `apply`:**
  Give Calico pods 1–2 minutes to finish pulling images and initializing (`kubectl get pods -n kube-system`).
* **Inspecting `cloud-init` logs inside a VM:**
  If a VM fails during provisioning, inspect its boot logs directly:
  ```bash
  multipass exec k8s-cp-1 -- sudo cat /var/log/cloud-init-output.log
  ```
