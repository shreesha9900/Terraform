########################################
# Variables  ONLY vCenter login
########################################

variable "vsphere_server" {
  type        = string
  description = "vCenter server FQDN/IP (NO https://)"
}

variable "vsphere_user" {
  type        = string
  description = "vCenter username"
}

variable "vsphere_password" {
  type        = string
  sensitive   = true
  description = "vCenter password"
}

########################################
# Providers
########################################

terraform {
  required_providers {
    vsphere = {
      source  = "hashicorp/vsphere"
      version = "~> 2.5"
    }
    external = {
      source  = "hashicorp/external"
      version = "~> 2.0"
    }
  }
}

provider "vsphere" {
  user                 = var.vsphere_user
  password             = var.vsphere_password
  vsphere_server       = var.vsphere_server
  allow_unverified_ssl = true
}

########################################
# AUTO-RUN PowerShell: CSV  servers list
########################################

data "external" "servers_from_csv" {
  program = ["powershell", "-File", "${path.module}/vmwarePS.ps1"]
}

locals {
  # servers is now a LIST of objects (one per CSV row)
  servers = jsondecode(data.external.servers_from_csv.result.servers)

  # Use first row for global env settings
  vsphere_datacenter = local.servers[0].datacenter
  vsphere_cluster    = local.servers[0].cluster
  vm_folder          = local.servers[0].vm_folder
  dns_domain         = local.servers[0].dns_domain
  dns_servers        = split(";", local.servers[0].dns_servers)
  netmask1           = tonumber(local.servers[0].netmask1)
  netmask2           = tonumber(local.servers[0].netmask2)
  gateway1           = local.servers[0].gateway1

  # Per VM map keyed by server_name
  servers_by_name = {
    for s in local.servers : s.server_name => merge(s, {
      cpu       = tonumber(s.cpu)
      memory_mb = tonumber(s.memory_mb)
      disk1_gb  = tonumber(s.disk1_gb)
      disk2_gb  = tonumber(s.disk2_gb)
    })
  }
}



########################################
# Data sources
########################################

data "vsphere_datacenter" "dc" {
  name = local.vsphere_datacenter
}

data "vsphere_compute_cluster" "cluster" {
  name          = local.vsphere_cluster
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_virtual_machine" "template" {
  for_each      = local.servers_by_name
  name          = each.value.template_name
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_datastore" "ds" {
  for_each      = local.servers_by_name
  name          = each.value.datastore
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "net1" {
  for_each      = local.servers_by_name
  name          = each.value.vlan1
  datacenter_id = data.vsphere_datacenter.dc.id
}

data "vsphere_network" "net2" {
  for_each      = local.servers_by_name
  name          = each.value.vlan2
  datacenter_id = data.vsphere_datacenter.dc.id
}

########################################
# VM resource: Linux/Windows + 2 VLANs + 2 extra Disks
########################################

resource "vsphere_virtual_machine" "vm" {
  for_each         = local.servers_by_name
  name             = each.value.server_name
  resource_pool_id = data.vsphere_compute_cluster.cluster.resource_pool_id
  datastore_id     = data.vsphere_datastore.ds[each.key].id
  folder           = local.vm_folder

  num_cpus         = each.value.cpu        # Total CPUs from CSV (4, 8, 16...)
  num_cpu_cores_per_socket =  each.value.cpu > 0 ? max(1, each.value.cpu / 2) : 1
  memory   = each.value.memory_mb

  guest_id  = data.vsphere_virtual_machine.template[each.key].guest_id
  scsi_type = data.vsphere_virtual_machine.template[each.key].scsi_type

  # NIC 1 (only if ip1 exists and vlan1 exists)
dynamic "network_interface" {
  for_each = length(trimspace(each.value.ip1)) > 0 && length(trimspace(each.value.vlan1)) > 0 ? [1] : []
  content {
    network_id   = data.vsphere_network.net1[each.key].id
    adapter_type = each.value.network_adapter_type
  }
}

# NIC 2 (only if ip2 exists and vlan2 exists)  
dynamic "network_interface" {
  for_each = length(trimspace(each.value.ip2)) > 0 && length(trimspace(each.value.vlan2)) > 0 ? [1] : []
  content {
    network_id   = data.vsphere_network.net2[each.key].id
    adapter_type = each.value.network_adapter_type
  }
}


  # Boot disk from template
  disk {
    label            = "disk0"
    size             = data.vsphere_virtual_machine.template[each.key].disks.0.size
    eagerly_scrub    = data.vsphere_virtual_machine.template[each.key].disks.0.eagerly_scrub
    thin_provisioned = data.vsphere_virtual_machine.template[each.key].disks.0.thin_provisioned
  }

  # Extra disk 1 (only if size > 0)
  dynamic "disk" {
    for_each = each.value.disk1_gb > 0 ? [1] : []
    content {
      label       = "disk1"
      size        = each.value.disk1_gb
      unit_number = 1
    }
  }

  # Extra disk 2 (only if size > 0)
  dynamic "disk" {
    for_each = each.value.disk2_gb > 0 ? [1] : []
    content {
      label       = "disk2"
      size        = each.value.disk2_gb
      unit_number = 2
    }
  }

  clone {
    template_uuid = data.vsphere_virtual_machine.template[each.key].id

    customize {
      # Linux VMs
      dynamic "linux_options" {
        for_each = lower(each.value.os) == "linux" ? [1] : []
        content {
          host_name = each.value.server_name
          domain    = local.dns_domain
        }
      }

      # Windows VMs
      dynamic "windows_options" {
        for_each = lower(each.value.os) == "windows" ? [1] : []
        content {
          computer_name  = each.value.server_name
          admin_password = "Nav1S1te"  # CHANGE THIS!
          workgroup      = "WORKGROUP"
        }
      }

      # Network config for both NICs
      network_interface {
        ipv4_address = each.value.ip1
        ipv4_netmask = local.netmask1
      }

      network_interface {
        ipv4_address = each.value.ip2
        ipv4_netmask = local.netmask2
      }

      ipv4_gateway    = local.gateway1
      dns_server_list = local.dns_servers
      dns_suffix_list = [local.dns_domain]
    }
  }
}
