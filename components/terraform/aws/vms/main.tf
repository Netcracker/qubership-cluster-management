# A group of VMs (cluster nodes, Nexus or the jump host): each group is its own Atmos component and state.
resource "aws_key_pair" "main" {
  key_name   = "${var.environment}-${var.name}"
  public_key = var.ssh_public_key
}

resource "aws_security_group" "main" {
  name        = "${var.environment}-${var.name}"
  description = "${var.name}: free traffic inside the group, listed ports from allowed CIDRs"
  vpc_id      = var.vpc_id
}

# Accepted until 2027-02-17 (baseline of the quality gate): Kubernetes VMs reach Nexus and the package mirrors; restrict once the offline network model is fixed.
#trivy:ignore:AWS-0104:exp:2027-02-17
resource "aws_vpc_security_group_egress_rule" "outbound" {
  security_group_id = aws_security_group.main.id

  ip_protocol = "-1"
  cidr_ipv4   = "0.0.0.0/0"
}

# Kubernetes, etcd and the CNI (including IPIP/VXLAN) between nodes.
resource "aws_vpc_security_group_ingress_rule" "internal" {
  security_group_id = aws_security_group.main.id

  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.main.id
}

resource "aws_vpc_security_group_ingress_rule" "ports" {
  for_each = {
    for pair in setproduct(var.ports, var.allowed_cidrs) :
    "${pair[0]}-${pair[1]}" => { port = pair[0], cidr = pair[1] }
  }

  security_group_id = aws_security_group.main.id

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

  vpc_security_group_ids = [aws_security_group.main.id]

  # IMDSv2 only. Hop limit 2: pods on the Kubernetes nodes reach the metadata through the node's network namespace.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    encrypted   = true
    volume_size = each.value.volume_size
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
}
