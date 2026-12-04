# The load balancer component planned against mocked AWS and Kubernetes providers.
mock_provider "aws" {
  mock_resource "aws_lb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:000000000000:loadbalancer/app/mock/1" }
  }
  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:000000000000:targetgroup/mock/1" }
  }
  mock_resource "aws_lb_listener" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:000000000000:listener/app/mock/1/1" }
  }
  mock_data "aws_vpc" {
    defaults = { cidr_block = "10.0.0.0/16" }
  }
  mock_data "aws_instance" {
    defaults = { private_ip = "10.0.0.5" }
  }
  mock_data "aws_default_tags" {
    defaults = { tags = {} }
  }
}

mock_provider "kubernetes" {
  mock_data "kubernetes_service_v1" {
    defaults = {
      spec = [{
        allocate_load_balancer_node_ports = true
        cluster_ip                        = "10.100.0.10"
        cluster_ips                       = ["10.100.0.10"]
        external_ips                      = []
        external_name                     = ""
        external_traffic_policy           = ""
        health_check_node_port            = 0
        internal_traffic_policy           = "Cluster"
        ip_families                       = ["IPv4"]
        ip_family_policy                  = "SingleStack"
        load_balancer_class               = ""
        load_balancer_ip                  = ""
        load_balancer_source_ranges       = []
        publish_not_ready_addresses       = false
        selector                          = {}
        session_affinity                  = "None"
        session_affinity_config           = []
        type                              = "NodePort"
        port = [
          { app_protocol = "", name = "http", node_port = 30080, port = 80, protocol = "TCP", target_port = "80" },
          { app_protocol = "", name = "https", node_port = 30443, port = 443, protocol = "TCP", target_port = "443" },
        ]
      }]
    }
  }
}

variables {
  stage       = "staging"
  environment = "t-s"
  vpc_id      = "vpc-1"
  subnet_ids  = { a = "subnet-a", b = "subnet-b" }
}

run "defaults_keep_one_public_http_rule" {
  command = plan
  assert {
    condition     = aws_lb.argocd.internal == false
    error_message = "the load balancer must stay internet-facing by default"
  }
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.http) == 1 && aws_vpc_security_group_ingress_rule.http["0.0.0.0/0"].cidr_ipv4 == "0.0.0.0/0"
    error_message = "the default is one HTTP rule keyed 0.0.0.0/0"
  }
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.https) == 0
    error_message = "no HTTPS rule without a certificate"
  }
}

run "internal_with_two_cidrs" {
  command = plan
  variables {
    internal        = true
    ingress_cidrs   = ["10.1.0.0/16", "192.168.0.0/24"]
    certificate_arn = "arn:aws:acm:us-east-1:000000000000:certificate/mock"
  }
  assert {
    condition     = aws_lb.argocd.internal == true
    error_message = "internal = true must make the load balancer internal"
  }
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.http) == 2 && length(aws_vpc_security_group_ingress_rule.https) == 2
    error_message = "one HTTP and one HTTPS rule per CIDR"
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.https["192.168.0.0/24"].from_port == 443
    error_message = "the HTTPS rules are keyed by CIDR"
  }
}

run "invalid_cidr_fails" {
  command = plan
  variables {
    ingress_cidrs = ["not-a-cidr"]
  }
  expect_failures = [var.ingress_cidrs]
}

run "empty_cidr_list_fails" {
  command = plan
  variables {
    ingress_cidrs = []
  }
  expect_failures = [var.ingress_cidrs]
}

run "internal_with_every_address_fails" {
  command = plan
  variables {
    internal = true
  }
  expect_failures = [aws_lb.argocd]
}

run "missing_entry_service_fails" {
  command = plan
  override_data {
    target = data.kubernetes_service_v1.entry
    values = { spec = [] }
  }
  expect_failures = [data.kubernetes_service_v1.entry]
}
