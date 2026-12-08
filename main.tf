resource "multipass_instance" "control_plane" {
  name       = "k8s-control-plane"
  image      = var.ubuntu_image
  cpus       = var.control_plane_cpus
  memory     = var.control_plane_memory
  disk       = var.disk_size
  cloud_init = file("${path.module}/cloud-init.yaml")
}

resource "multipass_instance" "workers" {
  count      = var.worker_count
  name       = "k8s-worker-${count.index + 1}"
  image      = var.ubuntu_image
  cpus       = var.worker_cpus
  memory     = var.worker_memory
  disk       = var.disk_size
  cloud_init = file("${path.module}/cloud-init.yaml")
}
