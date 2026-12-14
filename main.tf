locals {
  mp_cmd = coalesce(var.multipass_path, "multipass")

  # Generate sets of node names from your count variables
  cp_names     = toset([for i in range(1, var.control_plane_count + 1) : "k8s-cp-${i}"])
  worker_names = toset([for i in range(1, var.worker_count + 1) : "k8s-worker-${i}"])

  # Primary control plane is always k8s-cp-1; secondary planes are everything else
  primary_cp    = "k8s-cp-1"
  secondary_cps = setsubtract(local.cp_names, [local.primary_cp])
}

# 1. Provision Load Balancer VM
resource "multipass_instance" "lb" {
  name                = "k8s-lb"
  cpus                = 1
  memory              = "1G"
  disk                = "5G"
  wait_for_cloud_init = true
  cloud_init          = file("${path.module}/templates/haproxy.yaml.tftpl")
}

# 2. Provision Control Plane VMs with for_each
resource "multipass_instance" "control_plane" {
  for_each = local.cp_names

  name                = each.key
  cpus                = var.node_specs.cpus
  memory              = var.node_specs.memory
  disk                = var.node_specs.disk
  wait_for_cloud_init = true
  cloud_init = templatefile("${path.module}/templates/k8s-node.yaml.tftpl", {
    k8s_version = var.k8s_version
  })
}

# 3. Provision Worker VMs with for_each
resource "multipass_instance" "worker" {
  for_each = local.worker_names

  name                = each.key
  cpus                = var.node_specs.cpus
  memory              = var.node_specs.memory
  disk                = var.node_specs.disk
  wait_for_cloud_init = true
  cloud_init = templatefile("${path.module}/templates/k8s-node.yaml.tftpl", {
    k8s_version = var.k8s_version
  })
}

# 4. Configure HAProxy on Load Balancer with Control Plane IPs
resource "null_resource" "configure_lb" {
  depends_on = [
    multipass_instance.lb,
    multipass_instance.control_plane
  ]

  triggers = {
    cp_ips = join(",", [for cp in values(multipass_instance.control_plane) : try(cp.ipv4[0], "")])
  }


  provisioner "local-exec" {
    command = <<-EOT
      ${local.mp_cmd} exec ${multipass_instance.lb.name} -- sudo bash -c 'cat <<EOF > /etc/haproxy/haproxy.cfg
global
    log /dev/log local0
    daemon

defaults
    log     global
    mode    tcp
    option  tcplog
    timeout connect 10s
    timeout client  1m
    timeout server  1m

frontend k8s-api
    bind *:6443
    default_backend k8s-masters

backend k8s-masters
    balance roundrobin
    option tcp-check
${join("\n", [for name, cp in multipass_instance.control_plane : "    server ${name} ${try(cp.ipv4[0], "")}:6443 check"])}
EOF'
      ${local.mp_cmd} exec ${multipass_instance.lb.name} -- sudo systemctl restart haproxy
    EOT
  }
}

# 5. Initialize Primary Control Plane (k8s-cp-1) & Install Calico CNI
resource "null_resource" "init_primary_cp" {
  depends_on = [null_resource.configure_lb]

  provisioner "local-exec" {
    command = <<-EOT
      ${local.mp_cmd} exec ${multipass_instance.control_plane[local.primary_cp].name} -- sudo kubeadm init \
        --control-plane-endpoint="${multipass_instance.lb.ipv4[0]}:6443" \
        --upload-certs \
        --pod-network-cidr="10.244.0.0/16"

      ${local.mp_cmd} exec ${multipass_instance.control_plane[local.primary_cp].name} -- bash -c '
        mkdir -p $HOME/.kube
        sudo cp /etc/kubernetes/admin.conf $HOME/.kube/config
        sudo chown $(id -u):$(id -g) $HOME/.kube/config
        curl -sL https://raw.githubusercontent.com/projectcalico/calico/v3.29.1/manifests/calico.yaml | \
          sed -e "s|# - name: CALICO_IPV4POOL_CIDR|- name: CALICO_IPV4POOL_CIDR|" \
              -e "s|#   value: \"192.168.0.0/16\"|  value: \"10.244.0.0/16\"|" | \
          kubectl apply -f -
      '
    EOT
  }
}

# 6. Join Secondary Control Plane Nodes (k8s-cp-2, etc.)
resource "null_resource" "join_secondary_cp" {
  for_each   = local.secondary_cps
  depends_on = [null_resource.init_primary_cp]

  provisioner "local-exec" {
    command = <<-EOT
      CERT_KEY=$(${local.mp_cmd} exec ${multipass_instance.control_plane[local.primary_cp].name} -- sudo kubeadm init phase upload-certs --upload-certs 2>/dev/null | tail -n 1 | tr -d '\r')
      JOIN_CMD=$(${local.mp_cmd} exec ${multipass_instance.control_plane[local.primary_cp].name} -- sudo kubeadm token create --print-join-command | tr -d '\r')
      ${local.mp_cmd} exec ${multipass_instance.control_plane[each.key].name} -- sudo $JOIN_CMD --control-plane --certificate-key $CERT_KEY
    EOT
  }
}

# 7. Join Worker Nodes
resource "null_resource" "join_workers" {
  for_each   = local.worker_names
  depends_on = [null_resource.init_primary_cp]

  provisioner "local-exec" {
    command = <<-EOT
      JOIN_CMD=$(${local.mp_cmd} exec ${multipass_instance.control_plane[local.primary_cp].name} -- sudo kubeadm token create --print-join-command | tr -d '\r')
      ${local.mp_cmd} exec ${multipass_instance.worker[each.key].name} -- sudo $JOIN_CMD
    EOT
  }
}

# 8. Download kubeconfig to local workspace
resource "multipass_file_download" "kubeconfig" {
  depends_on  = [null_resource.init_primary_cp]
  instance    = multipass_instance.control_plane[local.primary_cp].name
  source      = "/home/ubuntu/.kube/config"
  destination = "${path.module}/kubeconfig"
}
