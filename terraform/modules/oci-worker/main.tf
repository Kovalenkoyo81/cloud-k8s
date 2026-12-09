locals {
  subnet_cidr = cidrsubnet(var.vcn_cidr, 8, 1) # /16 + 8 bits = /24; index 1 → 10.10.1.0/24
  common_tags = { project = "cloud-k8s", managed_by = "terraform" }
}

resource "oci_core_vcn" "this" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = [var.vcn_cidr]
  display_name   = "${var.name_prefix}-vcn"
  dns_label      = var.name_prefix
  freeform_tags  = local.common_tags
}

resource "oci_core_internet_gateway" "this" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.this.id
  display_name   = "${var.name_prefix}-igw"
  freeform_tags  = local.common_tags
}

resource "oci_core_route_table" "this" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.this.id
  display_name   = "${var.name_prefix}-rt"
  freeform_tags  = local.common_tags
  route_rules {
    network_entity_id = oci_core_internet_gateway.this.id
    description       = "Default route to the internet"
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
  }
}

resource "oci_core_subnet" "this" {
  compartment_id            = var.compartment_ocid
  vcn_id                    = oci_core_vcn.this.id
  availability_domain       = null # regional subnet: spans all ADs.
  cidr_block                = local.subnet_cidr
  display_name              = "${var.name_prefix}-subnet"
  dns_label                 = "workers"
  freeform_tags             = local.common_tags
  prohibit_internet_ingress = false
  route_table_id            = oci_core_route_table.this.id
  security_list_ids         = [oci_core_security_list.this.id]
}

resource "oci_core_security_list" "this" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.this.id
  display_name   = "${var.name_prefix}-sl"
  freeform_tags  = local.common_tags

  egress_security_rules {
    destination      = "0.0.0.0/0"
    protocol         = "all"
    description      = "Allow all outbound traffic"
    destination_type = "CIDR_BLOCK"
    stateless        = false
  }

  dynamic "ingress_security_rules" {
    for_each = var.ssh_allowed_cidrs
    content {
      protocol    = "6" # TCP
      source      = ingress_security_rules.value
      description = "SSH"
      tcp_options {
        min = 22
        max = 22
      }
    }
  }

  dynamic "ingress_security_rules" {
    for_each = var.public_udp_ports
    content {
      protocol    = "17" # UDP
      source      = "0.0.0.0/0"
      description = "UDP ${ingress_security_rules.value}"
      udp_options {
        min = ingress_security_rules.value
        max = ingress_security_rules.value
      }
    }
  }

  ingress_security_rules {
    protocol    = "all"
    source      = var.vcn_cidr
    description = "Allow all traffic within the VCN"
    stateless   = false
  }

  ingress_security_rules {
    protocol    = "1" #ICMP
    source      = "0.0.0.0/0"
    description = "Allow ICMP path MTU Discovery"
    stateless   = false
    icmp_options {
      type = 3
      code = 4
    }
  }
}

