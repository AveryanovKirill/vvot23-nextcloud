terraform {
  required_version = ">= 1.5, < 2.0"
  required_providers {
    yandex = {
      source  = "yandex-cloud/yandex"
      version = "0.250.0"
    }
  }
}

variable "folder_id" { type = string }
variable "zone" {
  type    = string
  default = "ru-central1-d"
}
variable "public_key_path" { type = string }
variable "cidr" {
  type    = string
  default = "10.23.42.0/24"
  validation {
    condition     = can(cidrnetmask(var.cidr)) && endswith(var.cidr, "/24")
    error_message = "Use an IPv4 /24 subnet."
  }
}

locals {
  folder_id          = var.folder_id
  zone               = var.zone
  prefix             = "vvot23"
  dns_name           = "vvot23"
  zone_resource_name = "ru-itiscl-${local.dns_name}"
  domain             = "files.${local.dns_name}.itiscl.ru"
  pub-key            = var.public_key_path
}

provider "yandex" {
  folder_id = local.folder_id
  zone      = local.zone
}

data "yandex_compute_image" "ubuntu" {
  family    = "ubuntu-2404-lts"
  folder_id = "standard-images"
}

data "yandex_dns_zone" "student" {
  name      = local.zone_resource_name
  folder_id = local.folder_id
}

resource "yandex_vpc_network" "net" {
  name = "${local.prefix}-nc-net"
}

resource "yandex_vpc_subnet" "subnet" {
  name           = "${local.prefix}-nc-subnet"
  zone           = local.zone
  network_id     = yandex_vpc_network.net.id
  v4_cidr_blocks = [var.cidr]
}

resource "yandex_vpc_security_group" "web" {
  name       = "${local.prefix}-nc-sg"
  network_id = yandex_vpc_network.net.id
  ingress {
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    protocol       = "ANY"
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "nc" {
  name        = "${local.prefix}-nextcloud"
  platform_id = "standard-v3"
  zone        = local.zone
  resources {
    cores         = 4
    memory        = 8
    core_fraction = 100
  }
  scheduling_policy {
    preemptible = true
  }
  boot_disk {
    auto_delete = true
    initialize_params {
      name     = "${local.prefix}-nc-boot"
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-ssd"
      size     = 20
    }
  }
  network_interface {
    subnet_id          = yandex_vpc_subnet.subnet.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.web.id]
  }
  metadata = {
    ssh-keys = "ubuntu:${trimspace(file(pathexpand(local.pub-key)))}"
  }
}

resource "yandex_dns_recordset" "files" {
  zone_id = data.yandex_dns_zone.student.id
  name    = "${local.domain}."
  type    = "A"
  ttl     = 600
  data    = [yandex_compute_instance.nc.network_interface[0].nat_ip_address]
  lifecycle {
    precondition {
      condition     = data.yandex_dns_zone.student.public && data.yandex_dns_zone.student.zone == "${local.dns_name}.itiscl.ru."
      error_message = "Verify the existing public student DNS zone."
    }
  }
}

output "vm_public_ip" {
  value = yandex_compute_instance.nc.network_interface[0].nat_ip_address
}

output "domain" {
  value = local.domain
}
