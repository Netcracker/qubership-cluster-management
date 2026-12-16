mock_provider "google" {}

variables {
  environment    = "t-s"
  region         = "europe-west3"
  project_id     = "p"
  name           = "nodes"
  location       = "europe-west3-a"
  vpc_id         = "projects/p/global/networks/vpc"
  subnet_ids     = { main = "projects/p/regions/europe-west3/subnetworks/main" }
  ssh_public_key = "ssh-ed25519 AAAA"
  allowed_cidrs  = ["10.0.0.0/16"]
  vms = {
    cp-1 = { roles = ["control-plane", "worker"], instance_type = "e2-standard-4", subnet = "main" }
  }
}

# First in the file: the labels of an existing boot disk are ignored, so this needs an empty state. The VM and the
# data disks get theirs from the provider's default_labels.
run "run_tags_reach_a_new_boot_disk" {
  command = plan
  variables {
    run_tags = { qcm-run-id = "r-1", qcm-owner = "nightly", qcm-flow = "nightly", qcm-expires-at = "1797329400" }
  }
  assert {
    condition     = google_compute_instance.vm["cp-1"].boot_disk[0].initialize_params[0].labels["qcm-expires-at"] == "1797329400"
    error_message = "A new boot disk must carry the run tags"
  }
}

run "private" {
  assert {
    condition     = length(google_compute_instance.vm["cp-1"].network_interface[0].access_config) == 0
    error_message = "A private group gets no external IP"
  }

  assert {
    condition     = output.vms[0].name == "cp-1" && google_compute_instance.vm["cp-1"].tags == toset(["t-s-nodes"])
    error_message = "VMs carry the group tag the firewall rules target"
  }
}

run "public" {
  variables {
    public = true
  }

  assert {
    condition     = length(google_compute_instance.vm["cp-1"].network_interface[0].access_config) == 1
    error_message = "A public group gets an external IP"
  }
}

run "old_inputs" {
  assert {
    condition     = length(google_compute_instance.vm["cp-1"].service_account) == 0
    error_message = "Without service_account the VM has no service account block"
  }

  assert {
    condition     = length(google_compute_instance.vm["cp-1"].attached_disk) == 0
    error_message = "Without data disks nothing is attached"
  }

  assert {
    condition     = length(google_compute_disk.data) == 0 && length(google_compute_address.internal) == 0
    error_message = "Without data disks and private_ip no disk or address exists"
  }

  assert {
    condition     = google_compute_instance.vm["cp-1"].allow_stopping_for_update == null
    error_message = "allow_stopping_for_update stays unset without a service account"
  }

  assert {
    condition     = google_compute_instance.vm["cp-1"].boot_disk[0].initialize_params[0].size == 50
    error_message = "The boot disk size stays 50"
  }

  assert {
    condition     = output.disks == { cp-1 = [] }
    error_message = "A VM without disks maps to an empty list"
  }
}

run "group_disks_and_override" {
  variables {
    data_disks = {
      etcd       = { size_gb = 20, slot = 0, type = "pd-ssd", mount_path = "/var/lib/etcd" }
      containerd = { size_gb = 100, slot = 1 }
    }
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "e2-standard-4", subnet = "main" }
      w-1  = { roles = ["worker"], instance_type = "e2-standard-4", subnet = "main", data_disks = { data = { size_gb = 30, slot = 3, mount_path = "/data" } } }
      w-2  = { roles = ["worker"], instance_type = "e2-standard-4", subnet = "main", data_disks = {} }
    }
  }

  assert {
    condition     = toset(keys(google_compute_disk.data)) == toset(["cp-1/etcd", "cp-1/containerd", "w-1/data"])
    error_message = "Disks follow the group map, the override and the empty override"
  }

  assert {
    condition     = google_compute_disk.data["cp-1/etcd"].name == "t-s-cp-1-etcd" && google_compute_disk.data["cp-1/etcd"].type == "pd-ssd" && google_compute_disk.data["cp-1/containerd"].type == "pd-balanced"
    error_message = "Disk names and types (default pd-balanced) are as documented"
  }

  assert {
    condition     = toset([for d in google_compute_instance.vm["cp-1"].attached_disk : d.device_name]) == toset(["etcd", "containerd"]) && length(google_compute_instance.vm["w-2"].attached_disk) == 0
    error_message = "Disks are attached inline with the key as device name"
  }

  assert {
    condition     = jsonencode([for d in output.disks["cp-1"] : [d.key, d.slot, d.mount_path, d.device]]) == jsonencode([["etcd", 0, "/var/lib/etcd", "/dev/disk/by-id/google-etcd"], ["containerd", 1, null, "/dev/disk/by-id/google-containerd"]]) && output.disks["w-1"][0].device == "/dev/disk/by-id/google-data" && length(output.disks["w-2"]) == 0
    error_message = "The disks output is ordered by slot with the stable device path"
  }
}

