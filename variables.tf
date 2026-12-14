# variables.tf
variable "multipass_path" {
  description = "Optional explicit path to multipass binary (e.g., /snap/bin/multipass). Leave null if on PATH."
  type        = string
  default     = null
}

variable "k8s_version" {
  description = "Kubernetes minor version to install"
  type        = string
  default     = "v1.37"
}

variable "control_plane_count" {
  description = "Number of control plane nodes (use 3 for true etcd HA)"
  type        = number
  default     = 2
}

variable "worker_count" {
  description = "Number of worker nodes"
  type        = number
  default     = 2
}

variable "node_specs" {
  description = "VM sizing for Kubernetes control plane and worker nodes"
  type = object({
    cpus   = number
    memory = string
    disk   = string
  })
  default = {
    cpus   = 2
    memory = "2G"
    disk   = "10G"
  }
}
