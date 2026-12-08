output "control_plane_ip" {
  description = "IPv4 address of the Kubernetes control plane VM"
  value       = multipass_instance.control_plane.ipv4
}

output "worker_ips" {
  description = "IPv4 addresses of the Kubernetes worker VMs"
  value = {
    for worker in multipass_instance.workers : worker.name => worker.ipv4
  }
}