run "kms_and_service_account" {
  variables {
    data_disks        = { etcd = { size_gb = 20, slot = 0 } }
    kms_key_self_link = "projects/p/locations/europe-west3/keyRings/r/cryptoKeys/k"
    boot_disk_type    = "pd-ssd"
    service_account   = { email = "vm@p.iam.gserviceaccount.com" }
  }

  assert {
    condition     = google_compute_disk.data["cp-1/etcd"].disk_encryption_key[0].kms_key_self_link == "projects/p/locations/europe-west3/keyRings/r/cryptoKeys/k"
    error_message = "The data disk uses the KMS key"
  }

  assert {
    condition     = google_compute_instance.vm["cp-1"].allow_stopping_for_update == true && google_compute_instance.vm["cp-1"].service_account[0].email == "vm@p.iam.gserviceaccount.com" && google_compute_instance.vm["cp-1"].service_account[0].scopes == toset(["cloud-platform"])
    error_message = "A service account sets allow_stopping_for_update and the default scope"
  }

  assert {
    condition     = google_compute_instance.vm["cp-1"].boot_disk[0].initialize_params[0].type == "pd-ssd"
    error_message = "boot_disk_type reaches the boot disk"
  }
}

run "private_ip" {
  variables {
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "e2-standard-4", subnet = "main", private_ip = "10.0.0.10" }
    }
  }

  assert {
    condition     = google_compute_address.internal["cp-1"].address == "10.0.0.10" && google_compute_address.internal["cp-1"].address_type == "INTERNAL" && google_compute_address.internal["cp-1"].name == "t-s-cp-1"
    error_message = "A fixed IP reserves an internal address named like the VM"
  }

  assert {
    condition     = google_compute_instance.vm["cp-1"].network_interface[0].network_ip == "10.0.0.10"
    error_message = "network_ip comes from the reserved address"
  }
}

run "bad_private_ip" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "e2-standard-4", subnet = "main", private_ip = "not-an-ip" }
    }
  }
  expect_failures = [var.vms]
}

run "bad_slot" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 11 } }
  }
  expect_failures = [var.data_disks]
}

run "bad_slot_in_vm_override" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "e2-standard-4", subnet = "main", data_disks = { etcd = { size_gb = 20, slot = -1 } } }
    }
  }
  expect_failures = [var.vms]
}

run "duplicate_slot" {
  command = plan
  variables {
    data_disks = {
      a = { size_gb = 20, slot = 1 }
      b = { size_gb = 20, slot = 1 }
    }
  }
  expect_failures = [google_compute_disk.data]
}

run "duplicate_slot_after_override" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 20, slot = 1 } }
    vms = {
      cp-1 = { instance_type = "e2-standard-4", subnet = "main", data_disks = { a = { size_gb = 20, slot = 2 }, b = { size_gb = 20, slot = 2 } } }
    }
  }
  expect_failures = [google_compute_disk.data]
}

run "bad_key" {
  command = plan
  variables {
    data_disks = { Etcd = { size_gb = 20, slot = 0 } }
  }
  expect_failures = [var.data_disks]
}

run "relative_mount_path" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, mount_path = "var/lib/etcd" } }
  }
  expect_failures = [var.data_disks]
}

run "duplicate_mount_path" {
  command = plan
  variables {
    data_disks = {
      a = { size_gb = 20, slot = 0, mount_path = "/data" }
      b = { size_gb = 20, slot = 1, mount_path = "/data" }
    }
  }
  expect_failures = [google_compute_disk.data]
}

run "bad_type" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, type = "pd-extreme" } }
  }
  expect_failures = [var.data_disks]
}

run "iops_rejected" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, iops = 3000 } }
  }
  expect_failures = [var.data_disks]
}

run "throughput_rejected" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, throughput = 200 } }
  }
  expect_failures = [var.data_disks]
}

run "caching_rejected" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, caching = "ReadOnly" } }
  }
  expect_failures = [var.data_disks]
}

run "disk_name_too_long" {
  command = plan
  variables {
    data_disks = { "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" = { size_gb = 20, slot = 0 } }
    vms = {
      "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" = { instance_type = "e2-standard-4", subnet = "main" }
    }
  }
  expect_failures = [google_compute_disk.data]
}

run "disk_name_ends_with_dash" {
  command = plan
  variables {
    data_disks = { "etcd-" = { size_gb = 20, slot = 0 } }
  }
  expect_failures = [google_compute_disk.data]
}

run "bad_mount_path" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, mount_path = "/var/my data" } }
  }
  expect_failures = [var.data_disks]
}

run "root_mount_path" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, mount_path = "/" } }
  }
  expect_failures = [var.data_disks]
}

run "zero_size" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 0, slot = 0 } }
  }
  expect_failures = [var.data_disks]
}

run "vm_override_bad_mount_path" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "e2-standard-4", subnet = "main", data_disks = { etcd = { size_gb = 20, slot = 0, mount_path = "/var/my data" } } }
    }
  }
  expect_failures = [var.vms]
}

run "vm_override_zero_size" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "e2-standard-4", subnet = "main", data_disks = { etcd = { size_gb = 0, slot = 0 } } }
    }
  }
  expect_failures = [var.vms]
}

run "ipv6_private_ip" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "e2-standard-4", subnet = "main", private_ip = "fd00::5" }
    }
  }
  expect_failures = [var.vms]
}
