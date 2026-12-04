mock_provider "aws" {
  mock_resource "aws_instance" {
    defaults = { public_ip = "203.0.113.5", private_ip = "10.0.0.5" }
  }
}

variables {
  environment    = "t-s"
  name           = "nodes"
  vpc_id         = "vpc-1"
  subnet_ids     = { a = "subnet-a" }
  ami_id         = "ami-1"
  ssh_public_key = "ssh-ed25519 AAAA"
  ports          = [22, 6443]
  allowed_cidrs  = ["10.0.0.0/16"]
  vms = {
    cp-1 = { roles = ["control-plane", "worker"], instance_type = "m5.large", subnet = "a" }
  }
}

run "private" {
  assert {
    condition = jsonencode(output.vms) == jsonencode([{
      address          = "10.0.0.5"
      internal_address = "10.0.0.5"
      name             = "cp-1"
      roles            = ["control-plane", "worker"]
    }])
    error_message = "Unexpected vms output: ${jsonencode(output.vms)}"
  }

  assert {
    condition     = !aws_instance.vm["cp-1"].associate_public_ip_address && length(aws_vpc_security_group_ingress_rule.ports) == 2
    error_message = "A private group gets no public IP and one rule per port and CIDR"
  }
}

run "public" {
  variables {
    public = true
  }

  assert {
    condition     = output.vms[0].address == "203.0.113.5"
    error_message = "A public group reports its public address"
  }
}

# Old input set: nothing new is planned, the VM keeps today's values. root volume_type/iops/throughput, user_data and
# iam_instance_profile are optional and computed, so the mock fills them with random values: that they stay unset for
# an existing VM is checked against real state by `task test:upgrade-plan`, not here.
run "old_inputs" {
  command = plan

  assert {
    condition     = aws_instance.vm["cp-1"].root_block_device[0].encrypted && aws_instance.vm["cp-1"].root_block_device[0].volume_size == 50
    error_message = "The root volume stays encrypted and 50 GB"
  }

  assert {
    condition     = length(aws_ebs_volume.data) == 0 && length(aws_volume_attachment.data) == 0
    error_message = "No data disks without data_disks"
  }

  assert {
    condition     = jsonencode(output.disks) == jsonencode({ cp-1 = [] })
    error_message = "A VM without disks maps to an empty list: ${jsonencode(output.disks)}"
  }
}

