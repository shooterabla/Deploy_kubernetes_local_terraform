terraform {
  required_version = ">= 1.6.0"

  required_providers {
    multipass = {
      source  = "todoroff/multipass"
      version = "~> 2.3"
    }
  }
}


provider "multipass" {
  multipass_path  = var.multipass_path # optional
  command_timeout = 600                # optional, seconds
  default_image   = "24.04"            # optional
}
