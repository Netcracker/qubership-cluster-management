# Rules and the security group get `count` (see `security_group_ids`): the old addresses move to index 0.

moved {
  from = aws_security_group.nexus
  to   = aws_security_group.nexus[0]
}

moved {
  from = aws_vpc_security_group_egress_rule.outbound
  to   = aws_vpc_security_group_egress_rule.outbound[0]
}

# The rule was a single resource open to 0.0.0.0/0; the key is that CIDR.
moved {
  from = aws_vpc_security_group_ingress_rule.nexus_http
  to   = aws_vpc_security_group_ingress_rule.nexus_http["0.0.0.0/0"]
}
