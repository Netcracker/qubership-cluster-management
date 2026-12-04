# The entry Gateway of the cluster (components/helmfile/envoy-gateway): the ALB forwards every request to its node
# port, and the HTTPRoutes of the Gateway route by host.
data "kubernetes_service_v1" "entry" {
  metadata {
    name      = var.entry_service.name
    namespace = var.entry_service.namespace
  }

  lifecycle {
    postcondition {
      condition     = try(length(self.spec), 0) > 0
      error_message = "Service ${var.entry_service.namespace}/${var.entry_service.name} not found: install envoy-gateway first (docs/deployment.md, \"Moving an existing AWS stack to the entry\")."
    }
  }
}

locals {
  entry_node_port = one([
    for port in data.kubernetes_service_v1.entry.spec[0].port :
    port.node_port
    if port.port == 80
  ])
}

resource "aws_lb_target_group" "entry" {
  name        = "${var.environment}-entry"
  vpc_id      = var.vpc_id
  target_type = "ip"

  protocol = "HTTP"
  port     = local.entry_node_port

  # Envoy answers this path without a route (the ClientTrafficPolicy of the entry chart).
  health_check {
    protocol = "HTTP"
    port     = "traffic-port"
    path     = var.entry_service.health_check_path
    matcher  = "200"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_target_group_attachment" "entry" {
  target_group_arn  = aws_lb_target_group.entry.arn
  target_id         = data.aws_instance.node.private_ip
  port              = local.entry_node_port
  availability_zone = "all"
}

# The ALB reaches the node port inside the VPC only.
resource "aws_vpc_security_group_egress_rule" "entry" {
  security_group_id = aws_security_group.alb.id

  ip_protocol = "tcp"
  from_port   = local.entry_node_port
  to_port     = local.entry_node_port
  cidr_ipv4   = data.aws_vpc.this.cidr_block
}

output "entry_node_port" {
  description = "Node port of the entry Gateway that the ALB forwards to"
  value       = local.entry_node_port
}