run "disks_group_and_override" {
  variables {
    data_disks = {
      etcd       = { size_gb = 20, slot = 0, mount_path = "/var/lib/etcd" }
      containerd = { size_gb = 100, slot = 1, type = "gp3", iops = 4000, throughput = 250, mount_path = "/var/lib/containerd" }
    }
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "m5.large", subnet = "a" }
      cp-2 = { roles = ["control-plane"], instance_type = "m5.large", subnet = "a", data_disks = {} }
      w-1  = { roles = ["worker"], instance_type = "m5.large", subnet = "a", data_disks = { data = { size_gb = 10, slot = 3, type = "st1" } } }
    }
  }

  assert {
    condition     = jsonencode(sort(keys(aws_ebs_volume.data))) == jsonencode(["cp-1/containerd", "cp-1/etcd", "w-1/data"]) && jsonencode(sort(keys(aws_volume_attachment.data))) == jsonencode(["cp-1/containerd", "cp-1/etcd", "w-1/data"])
    error_message = "The group disks go to cp-1, cp-2 has none and w-1 has its own: ${jsonencode(keys(aws_ebs_volume.data))}"
  }

  assert {
    condition = (
      aws_volume_attachment.data["cp-1/etcd"].device_name == "/dev/sdf" &&
      aws_volume_attachment.data["cp-1/containerd"].device_name == "/dev/sdg" &&
      aws_volume_attachment.data["w-1/data"].device_name == "/dev/sdi"
    )
    error_message = "The device name follows the slot (f + slot)"
  }

  assert {
    condition = (
      aws_ebs_volume.data["cp-1/etcd"].type == "gp3" &&
      aws_ebs_volume.data["cp-1/etcd"].size == 20 &&
      aws_ebs_volume.data["cp-1/containerd"].iops == 4000 &&
      aws_ebs_volume.data["cp-1/containerd"].throughput == 250 &&
      aws_ebs_volume.data["w-1/data"].type == "st1"
    )
    error_message = "Type defaults to gp3; iops and throughput are passed when set"
  }

  assert {
    condition = (
      aws_ebs_volume.data["cp-1/etcd"].encrypted &&
      aws_ebs_volume.data["cp-1/etcd"].tags["Name"] == "t-s-cp-1-etcd" &&
      aws_ebs_volume.data["cp-1/etcd"].tags["environment"] == "t-s"
    )
    error_message = "Data volumes are encrypted and carry the Name and cost tags"
  }

  assert {
    condition = jsonencode(output.disks["cp-1"]) == jsonencode([
      {
        device     = "/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${replace(aws_ebs_volume.data["cp-1/etcd"].id, "-", "")}"
        key        = "etcd"
        mount_path = "/var/lib/etcd"
        slot       = 0
      },
      {
        device     = "/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${replace(aws_ebs_volume.data["cp-1/containerd"].id, "-", "")}"
        key        = "containerd"
        mount_path = "/var/lib/containerd"
        slot       = 1
      },
    ])
    error_message = "disks lists the VM disks by slot: ${jsonencode(output.disks["cp-1"])}"
  }

  assert {
    condition     = length(output.disks["cp-2"]) == 0 && length(output.disks["w-1"]) == 1 && output.disks["w-1"][0].mount_path == null
    error_message = "An empty override means no disks; a disk without mount_path reports null"
  }

  assert {
    condition     = length(output.vms) == 3 && output.vms[0].name == "cp-1"
    error_message = "The vms output keeps its shape"
  }
}

run "kms_key" {
  variables {
    kms_key_arn = "arn:aws:kms:us-east-1:111122223333:key/abc"
    data_disks  = { etcd = { size_gb = 20, slot = 0 } }
  }

  assert {
    condition     = aws_ebs_volume.data["cp-1/etcd"].kms_key_id == "arn:aws:kms:us-east-1:111122223333:key/abc"
    error_message = "kms_key_arn goes to the data volumes"
  }
}

run "no_backup_tag_on_volumes" {
  variables {
    backup_plan = "daily"
    data_disks  = { etcd = { size_gb = 20, slot = 0 } }
  }

  assert {
    condition     = !contains(keys(aws_ebs_volume.data["cp-1/etcd"].tags), "backup-plan")
    error_message = "Data volumes carry no backup-plan tag"
  }

  assert {
    condition     = aws_instance.vm["cp-1"].tags["backup-plan"] == "daily"
    error_message = "The VM still carries the backup-plan tag"
  }
}

run "vm_settings" {
  variables {
    root_volume_type     = "gp3"
    root_iops            = 4000
    root_throughput      = 250
    iam_instance_profile = "nodes"
    user_data            = "#!/bin/bash"
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "m5.large", subnet = "a" }
    }
  }

  assert {
    condition = (
      aws_instance.vm["cp-1"].root_block_device[0].volume_type == "gp3" &&
      aws_instance.vm["cp-1"].root_block_device[0].iops == 4000 &&
      aws_instance.vm["cp-1"].root_block_device[0].throughput == 250
    )
    error_message = "The root disk settings reach the root_block_device"
  }

  assert {
    condition = (
      aws_instance.vm["cp-1"].iam_instance_profile == "nodes" &&
      aws_instance.vm["cp-1"].user_data == "#!/bin/bash"
    )
    error_message = "The profile, user data and fixed IP reach the instance"
  }
}

# Validations: one run per rule.
run "bad_slot" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 11 } }
  }
  expect_failures = [var.data_disks]
}

