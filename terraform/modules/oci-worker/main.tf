locals {
  subnet_cidr         = cidrsubnet(var.vcn_cidr, 8, 1) # /16 + 8 bits = /24; index 1 → 10.10.1.0/24
  common_tags         = { project = "cloud-k8s", managed_by = "terraform" }
  availability_domain = data.oci_identity_availability_domains.this.availability_domains[0].name
  shape               = "VM.Standard.A1.Flex"
  image_id            = data.oci_core_images.ubuntu.images[0].id
}

data "oci_identity_availability_domains" "this" {
  compartment_id = var.tenancy_ocid
}

data "oci_core_images" "ubuntu" {
  compartment_id           = var.compartment_ocid
  operating_system         = "Canonical Ubuntu"
  operating_system_version = "24.04"
  shape                    = local.shape
  state                    = "AVAILABLE"
  sort_by                  = "TIMECREATED"
  sort_order               = "DESC"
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

resource "oci_core_instance" "this" {
  for_each = var.workers

  display_name        = each.key
  shape               = local.shape
  freeform_tags       = local.common_tags
  compartment_id      = var.compartment_ocid
  availability_domain = local.availability_domain

  source_details {
    source_type             = "image"
    source_id               = local.image_id
    boot_volume_size_in_gbs = each.value.boot_volume_gb
  }

  shape_config {
    memory_in_gbs = each.value.memory_in_gbs
    ocpus         = each.value.ocpus
  }

  create_vnic_details {
    freeform_tags    = local.common_tags
    hostname_label   = each.key
    subnet_id        = oci_core_subnet.this.id
    assign_public_ip = true
  }

  metadata = { ssh_authorized_keys = var.ssh_public_key }
}

