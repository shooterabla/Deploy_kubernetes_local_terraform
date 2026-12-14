output "load_balancer_ip" {
  description = "Private IPv4 address of the HAProxy load balancer"
  value       = try(multipass_instance.lb.ipv4[0], "pending")
}

output "control_plane_ips" {
  description = "Private IPv4 addresses of the Kubernetes control plane nodes"
  value       = { for name, cp in multipass_instance.control_plane : name => try(cp.ipv4[0], "pending") }
}

output "worker_ips" {
  description = "Private IPv4 address of the HAProxy worker nodes"
  value       = { for name, w in multipass_instance.worker : name => try(w.ipv4[0], "pending") }
}

output "kubeconfig_command" {
  description = "Run this command to use kubectl with your new cluster"
  value       = "export KUBECONFIG=${abspath(path.module)}/kubeconfig && kubectl get nodes -o wide"
}
