# A group of VMs (cluster nodes, Nexus or the jump host): each group is its own Atmos component and state.
resource "aws_key_pair" "main" {
  key_name   = "${var.environment}-${var.name}"
  public_key = var.ssh_public_key
}

locals {
  # Null creates the group's own security group and rules; a list uses those groups and creates none.
  own_security_group = var.security_group_ids == null
}

resource "aws_security_group" "main" {
  count = local.own_security_group ? 1 : 0

  name        = "${var.environment}-${var.name}"
  description = "${var.name}: free traffic inside the group, listed ports from allowed CIDRs"
  vpc_id      = var.vpc_id
}

# Accepted until 2027-02-17 (baseline of the quality gate): Kubernetes VMs reach Nexus and the package mirrors; restrict once the offline network model is fixed.
#trivy:ignore:AWS-0104:exp:2027-02-17
resource "aws_vpc_security_group_egress_rule" "outbound" {
  count = local.own_security_group ? 1 : 0

  security_group_id = aws_security_group.main[0].id

  ip_protocol = "-1"
  cidr_ipv4   = "0.0.0.0/0"
}

# Kubernetes, etcd and the CNI (including IPIP/VXLAN) between nodes.
resource "aws_vpc_security_group_ingress_rule" "internal" {
  count = local.own_security_group ? 1 : 0

  security_group_id = aws_security_group.main[0].id

  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.main[0].id
}

resource "aws_vpc_security_group_ingress_rule" "ports" {
  # The keys are the same as before; an empty map with `security_group_ids` creates no rule.
  for_each = local.own_security_group ? {
    for pair in setproduct(var.ports, var.allowed_cidrs) :
    "${pair[0]}-${pair[1]}" => { port = pair[0], cidr = pair[1] }
  } : {}

  security_group_id = aws_security_group.main[0].id

  ip_protocol = "tcp"
  from_port   = each.value.port
  to_port     = each.value.port
  cidr_ipv4   = each.value.cidr
}

resource "aws_instance" "vm" {
  for_each = var.vms

  ami                         = var.ami_id
  instance_type               = each.value.instance_type
  subnet_id                   = var.subnet_ids[each.value.subnet]
  key_name                    = aws_key_pair.main.key_name
  associate_public_ip_address = var.public

  vpc_security_group_ids = local.own_security_group ? [aws_security_group.main[0].id] : var.security_group_ids

  private_ip           = each.value.private_ip
  iam_instance_profile = var.iam_instance_profile
  # user_data_replace_on_change stays unset: a change stops and starts the VM instead of replacing it.
  user_data = var.user_data

  # IMDSv2 only. Hop limit 2 lets pods without host networking reach the metadata; see `metadata_hop_limit`.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = var.metadata_hop_limit
  }

  root_block_device {
    encrypted   = true
    volume_size = each.value.volume_size
    # Null keeps today's behaviour: the type, IOPS and throughput come from the machine image.
    volume_type = var.root_volume_type
    iops        = var.root_iops
    throughput  = var.root_throughput
    # default_tags do not reach the root volume.
    tags = local.cost_tags
  }

  tags = merge({
    Name = "${var.environment}-${each.key}"
    Role = join(",", concat([var.name], each.value.roles))
  }, var.backup_plan != null ? { backup-plan = var.backup_plan } : {})

  depends_on = [
    aws_vpc_security_group_egress_rule.outbound
  ]

  lifecycle {
    precondition {
      condition     = (var.root_iops == null && var.root_throughput == null) || var.root_volume_type != null
      error_message = "root_iops and root_throughput need root_volume_type."
    }
    precondition {
      condition     = var.root_iops == null || contains(["gp3", "io1", "io2"], coalesce(var.root_volume_type, "gp3"))
      error_message = "root_iops is allowed only for the types gp3, io1 and io2."
    }
    precondition {
      condition     = var.root_throughput == null || var.root_volume_type == "gp3"
      error_message = "root_throughput is allowed only for the type gp3."
    }
  }
}