run "duplicate_slot" {
  command = plan
  variables {
    data_disks = { a = { size_gb = 20, slot = 1 }, b = { size_gb = 20, slot = 1 } }
  }
  expect_failures = [var.data_disks]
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
    data_disks = { a = { size_gb = 20, slot = 0, mount_path = "/data" }, b = { size_gb = 20, slot = 1, mount_path = "/data" } }
  }
  expect_failures = [var.data_disks]
}

run "bad_type" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, type = "standard" } }
  }
  expect_failures = [var.data_disks]
}

run "iops_on_gp2" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, type = "gp2", iops = 3000 } }
  }
  expect_failures = [var.data_disks]
}

run "throughput_on_io2" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, type = "io2", iops = 3000, throughput = 250 } }
  }
  expect_failures = [var.data_disks]
}

run "caching_rejected" {
  command = plan
  variables {
    data_disks = { etcd = { size_gb = 20, slot = 0, caching = "ReadWrite" } }
  }
  expect_failures = [var.data_disks]
}

run "vm_override_duplicate_slot" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "m5.large", subnet = "a", data_disks = { a = { size_gb = 20, slot = 1 }, b = { size_gb = 20, slot = 1 } } }
    }
  }
  expect_failures = [var.vms]
}

run "vm_override_bad_key" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "m5.large", subnet = "a", data_disks = { "bad_key" = { size_gb = 20, slot = 1 } } }
    }
  }
  expect_failures = [var.vms]
}

run "vm_override_relative_mount_path" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "m5.large", subnet = "a", data_disks = { a = { size_gb = 20, slot = 1, mount_path = "data" } } }
    }
  }
  expect_failures = [var.vms]
}

run "vm_override_iops_on_st1" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "m5.large", subnet = "a", data_disks = { a = { size_gb = 20, slot = 1, type = "st1", iops = 100 } } }
    }
  }
  expect_failures = [var.vms]
}

run "bad_private_ip" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "m5.large", subnet = "a", private_ip = "not-an-ip" }
    }
  }
  expect_failures = [var.vms]
}

run "bad_root_volume_type" {
  command = plan
  variables {
    root_volume_type = "standard"
  }
  expect_failures = [var.root_volume_type]
}

run "root_iops_without_type" {
  command = plan
  variables {
    root_iops = 4000
  }
  expect_failures = [aws_instance.vm]
}

run "root_throughput_on_gp2" {
  command = plan
  variables {
    root_volume_type = "gp2"
    root_throughput  = 250
  }
  expect_failures = [aws_instance.vm]
}

# A fixed private IP; plan only, because the mock gives every instance a default private_ip.
run "private_ip" {
  command = plan

  override_resource {
    target = aws_instance.vm
    values = { public_ip = "203.0.113.5" }
  }

  variables {
    vms = {
      cp-1 = { roles = ["control-plane"], instance_type = "m5.large", subnet = "a", private_ip = "10.0.0.10" }
    }
  }

  assert {
    condition     = aws_instance.vm["cp-1"].private_ip == "10.0.0.10"
    error_message = "private_ip reaches the instance"
  }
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
      cp-1 = { instance_type = "m5.large", subnet = "a", data_disks = { etcd = { size_gb = 20, slot = 0, mount_path = "/var/my data" } } }
    }
  }
  expect_failures = [var.vms]
}

run "ipv6_private_ip" {
  command = plan
  variables {
    vms = {
      cp-1 = { instance_type = "m5.large", subnet = "a", private_ip = "fd00::5" }
    }
  }
  expect_failures = [var.vms]
}

run "hop_limit_default" {
  command = plan
  assert {
    condition     = aws_instance.vm["cp-1"].metadata_options[0].http_put_response_hop_limit == 2
    error_message = "The default hop limit stays 2"
  }
}

run "hop_limit_one" {
  command = plan
  variables {
    metadata_hop_limit = 1
  }
  assert {
    condition     = aws_instance.vm["cp-1"].metadata_options[0].http_put_response_hop_limit == 1
    error_message = "metadata_hop_limit reaches the instance"
  }
}

run "bad_hop_limit" {
  command = plan
  variables {
    metadata_hop_limit = 65
  }
  expect_failures = [var.metadata_hop_limit]
}
