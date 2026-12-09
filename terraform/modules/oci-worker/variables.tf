variable "tenancy_ocid" {
  type        = string
  description = "OCID of the tenancy, used to look up availability domains"
}

variable "compartment_ocid" {
  type        = string
  description = "OCID of the compartment for module resources."
}

variable "workers" {
  description = "Worker VMs: name => shape parameters. Always Free A1 total: 2 OCPU, 12 GB, 200 GB disk"
  type = map(object({
    ocpus          = number
    memory_in_gbs  = number
    boot_volume_gb = number
  }))

  validation {
    condition     = sum([for w in values(var.workers) : w.ocpus]) <= 2
    error_message = "Total OCPUs exceed the Always Free A1 limit (2)."
  }
  validation {
    condition     = sum([for w in values(var.workers) : w.memory_in_gbs]) <= 12
    error_message = "Total memory exceeds the Always Free A1 limit (12)."
  }
  validation {
    condition     = alltrue([for w in values(var.workers) : w.boot_volume_gb >= 50])
    error_message = "Every worker boot volume must be at least 50 GB (OCI minimum)."
  }
  validation {
    condition     = sum([for w in values(var.workers) : w.boot_volume_gb]) <= 200
    error_message = "Total boot volume size exceeds the Always Free limit (200 GB)."
  }
}

variable "name_prefix" {
  type        = string
  description = "Prefix for network resource names, e.g. \"lab\" gives lab-vcn, lab-subnet, lab-igw. VM names come from the keys of var.workers"
}

variable "vcn_cidr" {
  type        = string
  description = "CIDR block of the VCN, e.g. \"10.10.0.0/16\". Must not overlap with other clouds, wg0, pod or service CIDRs"

  validation {
    condition     = can(cidrhost(var.vcn_cidr, 0))
    error_message = "vcn_cidr must be a valid IPv4 CIDR, e.g. \"10.10.0.0/16\"."
  }
}

variable "ssh_public_key" {
  type        = string
  description = "SSH public key (file contents, not a path) for the default image user, e.g. \"ssh-ed25519 AAAA... user@host\""

  validation {
    condition     = startswith(var.ssh_public_key, "ssh-ed25519 ") || startswith(var.ssh_public_key, "ssh-rsa ")
    error_message = "ssh_public_key must be an OpenSSH public key starting with \"ssh-ed25519 \" or \"ssh-rsa \"."
  }
}

variable "ssh_allowed_cidrs" {
  type        = list(string)
  description = "CIDRs allowed to reach SSH (22/tcp) from the internet, e.g. [\"88.45.12.7/32\"]. [] closes SSH from outside"

  validation {
    condition     = alltrue([for c in var.ssh_allowed_cidrs : can(cidrhost(c, 0))])
    error_message = "Every ssh_allowed_cidrs element must be a valid IPv4 CIDR, e.g. \"88.45.12.7/32\"."
  }
}

variable "public_udp_ports" {
  type        = list(number)
  default     = [51820]
  description = "UDP ports allowed to reach from the internet, e.g. 51820."

  validation {
    condition     = alltrue([for p in var.public_udp_ports : p >= 1 && p <= 65535])
    error_message = "Every public_udp_ports element must be a port number between 1 and 65535."
  }
}
