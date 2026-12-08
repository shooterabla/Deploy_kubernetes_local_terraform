variable "ubuntu_image" {
  description = "Ubuntu image release for the Multipass VMs"
  type        = string
  default     = "24.04"
}

variable "worker_count" {
  description = "Number of Kubernetes worker nodes to create"
  type        = number
  default     = 2
}

variable "control_plane_cpus" {
  description = "Number of CPUs for the control plane node"
  type        = number
  default     = 2
}

variable "control_plane_memory" {
  description = "RAM allocated to the control plane node"
  type        = string
  default     = "4G"
}

variable "worker_cpus" {
  description = "Number of CPUs for each worker node"
  type        = number
  default     = 2
}

variable "worker_memory" {
  description = "RAM allocated to each worker node"
  type        = string
  default     = "2G"
}

variable "disk_size" {
  description = "Disk size for each VM"
  type        = string
  default     = "15G"
}
