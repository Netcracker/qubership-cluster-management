locals {
  # Null creates the Nexus security group and rules; a list uses those groups and creates none.
  own_security_group = var.security_group_ids == null
}

resource "aws_security_group" "nexus" {
  count = local.own_security_group ? 1 : 0

  name        = "${var.environment}-nexus"
  description = "Network access for the Nexus instance"
  vpc_id      = var.vpc_id
}

# Accepted until 2027-02-17 (baseline of the quality gate): Nexus reaches upstream mirrors; restrict once the offline network model is fixed.
#trivy:ignore:AWS-0104:exp:2027-02-17
resource "aws_vpc_security_group_egress_rule" "outbound" {
  count = local.own_security_group ? 1 : 0

  security_group_id = aws_security_group.nexus[0].id

  ip_protocol = "-1"
  cidr_ipv4   = "0.0.0.0/0"
}

resource "aws_instance" "nexus" {
  ami           = var.ami_id
  instance_type = var.instance_type
  subnet_id     = var.subnet_id

  vpc_security_group_ids = local.own_security_group ? [aws_security_group.nexus[0].id] : var.security_group_ids

  # IMDSv2 only: a token is required for the instance metadata (SSRF cannot read the instance role credentials).
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    encrypted = true
    # default_tags do not reach the root volume.
    tags = local.cost_tags
  }

  tags = merge({
    Name = "${var.environment}-nexus"
    Role = "nexus"
  }, var.backup_plan != null ? { backup-plan = var.backup_plan } : {})

  user_data = replace(templatefile("${path.module}/user-data.sh.tftpl", {
    nexus_version = var.nexus_version
    # Never set on real AWS; empty renders the same user data as without it.
    archive_mirror = var.local_endpoint == null || var.nexus_archive_mirror == null ? "" : var.nexus_archive_mirror
  }), "\r\n", "\n")

  user_data_replace_on_change = true

  depends_on = [
    aws_vpc_security_group_egress_rule.outbound
  ]
}


# The key of each rule is its CIDR. The default list keeps today's single rule open to the Internet.
resource "aws_vpc_security_group_ingress_rule" "nexus_http" {
  for_each = local.own_security_group ? toset(var.allowed_cidrs) : toset([])

  security_group_id = aws_security_group.nexus[0].id

  ip_protocol = "tcp"
  from_port   = 8081
  to_port     = 8081
  cidr_ipv4   = each.key
}
